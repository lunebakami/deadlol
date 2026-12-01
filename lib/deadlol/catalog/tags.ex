defmodule Deadlol.Catalog.Tags do
  @moduledoc """
  Closed tag vocabulary loaded at compile time from `priv/data/tags.json`.
  """

  @path Path.join([__DIR__, "..", "..", "..", "priv", "data", "tags.json"]) |> Path.expand()
  @external_resource @path

  @tags @path
        |> File.read!()
        |> Jason.decode!()
        |> Enum.map(fn %{"id" => id, "label" => label, "color" => color} ->
          %{id: id, label: label, color: color}
        end)

  @by_id Map.new(@tags, &{&1.id, &1})

  @type tag :: %{id: String.t(), label: String.t(), color: String.t()}

  @doc "All tags, in file order."
  @spec all() :: [tag()]
  def all, do: @tags

  @doc "All tag ids, in file order."
  @spec ids() :: [String.t()]
  def ids, do: Enum.map(@tags, & &1.id)

  @doc "Whether `id` (string or atom) belongs to the vocabulary."
  @spec valid?(term()) :: boolean()
  def valid?(id) when is_atom(id) and not is_nil(id), do: valid?(Atom.to_string(id))
  def valid?(id) when is_binary(id), do: Map.has_key?(@by_id, id)
  def valid?(_), do: false

  @doc "pt-BR label for a tag id, or `nil` if unknown."
  @spec label(String.t() | atom()) :: String.t() | nil
  def label(id), do: get(id, :label)

  @doc "Hex color for a tag id, or `nil` if unknown."
  @spec color(String.t() | atom()) :: String.t() | nil
  def color(id), do: get(id, :color)

  defp get(id, key) when is_atom(id) and not is_nil(id), do: get(Atom.to_string(id), key)

  defp get(id, key) when is_binary(id) do
    case Map.fetch(@by_id, id) do
      {:ok, tag} -> Map.fetch!(tag, key)
      :error -> nil
    end
  end

  defp get(_, _), do: nil
end
