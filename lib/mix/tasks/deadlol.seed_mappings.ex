defmodule Mix.Tasks.Deadlol.SeedMappings do
  @shortdoc "Validates priv/data/mappings.json and upserts the mappings"
  @moduledoc """
  Validates the mappings file against the catalogs and upserts every entry in a
  single transaction. Nothing is written if any entry is invalid.
  Mappings marked `reviewed: true` are kept unless `--force` is given.

      mix deadlol.seed_mappings
      mix deadlol.seed_mappings --file path/to/mappings.json
      mix deadlol.seed_mappings --force
  """
  use Mix.Task

  @requirements ["app.start"]

  @impl true
  def run(args) do
    Logger.configure(level: :info)
    {opts, _, _} = OptionParser.parse(args, strict: [file: :string, force: :boolean])
    path = opts[:file] || Deadlol.Catalog.Seed.default_path()

    case Deadlol.Catalog.Seed.run(path, force: opts[:force] || false) do
      {:ok, c} ->
        Mix.shell().info(
          "mappings: created=#{c.created} updated=#{c.updated} unchanged=#{c.unchanged} skipped_reviewed=#{c.skipped_reviewed}"
        )

      {:error, errors} ->
        Enum.each(errors, fn e -> Mix.shell().error(e) end)
        Mix.raise("Seed aborted: #{length(errors)} error(s); nothing was written.")
    end
  end
end
