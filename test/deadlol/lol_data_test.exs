defmodule Deadlol.LolDataTest do
  use ExUnit.Case, async: true

  import Deadlol.Fixtures

  alias Deadlol.LolData

  test "latest_version/0 returns the first version" do
    stub_lol_data()
    assert {:ok, "16.23.1"} = LolData.latest_version()
  end

  test "fetch_items/1 filters to SR purchasable completed items, boots and basic components" do
    stub_lol_data()
    assert {:ok, items} = LolData.fetch_items("16.23.1")

    ids = items |> Enum.map(& &1.id) |> Enum.sort()
    # 6653 Liandry, 3165 Morello (completed), 1001/3020/3047 boots, 1052 tome (basic).
    # Excluded: 2003 potion (Consumable), 3340 ward (Trinket), 3916 orb (built from
    # other components), 223020 (Arena copy, not on map 11).
    assert ids == [1001, 1052, 3020, 3047, 3165, 6653]
    assert Enum.all?(items, &(&1.kind == "item"))
  end

  test "fetch_summoner_spells/1 keeps Summoner's Rift spells only" do
    stub_lol_data()
    assert {:ok, spells} = LolData.fetch_summoner_spells("16.23.1")

    # Clareza (ARAM only) and Barreira Jade (other mode) are excluded.
    assert Enum.map(spells, & &1.id) == [4, 6, 14, 21]

    barrier = Enum.find(spells, &(&1.id == 21))
    assert barrier.name == "Barreira"
    assert barrier.kind == "summoner_spell"
    assert barrier.gold_total == nil
    assert barrier.image_url =~ "/cdn/16.23.1/img/spell/SummonerBarrier.png"
    assert barrier.tooltip["cooldown"] == "180s"
    assert [%{"kind" => "passive", "text" => text}] = barrier.tooltip["sections"]
    assert text =~ "Escudo"
  end

  test "fetch_items/1 normalizes fields" do
    stub_lol_data()
    {:ok, items} = LolData.fetch_items("16.23.1")
    liandry = Enum.find(items, &(&1.id == 6653))

    assert liandry.name == "Tormento de Liandry"
    assert liandry.tags == ["Health", "SpellDamage"]
    assert liandry.gold_total == 3000
    assert liandry.ddragon_version == "16.23.1"
    assert liandry.image_url == "http://ddragon.test/cdn/16.23.1/img/item/6653.png"
    assert liandry.description =~ "2% da Vida máxima como Dano Mágico"
    refute liandry.description =~ "<"
    assert liandry.plaintext =~ "inimigos resistentes"
  end

  test "keep?/1 rules" do
    base = %{
      "maps" => %{"11" => true},
      "gold" => %{"purchasable" => true},
      "tags" => ["Damage"],
      "depth" => 3
    }

    assert LolData.keep?(base)
    refute LolData.keep?(Map.put(base, "requiredChampion", "Gangplank"))
    refute LolData.keep?(Map.put(base, "inStore", false))
    refute LolData.keep?(put_in(base, ["maps", "11"], false))
    refute LolData.keep?(put_in(base, ["gold", "purchasable"], false))
    refute LolData.keep?(Map.put(base, "tags", ["Trinket"]))
    refute LolData.keep?(base |> Map.put("depth", 2) |> Map.put("into", ["1"]))
    assert LolData.keep?(base |> Map.merge(%{"depth" => 2, "into" => ["1"], "tags" => ["Boots"]}))
  end

  test "filter_items/2 dedupes by name keeping the lowest id" do
    item = %{
      "name" => "Same",
      "maps" => %{"11" => true},
      "gold" => %{"purchasable" => true, "total" => 1},
      "tags" => []
    }

    assert [%{id: 3001}] = LolData.filter_items(%{"323001" => item, "3001" => item}, "1.0")
  end

  test "server errors map to :server_error" do
    Req.Test.stub(Deadlol.LolData, fn conn -> Plug.Conn.send_resp(conn, 503, "") end)
    assert {:error, :server_error} = LolData.latest_version()
  end
end
