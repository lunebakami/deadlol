defmodule Deadlol.Fixtures do
  @moduledoc "Helpers to read JSON fixtures and stub the HTTP clients with Req.Test."

  @dir Path.expand("../fixtures", __DIR__)

  def path(name), do: Path.join(@dir, name)
  def json!(name), do: name |> path() |> File.read!() |> Jason.decode!()

  @doc """
  Stubs the Deadlock API with the fixtures. `overrides` maps request paths to
  functions `fn conn -> conn end` that take precedence.
  """
  def stub_deadlock_api(overrides \\ %{}) do
    Req.Test.stub(Deadlol.DeadlockApi, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      case Map.fetch(overrides, conn.request_path) do
        {:ok, fun} ->
          fun.(conn)

        :error ->
          case conn.request_path do
            "/v1/assets/items" -> Req.Test.json(conn, json!("deadlock_items.json"))
            "/v1/assets/heroes" -> Req.Test.json(conn, json!("deadlock_heroes.json"))
            "/v1/builds" -> builds_query(conn)
            "/v1/builds/7/1054" -> Req.Test.json(conn, json!("build_hero.json"))
            _ -> not_found(conn)
          end
      end
    end)
  end

  defp builds_query(conn) do
    case conn.query_params do
      %{"build_id" => "1054"} -> Req.Test.json(conn, json!("build_query.json"))
      _ -> Req.Test.json(conn, [])
    end
  end

  def not_found(conn) do
    conn
    |> Plug.Conn.put_status(404)
    |> Req.Test.json(%{"status" => 404, "error" => "Build not found"})
  end

  def stub_lol_data(items_fixture \\ "lol_items.json") do
    Req.Test.stub(Deadlol.LolData, fn conn ->
      case conn.request_path do
        "/api/versions.json" -> Req.Test.json(conn, json!("lol_versions.json"))
        "/cdn/16.23.1/data/pt_BR/item.json" -> Req.Test.json(conn, json!(items_fixture))
        "/cdn/16.23.1/data/pt_BR/summoner.json" -> Req.Test.json(conn, json!("lol_summoner.json"))
        _ -> conn |> Plug.Conn.send_resp(404, "Not Found")
      end
    end)
  end
end
