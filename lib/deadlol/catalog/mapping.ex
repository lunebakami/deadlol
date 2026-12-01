defmodule Deadlol.Catalog.Mapping do
  @moduledoc """
  Deadlock item → LoL item equivalence. `lol_item_id` is `nil` when there is no
  reasonable equivalent. Names and images are never stored here; join the catalogs.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}
  import Ecto.Changeset

  alias Deadlol.Catalog.{DeadlockItem, LolItem, Tags}

  schema "mappings" do
    belongs_to :deadlock_item, DeadlockItem, type: :integer
    belongs_to :lol_item, LolItem, type: :integer
    field :tags, {:array, :string}, default: []
    field :confidence, :float, default: 0.0
    field :reason, :string
    field :deadlock_patch, :string
    field :lol_version, :string
    field :reviewed, :boolean, default: false

    timestamps(type: :utc_datetime)
  end

  @fields ~w(deadlock_item_id lol_item_id tags confidence reason deadlock_patch lol_version reviewed)a

  def changeset(mapping, attrs) do
    mapping
    |> cast(attrs, @fields)
    |> validate_required([:deadlock_item_id, :confidence])
    |> validate_number(:confidence, greater_than_or_equal_to: 0.0, less_than_or_equal_to: 1.0)
    |> validate_length(:reason, max: 255)
    |> validate_tags()
    |> unique_constraint(:deadlock_item_id)
    |> foreign_key_constraint(:deadlock_item_id)
    |> foreign_key_constraint(:lol_item_id)
  end

  defp validate_tags(changeset) do
    validate_change(changeset, :tags, fn :tags, tags ->
      case Enum.reject(tags, &Tags.valid?/1) do
        [] -> []
        bad -> [tags: "contains unknown tags: #{Enum.join(bad, ", ")}"]
      end
    end)
  end
end
