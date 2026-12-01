defmodule Deadlol.LolData do
  @moduledoc """
  Client for Riot's Data Dragon (pt_BR items and summoner spells).

  Configuration (`config :deadlol, Deadlol.LolData, ...`):

    * `:base_url` - defaults to `"https://ddragon.leagueoflegends.com"`
    * `:req_options` - extra `Req` options (tests pass `plug: {Req.Test, ...}`)
  """

  alias Deadlol.Catalog.{Text, Tooltip}

  @default_base_url "https://ddragon.leagueoflegends.com"
  @excluded_tags ~w(Consumable Trinket)

  @doc "Latest Data Dragon version (first entry of versions.json)."
  @spec latest_version() :: {:ok, String.t()} | {:error, term()}
  def latest_version do
    case get_json("/api/versions.json") do
      {:ok, [version | _]} when is_binary(version) -> {:ok, version}
      {:ok, _} -> {:error, :unexpected_response}
      error -> error
    end
  end

  @doc """
  Fetches pt_BR items for `version`, filtered to Summoner's Rift purchasable
  completed items + boots, normalized to
  `%{id, name, tags, gold_total, description, plaintext, image_url, ddragon_version}`.
  """
  @spec fetch_items(String.t()) :: {:ok, [map()]} | {:error, term()}
  def fetch_items(version) when is_binary(version) do
    case get_json("/cdn/#{version}/data/pt_BR/item.json") do
      {:ok, %{"data" => data}} when is_map(data) -> {:ok, filter_items(data, version)}
      {:ok, _} -> {:error, :unexpected_response}
      error -> error
    end
  end

  @doc "Image URL for an item id in a given version."
  @spec image_url(String.t(), integer() | String.t()) :: String.t()
  def image_url(version, id), do: "#{base_url()}/cdn/#{version}/img/item/#{id}.png"

  @doc false
  def filter_items(data, version) do
    data
    |> Enum.flat_map(fn {id, item} ->
      case Integer.parse(id) do
        {int_id, ""} -> [{int_id, item}]
        _ -> []
      end
    end)
    |> Enum.filter(fn {_id, item} -> keep?(item) end)
    |> Enum.sort_by(fn {id, _} -> id end)
    |> Enum.uniq_by(fn {_id, item} -> item["name"] end)
    |> Enum.map(fn {id, item} -> normalize(id, item, version) end)
  end

  @doc false
  def keep?(item) do
    tags = item["tags"] || []

    get_in(item, ["maps", "11"]) == true and
      get_in(item, ["gold", "purchasable"]) == true and
      item["inStore"] != false and
      is_nil(item["requiredChampion"]) and
      not Enum.any?(tags, &(&1 in @excluded_tags)) and
      (completed?(item) or "Boots" in tags or basic?(item))
  end

  # Basic components (Ruby Crystal, Dagger, Amplifying Tome...): the LoL counterpart of
  # Deadlock's tier-1 stat items.
  defp basic?(item) do
    (item["into"] || []) != [] and (item["from"] || []) == [] and (item["depth"] || 1) <= 1
  end

  @doc """
  Fetches pt_BR summoner spells available on Summoner's Rift (`"CLASSIC"` mode), normalized
  like items with `kind: "summoner_spell"`, the spell key as id and the cooldown in the tooltip.
  """
  @spec fetch_summoner_spells(String.t()) :: {:ok, [map()]} | {:error, term()}
  def fetch_summoner_spells(version) when is_binary(version) do
    case get_json("/cdn/#{version}/data/pt_BR/summoner.json") do
      {:ok, %{"data" => data}} when is_map(data) ->
        spells =
          data
          |> Map.values()
          |> Enum.filter(&("CLASSIC" in (&1["modes"] || [])))
          |> Enum.flat_map(fn spell ->
            case Integer.parse(to_string(spell["key"])) do
              {id, ""} -> [normalize_spell(id, spell, version)]
              _ -> []
            end
          end)
          |> Enum.sort_by(& &1.id)

        {:ok, spells}

      {:ok, _} ->
        {:error, :unexpected_response}

      error ->
        error
    end
  end

  defp normalize_spell(id, spell, version) do
    tooltip = Tooltip.from_lol(spell["description"])

    %{
      id: id,
      name: spell["name"],
      kind: "summoner_spell",
      tags: [],
      gold_total: nil,
      description: Text.strip_html(spell["description"]),
      plaintext: nil,
      image_url: "#{base_url()}/cdn/#{version}/img/spell/#{get_in(spell, ["image", "full"])}",
      tooltip: Map.put(tooltip, "cooldown", spell_cooldown(spell["cooldownBurn"])),
      ddragon_version: version
    }
  end

  defp spell_cooldown(burn) when is_binary(burn) and burn not in ["", "0"], do: burn <> "s"
  defp spell_cooldown(_), do: nil

  defp completed?(item) do
    into = item["into"] || []
    into == [] or (item["depth"] || 0) >= 3
  end

  defp normalize(id, item, version) do
    %{
      id: id,
      name: item["name"],
      kind: "item",
      tags: item["tags"] || [],
      gold_total: get_in(item, ["gold", "total"]),
      description: Text.strip_html(item["description"]),
      plaintext: item["plaintext"],
      tooltip: Tooltip.from_lol(item["description"]),
      image_url: image_url(version, id),
      ddragon_version: version
    }
  end

  defp config, do: Application.get_env(:deadlol, __MODULE__, [])
  defp base_url, do: Keyword.get(config(), :base_url, @default_base_url)

  defp get_json(path) do
    req =
      Req.new(base_url: base_url(), receive_timeout: 15_000, retry: :transient, max_retries: 3)
      |> Req.merge(Keyword.get(config(), :req_options, []))

    case Req.get(req, url: path) do
      {:ok, %Req.Response{status: 200, body: body}} -> {:ok, body}
      {:ok, %Req.Response{status: 404}} -> {:error, :not_found}
      {:ok, %Req.Response{status: status}} when status >= 500 -> {:error, :server_error}
      {:ok, %Req.Response{status: status}} -> {:error, {:http_error, status}}
      {:error, %Req.TransportError{reason: :timeout}} -> {:error, :timeout}
      {:error, exception} -> {:error, exception}
    end
  end
end
