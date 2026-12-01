defmodule Deadlol.Catalog.SeedTest do
  use Deadlol.DataCase, async: true

  import Deadlol.Fixtures, only: [path: 1, json!: 1]

  alias Deadlol.Catalog
  alias Deadlol.Catalog.{DeadlockItem, LolItem, Mapping, Seed}

  setup do
    for {id, name, slot} <- [
          {2_121_044_373, "Tankbuster", "spirit"},
          {1_548_066_885, "Extended Magazine", "weapon"},
          {2_829_638_276, "Extra Regen", "vitality"}
        ] do
      Repo.insert!(%DeadlockItem{id: id, name: name, slot: slot})
    end

    Repo.insert!(%LolItem{id: 6653, name: "Liandry's Torment"})
    Repo.insert!(%LolItem{id: 3065, name: "Spirit Visage"})
    :ok
  end

  defp mapping_count, do: Repo.aggregate(Mapping, :count)

  defp seed_with(fun) do
    data = json!("seed_mappings.json") |> fun.()
    with {:ok, entries} <- Seed.validate(data), do: Seed.seed(entries)
  end

  describe "validation" do
    test "rejects non-list JSON" do
      assert {:error, [msg]} = Seed.validate(%{"a" => 1})
      assert msg =~ "must be a list"
    end

    test "reports unknown ids, bad tags, out-of-range confidence, missing reason and duplicates; writes nothing" do
      [a, b, c] = json!("seed_mappings.json")

      data = [
        Map.put(a, "deadlock_item_id", 999),
        Map.merge(b, %{"lol_item_id" => 1, "tags" => ["ap", "nope"]}),
        Map.merge(c, %{"confidence" => 1.5, "reason" => ""}),
        Map.put(c, "confidence", -0.1)
      ]

      assert {:error, errors} = Seed.validate(data)
      text = Enum.join(errors, "\n")

      assert text =~ "unknown deadlock_item_id 999"
      assert text =~ "unknown lol_item_id 1"
      assert text =~ ~s(invalid tags: "nope")
      assert text =~ "confidence must be a number in 0..1, got 1.5"
      assert text =~ "confidence must be a number in 0..1, got -0.1"
      assert text =~ "reason must not be blank"
      assert text =~ "duplicate deadlock_item_id 2829638276"
      assert length(errors) == 7

      assert mapping_count() == 0
    end

    test "run/2 with an invalid file writes nothing" do
      file =
        Path.join(
          System.tmp_dir!(),
          "deadlol_seed_bad_#{System.unique_integer([:positive])}.json"
        )

      [a, b, c] = json!("seed_mappings.json")
      File.write!(file, Jason.encode!([a, b, c, Map.put(a, "tags", ["bogus"])]))
      on_exit(fn -> File.rm(file) end)

      assert {:error, errors} = Seed.run(file)
      assert Enum.any?(errors, &(&1 =~ "duplicate deadlock_item_id 2121044373"))
      assert Enum.any?(errors, &(&1 =~ "invalid tags"))
      assert mapping_count() == 0
    end

    test "reports unreadable and malformed files" do
      assert {:error, [msg]} = Seed.run("/nonexistent/mappings.json")
      assert msg =~ "cannot read file"

      file = Path.join(System.tmp_dir!(), "deadlol_seed_bad_json_#{System.unique_integer()}.json")
      File.write!(file, "[{")
      on_exit(fn -> File.rm(file) end)
      assert {:error, [msg]} = Seed.run(file)
      assert msg =~ "invalid JSON"
    end
  end

  describe "seeding" do
    test "upserts and is idempotent; extra keys are ignored" do
      assert {:ok, %{created: 3, updated: 0, unchanged: 0, skipped_reviewed: 0}} =
               Seed.run(path("seed_mappings.json"))

      tank = Catalog.get_mapping_by_deadlock_item(2_121_044_373)
      assert tank.lol_item_id == 6653
      assert tank.tags == ["antitank", "ap", "burn"]
      assert tank.confidence == 0.85
      assert tank.deadlock_patch == "6891"
      assert Catalog.get_mapping_by_deadlock_item(1_548_066_885).lol_item_id == nil
      assert Catalog.get_mapping_by_deadlock_item(2_829_638_276).confidence == 1.0

      assert {:ok, %{created: 0, updated: 0, unchanged: 3, skipped_reviewed: 0}} =
               Seed.run(path("seed_mappings.json"))

      assert mapping_count() == 3

      assert {:ok, %{created: 0, updated: 1, unchanged: 2}} =
               seed_with(fn [a | rest] -> [Map.put(a, "confidence", 0.7) | rest] end)

      assert Catalog.get_mapping_by_deadlock_item(2_121_044_373).confidence == 0.7
    end

    test "reviewed mappings are not overwritten unless forced" do
      {:ok, _} = Seed.run(path("seed_mappings.json"))

      Catalog.get_mapping_by_deadlock_item(2_121_044_373)
      |> Ecto.Changeset.change(reviewed: true, confidence: 0.95, reason: "Revisado")
      |> Repo.update!()

      assert {:ok, %{skipped_reviewed: 1, unchanged: 2, updated: 0, created: 0}} =
               Seed.run(path("seed_mappings.json"))

      m = Catalog.get_mapping_by_deadlock_item(2_121_044_373)
      assert m.confidence == 0.95 and m.reason == "Revisado"

      assert {:ok, %{updated: 1, skipped_reviewed: 0}} =
               Seed.run(path("seed_mappings.json"), force: true)

      m = Catalog.get_mapping_by_deadlock_item(2_121_044_373)
      assert m.confidence == 0.85 and m.reviewed
    end
  end
end
