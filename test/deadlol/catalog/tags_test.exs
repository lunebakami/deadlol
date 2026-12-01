defmodule Deadlol.Catalog.TagsTest do
  use ExUnit.Case, async: true

  alias Deadlol.Catalog.Tags

  @expected ~w(antitank antiheal lifesteal spellvamp ap ad attack_speed crit armor magic_resist
               hp mobility cc shield cdr burn execute anti_cc stealth utility)

  test "all/0 returns the closed vocabulary in order" do
    assert Enum.map(Tags.all(), & &1.id) == @expected
    assert Tags.ids() == @expected

    for tag <- Tags.all() do
      assert is_binary(tag.label) and tag.label != ""
      assert tag.color =~ ~r/^#[0-9a-f]{6}$/
    end
  end

  test "valid?/1 accepts known ids as strings or atoms" do
    assert Tags.valid?("antitank")
    assert Tags.valid?(:burn)
    refute Tags.valid?("tank")
    refute Tags.valid?(nil)
    refute Tags.valid?(42)
  end

  test "label/1 and color/1" do
    assert Tags.label("antiheal") == "Anti-cura"
    assert Tags.label(:ap) == "Poder de habilidade"
    assert Tags.color("antitank") == "#dc2626"
    assert Tags.label("nope") == nil
    assert Tags.color("nope") == nil
  end
end
