defmodule Deadlol.Translator do
  @moduledoc """
  Translates a Deadlock build into rows pairing each Deadlock item with its
  closest League of Legends item (when the mapping is confident enough).

  Result contract (`translate_build/1`):

      %{
        header: %{build_id, name, description, version, author_account_id, updated_at,
                  hero: %{id, name, image_url} | nil},
        sections: [%{name, description, optional, rows: [row]}],
        summary: %{total: integer, matched: integer}
      }

      row = %{
        deadlock_item: %DeadlockItem{},
        lol_item: %LolItem{} | nil,            # only when mapped AND confidence >= min_confidence/0
        candidate_lol_item: %LolItem{} | nil,  # mapped item regardless of the threshold
        tags: [String.t()], confidence: float | nil, reason: String.t() | nil,
        annotation: String.t() | nil,
        imbue_target_ability_id: integer | nil
      }

  Build order is preserved. Mods whose `ability_id` is not a known shop item
  (abilities, removed items) are skipped, and sections left empty are dropped.
  Duplicate items within a build are kept.
  """
  alias Deadlol.Catalog
  alias Deadlol.Catalog.{DeadlockItem, LolItem, Mapping}
  alias Deadlol.DeadlockApi

  @type row :: %{
          deadlock_item: DeadlockItem.t(),
          lol_item: LolItem.t() | nil,
          candidate_lol_item: LolItem.t() | nil,
          tags: [String.t()],
          confidence: float() | nil,
          reason: String.t() | nil,
          annotation: String.t() | nil,
          imbue_target_ability_id: integer() | nil
        }

  @type result :: %{
          header: map(),
          sections: [%{name: term(), description: term(), optional: boolean(), rows: [row()]}],
          summary: %{total: non_neg_integer(), matched: non_neg_integer()}
        }

  @doc "Minimum confidence for showing a LoL equivalent (`config :deadlol, min_confidence: 0.6`)."
  @spec min_confidence() :: float()
  def min_confidence, do: Application.get_env(:deadlol, :min_confidence, 0.6)

  @doc "Fetches the build from the Deadlock API and translates it. API errors pass through unchanged."
  @spec translate(integer() | String.t(), integer() | String.t() | nil) ::
          {:ok, result()} | {:error, DeadlockApi.error()}
  def translate(build_id, hero_id \\ nil) do
    with {:ok, build} <- DeadlockApi.get_build(build_id, hero_id) do
      translate_build(build)
    end
  end

  @doc "Translates an already-normalized build (see `Deadlol.DeadlockApi.get_build/2`)."
  @spec translate_build(DeadlockApi.build()) :: {:ok, result()}
  def translate_build(build) do
    categories = build[:categories] || []
    ids = for cat <- categories, mod <- cat.mods, is_integer(mod.ability_id), do: mod.ability_id

    items = Catalog.deadlock_items_by_ids(ids)
    mappings = Catalog.mappings_by_deadlock_ids(Map.keys(items))
    threshold = min_confidence()

    sections =
      categories
      |> Enum.map(fn cat ->
        %{
          name: cat.name,
          description: cat.description,
          optional: cat.optional,
          rows: build_rows(cat.mods, items, mappings, threshold)
        }
      end)
      |> Enum.reject(&(&1.rows == []))

    rows = Enum.flat_map(sections, & &1.rows)

    {:ok,
     %{
       header: header(build),
       sections: sections,
       summary: %{total: length(rows), matched: Enum.count(rows, &(&1.lol_item != nil))}
     }}
  end

  defp build_rows(mods, items, mappings, threshold) do
    Enum.flat_map(mods, fn mod ->
      case Map.get(items, mod.ability_id) do
        nil -> []
        item -> [row(item, Map.get(mappings, item.id), mod, threshold)]
      end
    end)
  end

  defp row(item, nil, mod, _threshold) do
    %{
      deadlock_item: item,
      lol_item: nil,
      candidate_lol_item: nil,
      tags: [],
      confidence: nil,
      reason: nil,
      annotation: mod.annotation,
      imbue_target_ability_id: mod.imbue_target_ability_id
    }
  end

  defp row(item, %Mapping{} = m, mod, threshold) do
    candidate = if m.lol_item_id, do: m.lol_item

    %{
      deadlock_item: item,
      lol_item: if(candidate && m.confidence >= threshold, do: candidate),
      candidate_lol_item: candidate,
      tags: m.tags || [],
      confidence: m.confidence,
      reason: m.reason,
      annotation: mod.annotation,
      imbue_target_ability_id: mod.imbue_target_ability_id
    }
  end

  defp header(build) do
    %{
      build_id: build[:build_id],
      name: build[:name],
      description: build[:description],
      version: build[:version],
      author_account_id: build[:author_account_id],
      updated_at: build[:updated_at],
      hero: hero(build[:hero_id])
    }
  end

  defp hero(id) when is_integer(id) do
    case Catalog.get_hero(id) do
      nil -> nil
      h -> %{id: h.id, name: h.name, image_url: h.image_url}
    end
  end

  defp hero(_), do: nil
end
