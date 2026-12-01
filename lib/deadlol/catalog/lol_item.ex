defmodule Deadlol.Catalog.LolItem do
  @moduledoc """
  A League of Legends catalog entry from Data Dragon: a Summoner's Rift item (completed,
  boots, starter or basic component) or a summoner spell (`kind: "summoner_spell"`, whose
  id is the Data Dragon spell key and `gold_total` is nil).
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  @primary_key {:id, :integer, autogenerate: false}
  schema "lol_items" do
    field :name, :string
    field :kind, :string, default: "item"
    field :tags, {:array, :string}, default: []
    field :gold_total, :integer
    field :description, :string
    field :plaintext, :string
    field :image_url, :string
    field :tooltip, :map
    field :ddragon_version, :string
    field :synced_at, :utc_datetime
  end

  @fields ~w(id name kind tags gold_total description plaintext image_url tooltip ddragon_version synced_at)a

  def changeset(item, attrs) do
    item
    |> cast(attrs, @fields)
    |> validate_required([:id, :name])
    |> validate_inclusion(:kind, ~w(item summoner_spell))
  end
end
