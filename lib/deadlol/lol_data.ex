defmodule Deadlol.LolData do
  @moduledoc """
  Client for Riot's Data Dragon (pt_BR item catalog).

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
      (completed?(item) or "Boots" in tags)
  end

  defp completed?(item) do
    into = item["into"] || []
    into == [] or (item["depth"] || 0) >= 3
  end

  defp normalize(id, item, version) do
    %{
      id: id,
      name: item["name"],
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
