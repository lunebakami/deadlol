defmodule Deadlol.Repo.Migrations.AddTooltips do
  use Ecto.Migration

  def change do
    alter table(:deadlock_items) do
      add :tooltip, :map
    end

    alter table(:lol_items) do
      add :tooltip, :map
    end
  end
end
