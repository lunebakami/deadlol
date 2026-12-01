defmodule DeadlolWeb.BuildLiveTest do
  # Not async: the LiveView fetches the build in a separate task, so the
  # Req.Test stubs are shared globally for these tests.
  use DeadlolWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Deadlol.Repo
  alias Deadlol.Catalog.{DeadlockHero, DeadlockItem, LolItem, Mapping}
  alias Deadlol.Fixtures

  setup {Req.Test, :set_req_test_to_shared}

  # Sync tests run after all async ones, so clearing the shared build cache is safe.
  setup do
    Deadlol.DeadlockApi.Cache.clear()
    :ok
  end

  defp insert_catalog! do
    Repo.insert!(%DeadlockHero{id: 7, name: "Lash", image_url: "https://img.test/lash.png"})

    Repo.insert!(%DeadlockItem{
      id: 1_548_066_885,
      name: "Extended Magazine",
      slot: "weapon",
      tier: 1,
      cost: 800,
      image_url: "https://img.test/mag.png",
      tooltip: %{
        "cooldown" => "14s",
        "sections" => [
          %{
            "kind" => "passive",
            "title" => nil,
            "text" => "Aumenta o tamanho do pente.",
            "stats" => [%{"label" => "Munição", "value" => "+30%"}]
          }
        ]
      }
    })

    Repo.insert!(%DeadlockItem{
      id: 1_009_965_641,
      name: "Monster Rounds",
      slot: "weapon",
      tier: 1,
      cost: 800
    })

    Repo.insert!(%DeadlockItem{
      id: 2_829_638_276,
      name: "Extra Regen",
      slot: "vitality",
      tier: 1,
      cost: 800
    })

    Repo.insert!(%LolItem{
      id: 1042,
      name: "Adaga",
      gold_total: 250,
      image_url: "https://img.test/dagger.png",
      description: "Velocidade de ataque básica."
    })

    Repo.insert!(%Mapping{
      deadlock_item_id: 1_548_066_885,
      lol_item_id: 1042,
      tags: ["attack_speed"],
      confidence: 0.8,
      reason: "Ambos aumentam a cadência de ataque"
    })

    Repo.insert!(%Mapping{
      deadlock_item_id: 1_009_965_641,
      lol_item_id: nil,
      tags: [],
      confidence: 0.0,
      reason: "Dano contra tropas não tem análogo"
    })

    :ok
  end

  test "renders the translated build after loading", %{conn: conn} do
    insert_catalog!()
    Fixtures.stub_deadlock_api()

    {:ok, view, html} = live(conn, ~p"/builds/1054")
    assert html =~ "Carregando build"

    html = render_async(view)

    assert html =~ "khazix rank 1"
    assert html =~ "Lash"
    assert html =~ "175234713"

    # Row with an equivalent.
    assert has_element?(view, "article", "Extended Magazine")
    assert has_element?(view, "article .lol-item", "Adaga")
    assert html =~ "Velocidade de ataque"
    assert html =~ "Confiança 80%"
    assert html =~ "Ambos aumentam a cadência de ataque"

    # Rows without an equivalent.
    assert has_element?(view, "article .no-equivalent", "Dano contra tropas não tem análogo")
    assert has_element?(view, "article .no-equivalent", "Este item ainda não foi mapeado")

    assert html =~ "1 de 3 itens com equivalente"
    assert has_element?(view, "#section-0 h2", "lane")
  end

  test "renders a summoner spell equivalent with its cooldown instead of gold", %{conn: conn} do
    insert_catalog!()

    Repo.insert!(%LolItem{
      id: 21,
      name: "Barreira",
      kind: "summoner_spell",
      image_url: "https://img.test/barrier.png",
      tooltip: %{"cooldown" => "180s", "sections" => []}
    })

    Repo.insert!(%Mapping{
      deadlock_item_id: 2_829_638_276,
      lol_item_id: 21,
      tags: ["shield"],
      confidence: 0.8,
      reason: "Escudo curto sob demanda"
    })

    Fixtures.stub_deadlock_api()
    {:ok, view, _html} = live(conn, ~p"/builds/1054")
    render_async(view)

    assert has_element?(view, "article .lol-item", "Barreira")
    assert has_element?(view, "article .summoner-spell", "Feitiço de invocador")
    assert has_element?(view, "article .summoner-spell", "recarga 180s")
  end

  test "collapses rows without an equivalent per section", %{conn: conn} do
    insert_catalog!()
    Fixtures.stub_deadlock_api()

    {:ok, view, _html} = live(conn, ~p"/builds/1054")
    render_async(view)

    # Matched row stays visible, outside the collapse.
    assert has_element?(view, "#section-0 > div article", "Extended Magazine")
    refute has_element?(view, "#unmatched-0 article", "Extended Magazine")

    # Rows without equivalent live inside a closed <details>.
    assert has_element?(view, "#section-0", "1 de 3 com equivalente")
    assert has_element?(view, "#unmatched-0 summary", "2 itens sem equivalente")
    assert has_element?(view, "#unmatched-0 article", "Monster Rounds")
    assert has_element?(view, "#unmatched-0 article", "Extra Regen")
    refute has_element?(view, "#unmatched-0[open]")
  end

  test "renders item tooltips from the local catalog", %{conn: conn} do
    insert_catalog!()
    Fixtures.stub_deadlock_api()

    {:ok, view, _html} = live(conn, ~p"/builds/1054")
    render_async(view)

    tip = element(view, "[id$='-dl-tip']", "Extended Magazine")
    tip_html = render(tip)
    assert tip_html =~ "14s"
    assert tip_html =~ "Passivo"
    assert tip_html =~ "Munição"
    assert tip_html =~ "+30%"
    assert tip_html =~ "Aumenta o tamanho do pente."

    # LoL item without structured tooltip falls back to its description.
    assert has_element?(view, "[id$='-lol-tip']", "Velocidade de ataque básica.")
  end

  test "shows not found with a hero_id hint", %{conn: conn} do
    Fixtures.stub_deadlock_api()

    {:ok, view, _html} = live(conn, ~p"/builds/987654321")
    html = render_async(view)

    assert html =~ "Build não encontrada"
    assert html =~ "hero_id"
  end

  test "shows rate limited with a retry button", %{conn: conn} do
    Fixtures.stub_deadlock_api(%{
      "/v1/builds" => fn conn ->
        conn
        |> Plug.Conn.put_status(429)
        |> Req.Test.json(%{"error" => "Too many requests"})
      end
    })

    {:ok, view, _html} = live(conn, ~p"/builds/876543210")
    html = render_async(view)

    assert html =~ "Muitas requisições, tente em instantes"
    assert has_element?(view, "#retry-button")

    view |> element("#retry-button") |> render_click()
    assert render_async(view) =~ "Muitas requisições"
  end

  test "shows invalid id state", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/builds/abc")
    assert render_async(view) =~ "ID inválido"
  end
end
