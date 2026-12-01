defmodule DeadlolWeb.HomeLiveTest do
  use DeadlolWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  test "renders the form and the example link", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")

    assert html =~ "ID da build"
    assert html =~ "ID do herói (opcional)"
    assert has_element?(view, ~s|#example-link[href="/builds/1054"]|)
  end

  test "shows pt-BR validation errors on change", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html =
      view
      |> form("#build-form", build: %{build_id: "abc", hero_id: "x1"})
      |> render_change()

    assert html =~ "deve ser um número inteiro positivo"

    html =
      view
      |> form("#build-form", build: %{build_id: "", hero_id: ""})
      |> render_change()

    assert html =~ "informe o ID da build"
  end

  test "rejects invalid submissions without navigating", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html =
      view
      |> form("#build-form", build: %{build_id: "-5"})
      |> render_submit()

    assert html =~ "deve ser um número inteiro positivo"
  end

  test "navigates to the build page on submit", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: "/builds/1054"}}} =
             view
             |> form("#build-form", build: %{build_id: " 1054 ", hero_id: ""})
             |> render_submit()
  end

  test "includes hero_id in the URL when given", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: "/builds/1054?hero_id=7"}}} =
             view
             |> form("#build-form", build: %{build_id: "1054", hero_id: "7"})
             |> render_submit()
  end
end
