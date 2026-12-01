defmodule Deadlol.DeadlockApi do
  @moduledoc """
  Client for the community API at api.deadlock-api.com (builds + asset catalog).

  Configuration (`config :deadlol, Deadlol.DeadlockApi, ...`):

    * `:base_url` - defaults to `"https://api.deadlock-api.com"`
    * `:req_options` - extra `Req` options (tests pass `plug: {Req.Test, ...}`)
    * `:cache_ttl_ms` - build cache TTL (default 10 minutes)
  """

  alias Deadlol.Catalog.{Text, Tooltip}
  alias Deadlol.DeadlockApi.Cache

  @default_base_url "https://api.deadlock-api.com"

  @type error :: :not_found | :rate_limited | :server_error | :timeout | term()

  @type mod :: %{
          ability_id: integer(),
          annotation: String.t() | nil,
          imbue_target_ability_id: integer() | nil
        }
  @type category :: %{
          name: String.t() | nil,
          description: String.t() | nil,
          optional: boolean(),
          mods: [mod()]
        }
  @type build :: %{
          build_id: integer(),
          hero_id: integer(),
          name: String.t() | nil,
          description: String.t() | nil,
          version: integer() | nil,
          author_account_id: integer() | nil,
          updated_at: DateTime.t() | nil,
          categories: [category()]
        }

  ## Catalog

  @doc """
  Fetches the shop items (`type == "upgrade"` and `shopable == true`), normalized
  to maps ready for `Deadlol.Catalog.DeadlockItem`:
  `%{id, name, slot, tier, cost, description, image_url, is_active, raw}`.
  """
  @spec fetch_items() :: {:ok, [map()]} | {:error, error()}
  def fetch_items do
    with {:ok, list} when is_list(list) <- get_json("/v1/assets/items") do
      localized = fetch_localized_items()

      {:ok,
       list
       |> Enum.filter(&shop_item?/1)
       |> Enum.map(&normalize_item(&1, Map.get(localized, &1["id"])))}
    else
      {:ok, _other} -> {:error, :unexpected_response}
      error -> error
    end
  end

  @tooltip_language "brazilian"

  # Tooltips are shown in pt-BR. Names stay in English (mappings are keyed by them), so the
  # localized catalog is only used for tooltip text and labels. If it can't be fetched the
  # English data is used instead rather than failing the whole sync.
  defp fetch_localized_items do
    case get_json("/v1/assets/items", params: [language: @tooltip_language]) do
      {:ok, list} when is_list(list) ->
        for item <- list, is_map(item), shop_item?(item), into: %{}, do: {item["id"], item}

      _ ->
        %{}
    end
  end

  @doc "Fetches heroes normalized to `%{id, name, image_url}`."
  @spec fetch_heroes() :: {:ok, [map()]} | {:error, error()}
  def fetch_heroes do
    with {:ok, list} when is_list(list) <- get_json("/v1/assets/heroes") do
      {:ok, Enum.map(list, &normalize_hero/1)}
    else
      {:ok, _other} -> {:error, :unexpected_response}
      error -> error
    end
  end

  @doc false
  def shop_item?(%{"type" => "upgrade", "shopable" => true}), do: true
  def shop_item?(_), do: false

  @doc false
  def normalize_item(raw, localized \\ nil) do
    %{
      tooltip: Tooltip.from_deadlock(localized || raw),
      id: raw["id"],
      name: raw["name"],
      slot: raw["item_slot_type"],
      tier: raw["item_tier"],
      cost: raw["cost"],
      description: item_description(raw),
      image_url: raw["shop_image"] || raw["image"],
      is_active: raw["is_active_item"] == true,
      raw: raw
    }
  end

  defp item_description(raw) do
    desc = if is_map(raw["description"]), do: raw["description"], else: %{}

    parts =
      ~w(desc desc2 passive active)
      |> Enum.map(&desc[&1])
      |> Enum.filter(&is_binary/1)

    parts =
      if parts == [] do
        for section <- List.wrap(raw["tooltip_sections"]),
            attr <- List.wrap(section["section_attributes"]),
            is_binary(attr["loc_string"]),
            do: attr["loc_string"]
      else
        parts
      end

    parts
    |> Enum.map(&Text.strip_html/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  @doc false
  def normalize_hero(raw) do
    images = raw["images"] || %{}

    %{
      id: raw["id"],
      name: raw["name"],
      image_url: images["icon_image_small"] || images["icon_hero_card"]
    }
  end

  ## Builds

  @doc """
  Fetches a build by id. Uses `GET /v1/builds?build_id=..&only_latest=true` and,
  only when that returns no build and `hero_id` is given, falls back to
  `GET /v1/builds/{hero_id}/{build_id}`. Successful results are cached in ETS.
  """
  @spec get_build(integer() | String.t(), integer() | String.t() | nil) ::
          {:ok, build()} | {:error, error()}
  def get_build(build_id, hero_id \\ nil) do
    with {:ok, build_id} <- to_int(build_id),
         {:ok, hero_id} <- to_optional_int(hero_id) do
      case Cache.get({:build, build_id}) do
        {:ok, build} ->
          {:ok, build}

        :miss ->
          with {:ok, build} <- fetch_build(build_id, hero_id) do
            Cache.put({:build, build_id}, build)
            {:ok, build}
          end
      end
    end
  end

  defp fetch_build(build_id, hero_id) do
    case get_json("/v1/builds", params: [build_id: build_id, only_latest: true]) do
      {:ok, [_ | _] = builds} ->
        builds
        |> Enum.max_by(&(get_in(&1, ["hero_build", "version"]) || 0))
        |> normalize_build()

      {:ok, []} when is_integer(hero_id) ->
        fetch_build_from_hero(build_id, hero_id)

      {:ok, []} ->
        {:error, :not_found}

      {:ok, _other} ->
        {:error, :unexpected_response}

      error ->
        error
    end
  end

  defp fetch_build_from_hero(build_id, hero_id) do
    case get_json("/v1/builds/#{hero_id}/#{build_id}") do
      {:ok, %{"hero_build" => _} = build} -> normalize_build(build)
      {:ok, _other} -> {:error, :not_found}
      error -> error
    end
  end

  @doc false
  def normalize_build(%{"hero_build" => hb}) when is_map(hb) do
    categories =
      for cat <- List.wrap(get_in(hb, ["details", "mod_categories"])) do
        %{
          name: cat["name"],
          description: cat["description"],
          optional: cat["optional"] == true,
          mods:
            for mod <- List.wrap(cat["mods"]) do
              %{
                ability_id: mod["ability_id"],
                annotation: mod["annotation"],
                imbue_target_ability_id: mod["imbue_target_ability_id"]
              }
            end
        }
      end

    {:ok,
     %{
       build_id: hb["hero_build_id"],
       hero_id: hb["hero_id"],
       name: hb["name"],
       description: hb["description"],
       version: hb["version"],
       author_account_id: hb["author_account_id"],
       updated_at: to_datetime(hb["last_updated_timestamp"]),
       categories: categories
     }}
  end

  def normalize_build(_), do: {:error, :unexpected_response}

  defp to_datetime(ts) when is_integer(ts) do
    case DateTime.from_unix(ts) do
      {:ok, dt} -> dt
      _ -> nil
    end
  end

  defp to_datetime(_), do: nil

  defp to_int(v) when is_integer(v) and v > 0, do: {:ok, v}

  defp to_int(v) when is_binary(v) do
    case Integer.parse(String.trim(v)) do
      {i, ""} when i > 0 -> {:ok, i}
      _ -> {:error, :invalid_id}
    end
  end

  defp to_int(_), do: {:error, :invalid_id}

  defp to_optional_int(nil), do: {:ok, nil}
  defp to_optional_int(""), do: {:ok, nil}
  defp to_optional_int(v), do: to_int(v)

  ## HTTP

  defp get_json(path, opts \\ []) do
    config = Application.get_env(:deadlol, __MODULE__, [])

    req =
      Req.new(
        base_url: Keyword.get(config, :base_url, @default_base_url),
        receive_timeout: 10_000,
        retry: &retry?/2,
        max_retries: 3
      )
      |> Req.merge(Keyword.get(config, :req_options, []))

    case Req.get(req, [url: path] ++ opts) do
      {:ok, %Req.Response{status: 200, body: body}} -> {:ok, body}
      {:ok, %Req.Response{status: 404}} -> {:error, :not_found}
      {:ok, %Req.Response{status: 429}} -> {:error, :rate_limited}
      {:ok, %Req.Response{status: status}} when status >= 500 -> {:error, :server_error}
      {:ok, %Req.Response{status: status}} -> {:error, {:http_error, status}}
      {:error, %Req.TransportError{reason: :timeout}} -> {:error, :timeout}
      {:error, %Req.TransportError{reason: reason}} -> {:error, {:transport_error, reason}}
      {:error, exception} -> {:error, exception}
    end
  end

  # Retry only on rate limiting; Req applies exponential backoff (or Retry-After).
  defp retry?(_request, %Req.Response{status: 429}), do: true
  defp retry?(_request, _response_or_exception), do: false
end
