defmodule Deadlol.DeadlockApiTest do
  use ExUnit.Case, async: false

  import Deadlol.Fixtures

  alias Deadlol.DeadlockApi
  alias Deadlol.DeadlockApi.Cache

  setup do
    Cache.clear()
    Req.Test.verify_on_exit!()
    :ok
  end

  describe "fetch_items/0" do
    test "keeps only shopable upgrades and normalizes them" do
      stub_deadlock_api()
      assert {:ok, items} = DeadlockApi.fetch_items()

      names = Enum.map(items, & &1.name)
      assert "Tankbuster" in names
      refute "Ammo Scavenger" in names
      refute "Soul Urn" in names
      assert length(items) == 5

      tank = Enum.find(items, &(&1.id == 2_121_044_373))
      assert tank.slot == "spirit"
      assert tank.tier == 3
      assert tank.cost == 3200
      assert tank.is_active == false
      assert tank.image_url =~ "items/spirit/tankbuster.png"
      assert tank.description =~ "causing abilities dealing more than 165 damage"
      refute tank.description =~ "<"
      assert tank.raw["class_name"] == "upgrade_magic_shock"

      assert Enum.find(items, &(&1.name == "Cultist Sacrifice")).is_active
    end
  end

  describe "fetch_heroes/0" do
    test "normalizes heroes with small icon" do
      stub_deadlock_api()
      assert {:ok, heroes} = DeadlockApi.fetch_heroes()
      assert %{id: 7, name: "Wraith", image_url: url} = Enum.find(heroes, &(&1.id == 7))
      assert url =~ "wraith_sm.png"
      assert length(heroes) == 2
    end
  end

  describe "get_build/2" do
    test "normalizes the build preserving category and mod order" do
      stub_deadlock_api()
      assert {:ok, build} = DeadlockApi.get_build(1054)

      assert build.build_id == 1054
      assert build.hero_id == 7
      assert build.name == "khazix rank 1"
      assert build.version == 1
      assert build.author_account_id == 175_234_713
      assert %DateTime{} = build.updated_at
      assert Enum.map(build.categories, & &1.name) |> hd() == "lane"

      [lane | _] = build.categories
      assert lane.optional == false

      assert Enum.map(lane.mods, & &1.ability_id) ==
               [
                 1_548_066_885,
                 1_009_965_641,
                 2_829_638_276,
                 1_710_079_648,
                 754_480_263,
                 393_974_127
               ]

      assert %{annotation: nil, imbue_target_ability_id: nil} = hd(lane.mods)

      expected_ids =
        for b <- json!("build_query.json"),
            c <- b["hero_build"]["details"]["mod_categories"],
            m <- c["mods"],
            do: m["ability_id"]

      assert Enum.flat_map(build.categories, fn c -> Enum.map(c.mods, & &1.ability_id) end) ==
               expected_ids
    end

    test "accepts string ids" do
      stub_deadlock_api()
      assert {:ok, %{build_id: 1054}} = DeadlockApi.get_build("1054", "")
    end

    test "rejects invalid ids without calling the API" do
      assert {:error, :invalid_id} = DeadlockApi.get_build("abc")
      assert {:error, :invalid_id} = DeadlockApi.get_build(1054, "x")
    end

    test "empty primary result without hero_id is :not_found and does not fall back" do
      stub_deadlock_api(%{
        "/v1/builds" => fn conn -> Req.Test.json(conn, []) end,
        "/v1/builds/7/1054" => fn _ -> flunk("fallback must not be called") end
      })

      assert {:error, :not_found} = DeadlockApi.get_build(1054)
    end

    test "falls back to /v1/builds/{hero}/{build} when primary is empty and hero_id given" do
      parent = self()

      stub_deadlock_api(%{
        "/v1/builds" => fn conn -> Req.Test.json(conn, []) end,
        "/v1/builds/7/1054" => fn conn ->
          send(parent, :fallback_called)
          Req.Test.json(conn, json!("build_hero.json"))
        end
      })

      assert {:ok, %{build_id: 1054, hero_id: 7}} = DeadlockApi.get_build(1054, 7)
      assert_received :fallback_called
    end

    test "fallback 404 maps to :not_found" do
      stub_deadlock_api(%{"/v1/builds" => fn conn -> Req.Test.json(conn, []) end})
      assert {:error, :not_found} = DeadlockApi.get_build(999_999, 3)
    end

    test "does not fall back when the primary endpoint errors" do
      stub_deadlock_api(%{
        "/v1/builds" => fn conn -> Plug.Conn.send_resp(conn, 500, "boom") end,
        "/v1/builds/7/1054" => fn _ -> flunk("fallback must not be called") end
      })

      assert {:error, :server_error} = DeadlockApi.get_build(1054, 7)
    end

    test "429 is retried 3 times then mapped to :rate_limited" do
      Req.Test.expect(Deadlol.DeadlockApi, 4, fn conn ->
        Plug.Conn.send_resp(conn, 429, "slow down")
      end)

      assert {:error, :rate_limited} = DeadlockApi.get_build(1054)
    end

    test "429 followed by success recovers" do
      Req.Test.expect(Deadlol.DeadlockApi, fn conn -> Plug.Conn.send_resp(conn, 429, "") end)

      Req.Test.expect(Deadlol.DeadlockApi, fn conn ->
        Req.Test.json(conn, json!("build_query.json"))
      end)

      assert {:ok, %{build_id: 1054}} = DeadlockApi.get_build(1054)
    end

    test "500 maps to :server_error without retrying" do
      Req.Test.expect(Deadlol.DeadlockApi, 1, fn conn -> Plug.Conn.send_resp(conn, 500, "") end)
      assert {:error, :server_error} = DeadlockApi.get_build(1054)
    end

    test "404 maps to :not_found" do
      Req.Test.expect(Deadlol.DeadlockApi, fn conn -> not_found(conn) end)
      assert {:error, :not_found} = DeadlockApi.get_build(1054)
    end

    test "transport timeout maps to :timeout" do
      Req.Test.expect(Deadlol.DeadlockApi, fn conn -> Req.Test.transport_error(conn, :timeout) end)

      assert {:error, :timeout} = DeadlockApi.get_build(1054)
    end

    test "successful builds are cached" do
      Req.Test.expect(Deadlol.DeadlockApi, 1, fn conn ->
        Req.Test.json(conn, json!("build_query.json"))
      end)

      assert {:ok, build} = DeadlockApi.get_build(1054)
      assert {:ok, ^build} = DeadlockApi.get_build(1054)
    end

    test "errors are not cached" do
      Req.Test.expect(Deadlol.DeadlockApi, fn conn -> Plug.Conn.send_resp(conn, 500, "") end)

      Req.Test.expect(Deadlol.DeadlockApi, fn conn ->
        Req.Test.json(conn, json!("build_query.json"))
      end)

      assert {:error, :server_error} = DeadlockApi.get_build(1054)
      assert {:ok, _} = DeadlockApi.get_build(1054)
    end
  end

  describe "Cache" do
    test "entries expire after the TTL" do
      Cache.put(:k, 1, 50)
      assert {:ok, 1} = Cache.get(:k)
      Cache.put(:expired, 1, 1)
      Process.sleep(5)
      assert :miss = Cache.get(:expired)
    end

    test "ttl <= 0 disables caching" do
      Cache.put(:zero, 1, 0)
      assert :miss = Cache.get(:zero)
    end
  end
end
