defmodule Deadlol.TranslatorTest do
  use Deadlol.DataCase, async: false

  import Deadlol.Fixtures

  alias Deadlol.Catalog
  alias Deadlol.Catalog.{DeadlockHero, DeadlockItem, LolItem}
  alias Deadlol.DeadlockApi.Cache
  alias Deadlol.Translator

  @mag 1_548_066_885
  @monster 1_009_965_641
  @regen 2_829_638_276
  @tank 2_121_044_373

  setup do
    Cache.clear()

    Repo.insert!(%DeadlockItem{id: @mag, name: "Extended Magazine", slot: "weapon", tier: 1})
    Repo.insert!(%DeadlockItem{id: @monster, name: "Monster Rounds", slot: "weapon", tier: 1})
    Repo.insert!(%DeadlockItem{id: @regen, name: "Extra Regen", slot: "vitality", tier: 1})
    Repo.insert!(%DeadlockItem{id: @tank, name: "Tankbuster", slot: "spirit", tier: 3})
    Repo.insert!(%LolItem{id: 6653, name: "Liandry's Torment"})
    Repo.insert!(%LolItem{id: 3065, name: "Spirit Visage"})
    Repo.insert!(%DeadlockHero{id: 7, name: "Wraith", image_url: "https://x/wraith_sm.png"})

    {:ok, _} =
      Catalog.upsert_mapping(%{
        deadlock_item_id: @tank,
        lol_item_id: 6653,
        tags: ["antitank", "ap", "burn"],
        confidence: 0.85,
        reason: "Dano por % de vida"
      })

    {:ok, _} =
      Catalog.upsert_mapping(%{
        deadlock_item_id: @regen,
        lol_item_id: 3065,
        tags: ["hp"],
        confidence: 0.5,
        reason: "Regeneração"
      })

    {:ok, _} =
      Catalog.upsert_mapping(%{
        deadlock_item_id: @mag,
        lol_item_id: nil,
        tags: ["utility"],
        confidence: 0.3,
        reason: "Sem análogo"
      })

    :ok
  end

  defp mod(id, extra \\ %{}),
    do: Map.merge(%{ability_id: id, annotation: nil, imbue_target_ability_id: nil}, extra)

  defp build(categories) do
    %{
      build_id: 42,
      hero_id: 7,
      name: "Test build",
      description: "desc",
      version: 3,
      author_account_id: 99,
      updated_at: ~U[2026-11-30 12:00:00Z],
      categories: categories
    }
  end

  defp cat(name, mods, optional \\ false),
    do: %{name: name, description: "#{name} desc", optional: optional, mods: mods}

  test "min_confidence/0 reads app config with 0.6 default" do
    assert Translator.min_confidence() == 0.6
  end

  test "header, rows with and without equivalent, order, unknown ids and summary" do
    b =
      build([
        cat("lane", [
          mod(@tank, %{annotation: "rush", imbue_target_ability_id: 123}),
          mod(@mag),
          mod(@monster),
          mod(424_242)
        ]),
        cat("abilities only", [mod(1), mod(2)]),
        cat("late", [mod(@tank), mod(@regen)], true)
      ])

    assert {:ok, %{header: header, sections: sections, summary: summary}} =
             Translator.translate_build(b)

    assert header == %{
             build_id: 42,
             name: "Test build",
             description: "desc",
             version: 3,
             author_account_id: 99,
             updated_at: ~U[2026-11-30 12:00:00Z],
             hero: %{id: 7, name: "Wraith", image_url: "https://x/wraith_sm.png"}
           }

    # empty section dropped, order kept
    assert Enum.map(sections, & &1.name) == ["lane", "late"]
    [lane, late] = sections
    assert %{description: "lane desc", optional: false} = lane
    assert late.optional

    # unknown id 424242 skipped, order preserved, duplicates kept
    assert Enum.map(lane.rows, & &1.deadlock_item.id) == [@tank, @mag, @monster]
    assert Enum.map(late.rows, & &1.deadlock_item.id) == [@tank, @regen]

    [tank, mag, monster] = lane.rows

    assert %{
             deadlock_item: %DeadlockItem{name: "Tankbuster"},
             lol_item: %LolItem{id: 6653},
             candidate_lol_item: %LolItem{id: 6653},
             tags: ["antitank", "ap", "burn"],
             confidence: 0.85,
             reason: "Dano por % de vida",
             annotation: "rush",
             imbue_target_ability_id: 123
           } = tank

    # mapped with no equivalent
    assert %{lol_item: nil, candidate_lol_item: nil, tags: ["utility"], confidence: 0.3} = mag
    assert mag.reason == "Sem análogo"

    # no mapping row at all
    assert %{lol_item: nil, candidate_lol_item: nil, tags: [], confidence: nil, reason: nil} =
             monster

    # below threshold: hidden but candidate kept
    [_, regen] = late.rows
    assert %{lol_item: nil, candidate_lol_item: %LolItem{id: 3065}, confidence: 0.5} = regen

    assert summary == %{total: 5, matched: 2}
  end

  test "confidence threshold is configurable" do
    previous = Application.get_env(:deadlol, :min_confidence)
    Application.put_env(:deadlol, :min_confidence, 0.4)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:deadlol, :min_confidence, previous),
        else: Application.delete_env(:deadlol, :min_confidence)
    end)

    {:ok, %{sections: [s], summary: summary}} =
      Translator.translate_build(build([cat("x", [mod(@regen), mod(@tank)])]))

    assert [%{lol_item: %LolItem{id: 3065}}, %{lol_item: %LolItem{id: 6653}}] = s.rows
    assert summary == %{total: 2, matched: 2}

    Application.put_env(:deadlol, :min_confidence, 0.9)

    {:ok, %{sections: [s], summary: summary}} =
      Translator.translate_build(build([cat("x", [mod(@regen), mod(@tank)])]))

    assert Enum.all?(s.rows, &is_nil(&1.lol_item))
    assert Enum.all?(s.rows, &match?(%LolItem{}, &1.candidate_lol_item))
    assert summary == %{total: 2, matched: 0}
  end

  test "unknown hero gives nil hero; build with no known items gives empty result" do
    b = %{build([cat("a", [mod(5)])]) | hero_id: 12_345}

    assert {:ok, %{header: %{hero: nil}, sections: [], summary: %{total: 0, matched: 0}}} =
             Translator.translate_build(b)
  end

  describe "translate/2" do
    test "fetches the build through the API and translates it" do
      stub_deadlock_api()

      assert {:ok, %{header: header, sections: sections, summary: summary}} =
               Translator.translate(1054)

      assert header.build_id == 1054
      assert header.name == "khazix rank 1"
      assert header.hero.name == "Wraith"

      # only "lane" contains catalog items (mag, monster, regen); other sections dropped
      assert [%{name: "lane", rows: rows}] = sections
      assert Enum.map(rows, & &1.deadlock_item.id) == [@mag, @monster, @regen]
      assert summary == %{total: 3, matched: 0}
    end

    test "passes API errors through unchanged" do
      stub_deadlock_api()
      assert {:error, :not_found} = Translator.translate(999)

      Req.Test.stub(Deadlol.DeadlockApi, fn conn ->
        conn |> Plug.Conn.put_status(429) |> Req.Test.json(%{"error" => "slow down"})
      end)

      assert {:error, :rate_limited} = Translator.translate(1055)
      assert {:error, :invalid_id} = Translator.translate("abc")
    end
  end
end
