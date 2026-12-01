defmodule Deadlol.Catalog.Export do
  @moduledoc """
  Writes summarized catalogs (plain text, no HTML) to `priv/data/export/` so the
  mappings can be authored offline.
  """
  alias Deadlol.Catalog

  @slot_order %{"weapon" => 0, "vitality" => 1, "spirit" => 2}

  @doc "Default export directory (`priv/data/export` in the project)."
  def default_dir, do: Path.join(File.cwd!(), "priv/data/export")

  @doc "Writes both export files into `dir`. Returns the row counts."
  @spec run(Path.t()) :: {:ok, %{deadlock_items: non_neg_integer(), lol_items: non_neg_integer()}}
  def run(dir \\ default_dir()) do
    File.mkdir_p!(dir)
    deadlock = deadlock_items()
    lol = lol_items()
    write!(Path.join(dir, "deadlock_items.json"), deadlock)
    write!(Path.join(dir, "lol_items.json"), lol)
    {:ok, %{deadlock_items: length(deadlock), lol_items: length(lol)}}
  end

  @doc "Summarized Deadlock items sorted by slot (weapon, vitality, spirit), tier, cost, name."
  def deadlock_items do
    Catalog.list_deadlock_items()
    |> Enum.sort_by(&{Map.get(@slot_order, &1.slot, 9), &1.tier || 0, &1.cost || 0, &1.name})
    |> Enum.map(fn item ->
      Jason.OrderedObject.new(
        id: item.id,
        name: item.name,
        slot: item.slot,
        tier: item.tier,
        cost: item.cost,
        is_active: item.is_active,
        description: item.description,
        stats: item_stats(item)
      )
    end)
  end

  @doc "Summarized LoL items sorted by gold then name."
  def lol_items do
    Catalog.list_lol_items()
    |> Enum.sort_by(&{&1.gold_total || 0, &1.name})
    |> Enum.map(fn item ->
      Jason.OrderedObject.new(
        id: item.id,
        name: item.name,
        kind: item.kind,
        tags: item.tags,
        gold_total: item.gold_total,
        description: item.description,
        plaintext: item.plaintext,
        cooldown: item.tooltip && item.tooltip["cooldown"]
      )
    end)
  end

  # Same values the UI tooltip shows (`properties`); `upgrades` only as a fallback for items
  # without tooltip data, since its numbers are deltas and disagree with the game tooltip.
  defp item_stats(item) do
    tooltip_stats =
      for %{"stats" => stats} <- List.wrap(item.tooltip && item.tooltip["sections"]),
          %{"label" => label, "value" => value} <- stats,
          do: "#{label}: #{value}"

    case tooltip_stats do
      [] -> stat_upgrades(item.raw || %{})
      stats -> stats
    end
  end

  @doc false
  def stat_upgrades(raw) do
    props = raw["properties"] || %{}

    for upgrade <- List.wrap(raw["upgrades"]),
        %{"name" => name, "bonus" => bonus} <- List.wrap(upgrade["property_upgrades"]) do
      prop = if is_map(props[name]), do: props[name], else: %{}
      label = blank_to_nil(prop["label"]) || name
      postfix = (prop["postfix"] || "") |> String.replace(~r/\{[^}]*\}/, "")
      "#{label}: #{bonus}#{postfix}"
    end
  end

  defp blank_to_nil(s) when is_binary(s), do: if(String.trim(s) == "", do: nil, else: s)
  defp blank_to_nil(_), do: nil

  defp write!(path, data) do
    File.write!(path, Jason.encode_to_iodata!(data, pretty: true))
  end
end
