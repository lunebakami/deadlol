defmodule Deadlol.Catalog.TooltipTest do
  use ExUnit.Case, async: true

  alias Deadlol.Catalog.Tooltip

  describe "from_deadlock/1" do
    @raw %{
      "properties" => %{
        "BonusHealth" => %{"label" => "Vida adicional", "prefix" => "{s:sign}", "value" => "50"},
        "Damage" => %{"label" => "Dano", "value" => "40"},
        "CurrentHealthDamage" => %{
          "label" => "Vida atual como dano",
          "postfix" => "%",
          "value" => "7.5"
        },
        "BonusMoveSpeed" => %{"label" => "Vel. de mov.", "prefix" => "{s:sign}", "value" => "2m"},
        "Unused" => %{"label" => "Zerado", "value" => "0"},
        "AbilityCooldown" => %{"label" => "Recarga", "value" => "14"}
      },
      "tooltip_sections" => [
        %{
          "section_type" => "innate",
          "section_attributes" => [
            %{"properties" => ["BonusHealth", "BonusMoveSpeed", "Unused", "Missing"]}
          ]
        },
        %{
          "section_type" => "passive",
          "section_attributes" => [
            %{
              "loc_string" =>
                ~s(Causa <span class="highlight">165</span> de dano <svg><path d="M0"/></svg>extra.),
              "important_properties" => ["Damage", "CurrentHealthDamage", "AbilityCooldown"]
            }
          ]
        }
      ]
    }

    test "builds sections with formatted stats and plain text" do
      tooltip = Tooltip.from_deadlock(@raw)

      assert tooltip["cooldown"] == "14s"

      assert [innate, passive] = tooltip["sections"]

      assert innate == %{
               "kind" => "innate",
               "title" => nil,
               "text" => nil,
               "stats" => [
                 %{"label" => "Vida adicional", "value" => "+50"},
                 %{"label" => "Vel. de mov.", "value" => "+2m"}
               ]
             }

      assert passive["kind"] == "passive"
      assert passive["text"] == "Causa 165 de dano extra."

      # Cooldown is shown once in the header, never as a stat line.
      assert passive["stats"] == [
               %{"label" => "Dano", "value" => "40"},
               %{"label" => "Vida atual como dano", "value" => "7.5%"}
             ]
    end

    test "merges adjacent attribute groups of the same section type" do
      raw = %{
        "properties" => %{},
        "tooltip_sections" => [
          %{
            "section_type" => "active",
            "section_attributes" => [
              %{"loc_string" => "Primeiro."},
              %{"loc_string" => "Segundo."}
            ]
          }
        ]
      }

      assert %{"sections" => [%{"kind" => "active", "text" => "Primeiro.\nSegundo."}]} =
               Tooltip.from_deadlock(raw)
    end

    test "tolerates items without tooltip data" do
      assert Tooltip.from_deadlock(%{}) == %{"cooldown" => nil, "sections" => []}
    end
  end

  describe "from_lol/1" do
    test "parses stats and passive/active sections from Data Dragon markup" do
      html =
        "<mainText><stats><attention>60</attention> de Poder de Habilidade<br><attention>300</attention> de Vida</stats>" <>
          "<br><br><passive>Tormento</passive><br>Queima inimigos em <magicDamage>2% da Vida máxima</magicDamage>." <>
          "<br><br><active>Tempo Paralisado</active><br>Entra em Estase por 2.5s.</mainText>"

      assert %{"cooldown" => nil, "sections" => [stats, passive, active]} = Tooltip.from_lol(html)

      assert stats == %{
               "kind" => "stats",
               "title" => nil,
               "text" => nil,
               "stats" => [
                 %{"label" => "Poder de Habilidade", "value" => "60"},
                 %{"label" => "Vida", "value" => "300"}
               ]
             }

      assert passive == %{
               "kind" => "passive",
               "title" => "Tormento",
               "text" => "Queima inimigos em 2% da Vida máxima.",
               "stats" => []
             }

      assert %{"kind" => "active", "title" => "Tempo Paralisado"} = active
    end

    test "parses the real Liandry fixture" do
      item =
        "test/fixtures/lol_items.json"
        |> File.read!()
        |> Jason.decode!()
        |> get_in(["data", "6653"])

      %{"sections" => [stats | passives]} = Tooltip.from_lol(item["description"])

      assert %{"label" => "Poder de Habilidade", "value" => "60"} in stats["stats"]
      assert Enum.map(passives, & &1["title"]) == ["Tormento", "Sofrimento"]
    end

    test "handles nil and plain descriptions" do
      assert Tooltip.from_lol(nil) == %{"cooldown" => nil, "sections" => []}

      assert %{"sections" => [%{"kind" => "passive", "title" => nil, "text" => "Texto simples"}]} =
               Tooltip.from_lol("Texto simples")
    end
  end
end
