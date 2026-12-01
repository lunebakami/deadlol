defmodule Deadlol.Catalog.DeadlockHero do
  @moduledoc "A Deadlock hero (name + icon), used for the build header."
  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  @primary_key {:id, :integer, autogenerate: false}
  schema "deadlock_heroes" do
    field :name, :string
    field :image_url, :string
    field :synced_at, :utc_datetime
  end

  def changeset(hero, attrs) do
    hero
    |> cast(attrs, [:id, :name, :image_url, :synced_at])
    |> validate_required([:id, :name])
  end
end
