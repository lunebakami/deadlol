defmodule Deadlol.Repo.Migrations.AddKindToLolItems do
  use Ecto.Migration

  # lol_items also stores Summoner's Rift summoner spells (kind "summoner_spell"), so a
  # Deadlock item can map to e.g. Barrier or Flash. Spell ids are Data Dragon spell keys
  # (1..21), which never collide with item ids (>= 1001).
  def change do
    alter table(:lol_items) do
      add :kind, :string, null: false, default: "item"
    end
  end
end
