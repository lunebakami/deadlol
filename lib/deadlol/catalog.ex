defmodule Deadlol.Catalog do
  @moduledoc """
  The catalog context: Deadlock items/heroes, LoL items and the mappings between them.
  """
  import Ecto.Query

  alias Deadlol.Repo
  alias Deadlol.Catalog.{DeadlockHero, DeadlockItem, LolItem, Mapping}

  ## Deadlock items

  @doc "All Deadlock shop items ordered by slot, tier, cost and name."
  @spec list_deadlock_items() :: [DeadlockItem.t()]
  def list_deadlock_items do
    Repo.all(from i in DeadlockItem, order_by: [i.slot, i.tier, i.cost, i.name])
  end

  @spec get_deadlock_item(integer()) :: DeadlockItem.t() | nil
  def get_deadlock_item(id), do: Repo.get(DeadlockItem, id)

  @doc "Deadlock items for the given ids as a map `%{id => item}`; unknown ids are absent."
  @spec deadlock_items_by_ids([integer()]) :: %{integer() => DeadlockItem.t()}
  def deadlock_items_by_ids(ids) do
    ids = Enum.uniq(ids)

    from(i in DeadlockItem, where: i.id in ^ids)
    |> Repo.all()
    |> Map.new(&{&1.id, &1})
  end

  ## Heroes

  @spec list_heroes() :: [DeadlockHero.t()]
  def list_heroes, do: Repo.all(from h in DeadlockHero, order_by: h.name)

  @spec get_hero(integer()) :: DeadlockHero.t() | nil
  def get_hero(id), do: Repo.get(DeadlockHero, id)

  ## LoL items

  @doc "All LoL items ordered by gold and name."
  @spec list_lol_items() :: [LolItem.t()]
  def list_lol_items, do: Repo.all(from i in LolItem, order_by: [i.gold_total, i.name])

  @spec get_lol_item(integer()) :: LolItem.t() | nil
  def get_lol_item(id), do: Repo.get(LolItem, id)

  @doc "LoL items for the given ids as a map `%{id => item}`."
  @spec lol_items_by_ids([integer()]) :: %{integer() => LolItem.t()}
  def lol_items_by_ids(ids) do
    ids = ids |> Enum.reject(&is_nil/1) |> Enum.uniq()

    from(i in LolItem, where: i.id in ^ids)
    |> Repo.all()
    |> Map.new(&{&1.id, &1})
  end

  ## Mappings

  @doc "All mappings with `:deadlock_item` and `:lol_item` preloaded."
  @spec list_mappings() :: [Mapping.t()]
  def list_mappings do
    Repo.all(
      from m in Mapping, order_by: m.deadlock_item_id, preload: [:deadlock_item, :lol_item]
    )
  end

  @doc "Mappings for the given Deadlock item ids as `%{deadlock_item_id => mapping}` (lol_item preloaded)."
  @spec mappings_by_deadlock_ids([integer()]) :: %{integer() => Mapping.t()}
  def mappings_by_deadlock_ids(ids) do
    ids = Enum.uniq(ids)

    from(m in Mapping, where: m.deadlock_item_id in ^ids, preload: [:lol_item])
    |> Repo.all()
    |> Map.new(&{&1.deadlock_item_id, &1})
  end

  @spec get_mapping_by_deadlock_item(integer()) :: Mapping.t() | nil
  def get_mapping_by_deadlock_item(deadlock_item_id) do
    Repo.get_by(Mapping, deadlock_item_id: deadlock_item_id)
  end

  @spec change_mapping(Mapping.t(), map()) :: Ecto.Changeset.t()
  def change_mapping(%Mapping{} = mapping, attrs \\ %{}), do: Mapping.changeset(mapping, attrs)

  @doc """
  Inserts or updates the mapping for `attrs.deadlock_item_id`.
  Existing mappings with `reviewed: true` are left untouched (`{:ok, :skipped_reviewed}`)
  unless `force: true` is given.
  """
  @spec upsert_mapping(map(), keyword()) ::
          {:ok, Mapping.t()} | {:ok, :skipped_reviewed} | {:error, Ecto.Changeset.t()}
  def upsert_mapping(attrs, opts \\ []) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    force? = Keyword.get(opts, :force, false)

    case attrs["deadlock_item_id"] && get_mapping_by_deadlock_item(attrs["deadlock_item_id"]) do
      %Mapping{reviewed: true} when not force? ->
        {:ok, :skipped_reviewed}

      %Mapping{} = existing ->
        existing |> Mapping.changeset(attrs) |> validate_references() |> Repo.update()

      _ ->
        %Mapping{} |> Mapping.changeset(attrs) |> validate_references() |> Repo.insert()
    end
  end

  # SQLite does not report constraint names for FK violations, so check explicitly.
  defp validate_references(changeset) do
    changeset
    |> validate_exists(:deadlock_item_id, DeadlockItem)
    |> validate_exists(:lol_item_id, LolItem)
  end

  defp validate_exists(changeset, field, schema) do
    case Ecto.Changeset.get_field(changeset, field) do
      nil ->
        changeset

      id ->
        if Repo.exists?(from r in schema, where: r.id == ^id),
          do: changeset,
          else: Ecto.Changeset.add_error(changeset, field, "does not exist")
    end
  end

  @doc "Ids of Deadlock items referenced by mappings."
  @spec mapped_deadlock_item_ids() :: MapSet.t(integer())
  def mapped_deadlock_item_ids do
    MapSet.new(Repo.all(from m in Mapping, select: m.deadlock_item_id))
  end

  @doc "Ids of LoL items referenced by mappings."
  @spec mapped_lol_item_ids() :: MapSet.t(integer())
  def mapped_lol_item_ids do
    MapSet.new(
      Repo.all(from m in Mapping, where: not is_nil(m.lol_item_id), select: m.lol_item_id)
    )
  end
end
