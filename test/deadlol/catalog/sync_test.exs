defmodule Deadlol.Catalog.SyncTest do
  use Deadlol.DataCase, async: false

  import Deadlol.Fixtures

  alias Deadlol.Catalog
  alias Deadlol.Catalog.{DeadlockItem, LolItem, Sync}

  setup do
    stub_deadlock_api()
    stub_lol_data()
    :ok
  end

  describe "sync_deadlock/0" do
    test "inserts items and heroes, and is idempotent" do
      assert {:ok, %{items: items, heroes: heroes}} = Sync.sync_deadlock()
      assert %{created: 5, updated: 0, unchanged: 0, removed: 0} = items
      assert %{created: 2, updated: 0, removed: 0} = heroes

      tank = Catalog.get_deadlock_item(2_121_044_373)
      assert tank.name == "Tankbuster"
      assert tank.slot == "spirit"
      assert tank.raw["name"] == "Tankbuster"
      assert %DateTime{} = tank.synced_at
      assert Catalog.get_hero(7).name == "Wraith"

      assert {:ok, %{items: items2, heroes: heroes2}} = Sync.sync_deadlock()
      assert %{created: 0, updated: 0, unchanged: 5, removed: 0} = items2
      assert %{created: 0, updated: 0, unchanged: 2, removed: 0} = heroes2
      assert Repo.aggregate(DeadlockItem, :count) == 5
    end

    test "counts updates and removes stale rows not referenced by mappings" do
      {:ok, _} = Sync.sync_deadlock()

      Repo.update_all(from(i in DeadlockItem, where: i.id == 2_121_044_373), set: [cost: 1])
      Repo.insert!(%DeadlockItem{id: 1, name: "Old item", slot: "weapon"})
      Repo.insert!(%DeadlockItem{id: 2, name: "Old mapped item", slot: "spirit"})
      {:ok, _} = Catalog.upsert_mapping(%{deadlock_item_id: 2, lol_item_id: nil, confidence: 0.5})

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:ok, %{items: stats}} = Sync.sync_deadlock()
          send(self(), {:stats, stats})
        end)

      assert_received {:stats, stats}
      assert log =~ "referenced by mappings"
      assert %{created: 0, updated: 1, unchanged: 4, removed: 1, kept_referenced: [2]} = stats
      assert Catalog.get_deadlock_item(1) == nil
      assert Catalog.get_deadlock_item(2)
      assert Catalog.get_deadlock_item(2_121_044_373).cost == 3200
    end
  end

  describe "sync_lol/1" do
    test "inserts filtered LoL items and summoner spells, and is idempotent" do
      assert {:ok, %{version: "16.23.1", items: stats}} = Sync.sync_lol()
      # 6 items + 4 Summoner's Rift spells.
      assert %{created: 10, updated: 0, removed: 0} = stats

      assert %{kind: "summoner_spell", name: "Flash"} = Catalog.get_lol_item(4)
      assert %{kind: "item"} = Catalog.get_lol_item(6653)

      liandry = Catalog.get_lol_item(6653)
      assert liandry.tags == ["Health", "SpellDamage"]
      assert liandry.gold_total == 3000
      assert liandry.ddragon_version == "16.23.1"

      assert %{"sections" => [%{"kind" => "stats"} | passives]} = liandry.tooltip
      assert Enum.map(passives, & &1["title"]) == ["Tormento", "Sofrimento"]

      assert {:ok, %{items: stats2}} = Sync.sync_lol("16.23.1")
      assert %{created: 0, updated: 0, unchanged: 10, removed: 0} = stats2
      assert Repo.aggregate(LolItem, :count) == 10
    end

    test "propagates API errors" do
      Req.Test.stub(Deadlol.LolData, fn conn -> Plug.Conn.send_resp(conn, 500, "") end)
      assert {:error, :server_error} = Sync.sync_lol()
    end
  end
end
