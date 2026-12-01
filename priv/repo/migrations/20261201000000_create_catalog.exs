defmodule Deadlol.Repo.Migrations.CreateCatalog do
  use Ecto.Migration

  def change do
    create table(:deadlock_items, primary_key: false) do
      add :id, :integer, primary_key: true
      add :name, :string, null: false
      add :slot, :string
      add :tier, :integer
      add :cost, :integer
      add :description, :text
      add :image_url, :string
      add :is_active, :boolean, null: false, default: false
      add :raw, :map
      add :synced_at, :utc_datetime
    end

    create index(:deadlock_items, [:slot, :tier])

    create table(:deadlock_heroes, primary_key: false) do
      add :id, :integer, primary_key: true
      add :name, :string, null: false
      add :image_url, :string
      add :synced_at, :utc_datetime
    end

    create table(:lol_items, primary_key: false) do
      add :id, :integer, primary_key: true
      add :name, :string, null: false
      add :tags, :map
      add :gold_total, :integer
      add :description, :text
      add :plaintext, :text
      add :image_url, :string
      add :ddragon_version, :string
      add :synced_at, :utc_datetime
    end

    create table(:mappings) do
      add :deadlock_item_id, references(:deadlock_items, type: :integer, on_delete: :restrict),
        null: false

      add :lol_item_id, references(:lol_items, type: :integer, on_delete: :nilify_all)
      add :tags, :map
      add :confidence, :float, null: false, default: 0.0
      add :reason, :string
      add :deadlock_patch, :string
      add :lol_version, :string
      add :reviewed, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:mappings, [:deadlock_item_id])
    create index(:mappings, [:lol_item_id])
  end
end
