defmodule Deadlol.Catalog.Sync do
  @moduledoc """
  Idempotent upsert of the external catalogs into the database.

  Each sync returns per-table stats:
  `%{created: n, updated: n, unchanged: n, removed: n, kept_referenced: [ids]}` where
  `kept_referenced` are rows missing from the fresh fetch but still referenced by mappings
  (they are not deleted).
  """
  import Ecto.Query
  require Logger

  alias Deadlol.{Catalog, DeadlockApi, LolData, Repo}
  alias Deadlol.Catalog.{DeadlockHero, DeadlockItem, LolItem}

  @type stats :: %{
          created: non_neg_integer(),
          updated: non_neg_integer(),
          unchanged: non_neg_integer(),
          removed: non_neg_integer(),
          kept_referenced: [integer()]
        }

  @doc "Syncs Deadlock items and heroes from the Deadlock API."
  @spec sync_deadlock() :: {:ok, %{items: stats(), heroes: stats()}} | {:error, term()}
  def sync_deadlock do
    with {:ok, items} <- DeadlockApi.fetch_items(),
         {:ok, heroes} <- DeadlockApi.fetch_heroes() do
      {:ok,
       %{
         items: upsert(DeadlockItem, items, Catalog.mapped_deadlock_item_ids()),
         heroes: upsert(DeadlockHero, heroes, MapSet.new())
       }}
    end
  end

  @doc """
  Syncs LoL items and summoner spells for `version` (defaults to the latest Data Dragon
  version). Both live in `lol_items`, distinguished by `kind`.
  """
  @spec sync_lol(String.t() | nil) ::
          {:ok, %{version: String.t(), items: stats()}} | {:error, term()}
  def sync_lol(version \\ nil) do
    with {:ok, version} <- resolve_version(version),
         {:ok, items} <- LolData.fetch_items(version),
         {:ok, spells} <- LolData.fetch_summoner_spells(version) do
      {:ok,
       %{
         version: version,
         items: upsert(LolItem, items ++ spells, Catalog.mapped_lol_item_ids())
       }}
    end
  end

  defp resolve_version(nil), do: LolData.latest_version()
  defp resolve_version(version), do: {:ok, version}

  @doc false
  def upsert(schema, entries, referenced_ids) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    fields = schema.__schema__(:fields) -- [:synced_at]
    existing = schema |> Repo.all() |> Map.new(&{&1.id, &1})

    {created, updated, unchanged} =
      Enum.reduce(entries, {0, 0, 0}, fn entry, {c, u, n} ->
        case Map.fetch(existing, entry.id) do
          :error -> {c + 1, u, n}
          {:ok, row} -> if same?(row, entry, fields), do: {c, u, n + 1}, else: {c, u + 1, n}
        end
      end)

    rows =
      Enum.map(entries, fn entry ->
        entry |> Map.take(fields) |> Map.put(:synced_at, now)
      end)

    Repo.transaction(fn ->
      rows
      |> Enum.chunk_every(200)
      |> Enum.each(fn chunk ->
        Repo.insert_all(schema, chunk,
          on_conflict: {:replace_all_except, [:id]},
          conflict_target: :id
        )
      end)
    end)

    fresh_ids = MapSet.new(entries, & &1.id)
    stale_ids = existing |> Map.keys() |> Enum.reject(&MapSet.member?(fresh_ids, &1))
    {kept, to_delete} = Enum.split_with(stale_ids, &MapSet.member?(referenced_ids, &1))

    {removed, _} =
      if to_delete == [],
        do: {0, nil},
        else: Repo.delete_all(from r in schema, where: r.id in ^to_delete)

    if kept != [] do
      Logger.warning(
        "#{inspect(schema)}: #{length(kept)} row(s) missing upstream but referenced by mappings, kept: #{inspect(Enum.sort(kept))}"
      )
    end

    %{
      created: created,
      updated: updated,
      unchanged: unchanged,
      removed: removed,
      kept_referenced: Enum.sort(kept)
    }
  end

  defp same?(row, entry, fields) do
    Enum.all?(fields, fn field -> Map.get(row, field) == Map.get(entry, field) end)
  end
end
