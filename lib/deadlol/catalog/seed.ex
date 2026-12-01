defmodule Deadlol.Catalog.Seed do
  @moduledoc """
  Loads `priv/data/mappings.json`, validates every entry against the catalogs and
  upserts the mappings in a single transaction.

  Validation happens before anything is written: if any entry is invalid,
  `run/2` returns `{:error, errors}` with every problem found and the database
  is left untouched. Extra keys (`deadlock_name`, `lol_name`, `slot`, `tier`, ...)
  are ignored; names are never stored in mappings.

  Existing mappings with `reviewed: true` are skipped unless `force: true`.
  """
  alias Deadlol.Catalog
  alias Deadlol.Catalog.{Mapping, Tags}
  alias Deadlol.Repo

  @compared ~w(lol_item_id tags confidence reason deadlock_patch lol_version)a

  @type counts :: %{
          created: non_neg_integer(),
          updated: non_neg_integer(),
          unchanged: non_neg_integer(),
          skipped_reviewed: non_neg_integer()
        }

  @doc "Default mappings file (`priv/data/mappings.json`)."
  @spec default_path() :: Path.t()
  def default_path, do: Application.app_dir(:deadlol, "priv/data/mappings.json")

  @doc """
  Reads, validates and seeds the file at `path`.
  Options: `force: true` overwrites reviewed mappings.
  """
  @spec run(Path.t(), keyword()) :: {:ok, counts()} | {:error, [String.t()]}
  def run(path \\ default_path(), opts \\ []) do
    with {:ok, data} <- load(path),
         {:ok, entries} <- validate(data) do
      seed(entries, opts)
    end
  end

  @doc "Reads and decodes the JSON file."
  @spec load(Path.t()) :: {:ok, term()} | {:error, [String.t()]}
  def load(path) do
    with {:ok, body} <- File.read(path),
         {:ok, data} <- Jason.decode(body) do
      {:ok, data}
    else
      {:error, %Jason.DecodeError{} = e} ->
        {:error, ["#{path}: invalid JSON: #{Exception.message(e)}"]}

      {:error, reason} ->
        {:error, ["#{path}: cannot read file: #{:file.format_error(reason)}"]}
    end
  end

  @doc """
  Validates decoded JSON. Returns `{:ok, attrs}` (one normalized attrs map per
  entry, keeping only mapping fields) or `{:error, errors}` listing every problem.
  """
  @spec validate(term()) :: {:ok, [map()]} | {:error, [String.t()]}
  def validate(data) when is_list(data) do
    deadlock_ids = for %{"deadlock_item_id" => id} <- data, is_integer(id), do: id
    lol_ids = for %{"lol_item_id" => id} <- data, is_integer(id), do: id

    known_deadlock = Catalog.deadlock_items_by_ids(deadlock_ids)
    known_lol = Catalog.lol_items_by_ids(lol_ids)

    duplicates =
      deadlock_ids
      |> Enum.frequencies()
      |> Enum.filter(fn {_id, n} -> n > 1 end)
      |> Enum.map(&elem(&1, 0))
      |> MapSet.new()

    entry_errors =
      data
      |> Enum.with_index(1)
      |> Enum.flat_map(fn {entry, idx} ->
        entry
        |> entry_errors(known_deadlock, known_lol)
        |> Enum.map(&"entry ##{idx} (deadlock_item_id #{inspect(id_of(entry))}): #{&1}")
      end)

    dup_errors =
      duplicates
      |> Enum.sort()
      |> Enum.map(&"duplicate deadlock_item_id #{&1}")

    case entry_errors ++ dup_errors do
      [] -> {:ok, Enum.map(data, &to_attrs/1)}
      errors -> {:error, errors}
    end
  end

  def validate(_), do: {:error, ["mappings JSON must be a list of objects"]}

  defp id_of(%{"deadlock_item_id" => id}), do: id
  defp id_of(_), do: nil

  defp entry_errors(entry, known_deadlock, known_lol) when is_map(entry) do
    [
      deadlock_id_error(entry["deadlock_item_id"], known_deadlock),
      lol_id_error(entry["lol_item_id"], known_lol),
      tags_error(entry["tags"]),
      confidence_error(entry["confidence"]),
      reason_error(entry["reason"])
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp entry_errors(_entry, _, _), do: ["entry must be a JSON object"]

  defp deadlock_id_error(id, known) when is_integer(id) do
    if Map.has_key?(known, id), do: nil, else: "unknown deadlock_item_id #{id}"
  end

  defp deadlock_id_error(nil, _), do: "missing deadlock_item_id"
  defp deadlock_id_error(id, _), do: "deadlock_item_id must be an integer, got #{inspect(id)}"

  defp lol_id_error(nil, _), do: nil

  defp lol_id_error(id, known) when is_integer(id) do
    if Map.has_key?(known, id), do: nil, else: "unknown lol_item_id #{id}"
  end

  defp lol_id_error(id, _), do: "lol_item_id must be an integer or null, got #{inspect(id)}"

  defp tags_error(tags) when is_list(tags) do
    case Enum.reject(tags, &(is_binary(&1) and Tags.valid?(&1))) do
      [] -> nil
      bad -> "invalid tags: #{Enum.map_join(bad, ", ", &inspect/1)}"
    end
  end

  defp tags_error(tags), do: "tags must be a list, got #{inspect(tags)}"

  defp confidence_error(c) when is_number(c) and c >= 0 and c <= 1, do: nil
  defp confidence_error(c), do: "confidence must be a number in 0..1, got #{inspect(c)}"

  defp reason_error(reason) when is_binary(reason) do
    cond do
      String.trim(reason) == "" -> "reason must not be blank"
      String.length(reason) > 255 -> "reason is longer than 255 characters"
      true -> nil
    end
  end

  defp reason_error(_), do: "reason is required"

  defp to_attrs(entry) do
    %{
      deadlock_item_id: entry["deadlock_item_id"],
      lol_item_id: entry["lol_item_id"],
      tags: entry["tags"],
      confidence: entry["confidence"] * 1.0,
      reason: entry["reason"],
      deadlock_patch: stringify(entry["deadlock_patch"]),
      lol_version: stringify(entry["lol_version"])
    }
  end

  defp stringify(nil), do: nil
  defp stringify(v), do: to_string(v)

  @doc """
  Upserts already-validated attrs in one transaction and returns the counts.
  Unchanged mappings are not written (their timestamps stay put).
  """
  @spec seed([map()], keyword()) :: {:ok, counts()} | {:error, [String.t()]}
  def seed(entries, opts \\ []) do
    force? = Keyword.get(opts, :force, false)
    counts = %{created: 0, updated: 0, unchanged: 0, skipped_reviewed: 0}

    Repo.transaction(fn ->
      existing = Catalog.mappings_by_deadlock_ids(Enum.map(entries, & &1.deadlock_item_id))

      Enum.reduce(entries, counts, fn attrs, acc ->
        case classify(Map.get(existing, attrs.deadlock_item_id), attrs, force?) do
          :unchanged ->
            Map.update!(acc, :unchanged, &(&1 + 1))

          :skipped_reviewed ->
            Map.update!(acc, :skipped_reviewed, &(&1 + 1))

          kind ->
            case Catalog.upsert_mapping(attrs, force: force?) do
              {:ok, %Mapping{}} -> Map.update!(acc, kind, &(&1 + 1))
              {:ok, :skipped_reviewed} -> Map.update!(acc, :skipped_reviewed, &(&1 + 1))
              {:error, cs} -> Repo.rollback(["#{attrs.deadlock_item_id}: #{inspect(cs.errors)}"])
            end
        end
      end)
    end)
  end

  defp classify(nil, _attrs, _force?), do: :created
  defp classify(%Mapping{reviewed: true}, _attrs, false), do: :skipped_reviewed

  defp classify(%Mapping{} = m, attrs, _force?) do
    if Enum.all?(@compared, &(Map.get(m, &1) == Map.get(attrs, &1))),
      do: :unchanged,
      else: :updated
  end
end
