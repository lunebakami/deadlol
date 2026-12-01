defmodule Deadlol.Catalog.DeadlockItem do
  @moduledoc "A Deadlock shop item (upgrade). The primary key is the in-game `ability_id`."
  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  @primary_key {:id, :integer, autogenerate: false}
  schema "deadlock_items" do
    field :name, :string
    field :slot, :string
    field :tier, :integer
    field :cost, :integer
    field :description, :string
    field :image_url, :string
    field :is_active, :boolean, default: false
    field :raw, :map
    field :tooltip, :map
    field :synced_at, :utc_datetime
  end

  @fields ~w(id name slot tier cost description image_url is_active raw tooltip synced_at)a

  def changeset(item, attrs) do
    item
    |> cast(attrs, @fields)
    |> validate_required([:id, :name])
    |> validate_inclusion(:slot, ~w(weapon vitality spirit))
  end
end
