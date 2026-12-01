defmodule Deadlol.Catalog.ExportTest do
  use Deadlol.DataCase, async: false

  import Deadlol.Fixtures

  alias Deadlol.Catalog.{Export, Sync}

  @tag :tmp_dir
  test "writes summarized catalogs sorted by slot/tier and gold", %{tmp_dir: dir} do
    stub_deadlock_api()
    stub_lol_data()
    {:ok, _} = Sync.sync_deadlock()
    {:ok, _} = Sync.sync_lol()

    assert {:ok, %{deadlock_items: 5, lol_items: 10}} = Export.run(dir)

    deadlock = dir |> Path.join("deadlock_items.json") |> File.read!() |> Jason.decode!()
    slots = Enum.map(deadlock, & &1["slot"])

    assert slots ==
             Enum.sort_by(
               slots,
               &Map.fetch!(%{"weapon" => 0, "vitality" => 1, "spirit" => 2}, &1)
             )

    tank = Enum.find(deadlock, &(&1["id"] == 2_121_044_373))

    assert Map.keys(tank) |> Enum.sort() ==
             ~w(cost description id is_active name slot stats tier)

    assert "Current Health Bonus Damage: 5%" in tank["stats"]
    assert "Bonus Health: 100" in tank["stats"]
    refute tank["description"] =~ "<"

    lol = dir |> Path.join("lol_items.json") |> File.read!() |> Jason.decode!()
    golds = Enum.map(lol, &(&1["gold_total"] || 0))
    assert golds == Enum.sort(golds)

    assert %{"kind" => "summoner_spell", "name" => "Barreira", "cooldown" => "180s"} =
             Enum.find(lol, &(&1["id"] == 21))

    assert %{"name" => "Tormento de Liandry", "tags" => ["Health", "SpellDamage"]} =
             Enum.find(lol, &(&1["id"] == 6653))
  end

  test "deadlock stats come from the tooltip (same values as the UI) when present" do
    Deadlol.Repo.insert!(%Deadlol.Catalog.DeadlockItem{
      id: 1,
      name: "Tankbuster",
      slot: "spirit",
      tier: 3,
      raw: %{
        "upgrades" => [%{"property_upgrades" => [%{"name" => "BonusHealth", "bonus" => "100"}]}]
      },
      tooltip: %{
        "cooldown" => nil,
        "sections" => [
          %{"kind" => "innate", "stats" => [%{"label" => "Vida adicional", "value" => "+50"}]}
        ]
      }
    })

    assert [%{"stats" => ["Vida adicional: +50"]}] =
             Export.deadlock_items() |> Jason.encode!() |> Jason.decode!()
  end
end
