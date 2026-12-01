defmodule Deadlol.Catalog.MappingTest do
  use Deadlol.DataCase, async: true

  alias Deadlol.Catalog
  alias Deadlol.Catalog.{DeadlockItem, LolItem, Mapping}

  test "confidence must be within 0..1" do
    assert %{confidence: [_]} =
             errors_on(Mapping.changeset(%Mapping{}, %{deadlock_item_id: 1, confidence: 1.2}))

    assert %{confidence: [_]} =
             errors_on(Mapping.changeset(%Mapping{}, %{deadlock_item_id: 1, confidence: -0.1}))

    assert Mapping.changeset(%Mapping{}, %{deadlock_item_id: 1, confidence: 0.85}).valid?
  end

  test "tags must belong to the vocabulary" do
    cs =
      Mapping.changeset(%Mapping{}, %{deadlock_item_id: 1, confidence: 0.5, tags: ["ap", "nope"]})

    assert %{tags: ["contains unknown tags: nope"]} = errors_on(cs)
  end

  test "upsert_mapping/2 inserts, updates and respects reviewed" do
    Repo.insert!(%DeadlockItem{id: 10, name: "Tankbuster", slot: "spirit"})
    Repo.insert!(%LolItem{id: 6653, name: "Liandry"})

    assert {:ok, m} =
             Catalog.upsert_mapping(%{
               deadlock_item_id: 10,
               lol_item_id: 6653,
               tags: ["antitank", "ap", "burn"],
               confidence: 0.85,
               reason: "Dano por % de vida"
             })

    assert {:ok, m2} = Catalog.upsert_mapping(%{deadlock_item_id: 10, confidence: 0.7})
    assert m2.id == m.id and m2.confidence == 0.7

    Repo.update!(Ecto.Changeset.change(m2, reviewed: true))

    assert {:ok, :skipped_reviewed} =
             Catalog.upsert_mapping(%{deadlock_item_id: 10, confidence: 0.1})

    assert Catalog.get_mapping_by_deadlock_item(10).confidence == 0.7

    assert %{10 => %{lol_item: %LolItem{id: 6653}}} = Catalog.mappings_by_deadlock_ids([10, 11])
  end

  test "lol_item_id may be nil (no equivalent)" do
    Repo.insert!(%DeadlockItem{id: 11, name: "Some active", slot: "spirit"})

    assert {:ok, %{lol_item_id: nil}} =
             Catalog.upsert_mapping(%{deadlock_item_id: 11, confidence: 0.9})
  end

  test "unknown deadlock item violates the foreign key" do
    assert {:error, cs} = Catalog.upsert_mapping(%{deadlock_item_id: 999, confidence: 0.9})
    assert %{deadlock_item_id: _} = errors_on(cs)
  end
end
