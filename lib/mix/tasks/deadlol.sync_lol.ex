defmodule Mix.Tasks.Deadlol.SyncLol do
  @shortdoc "Syncs League of Legends items from Data Dragon (pt_BR)"
  @moduledoc """
  Fetches the latest (or given) Data Dragon item catalog and upserts it (idempotent).

      mix deadlol.sync_lol
      mix deadlol.sync_lol --version 16.23.1
  """
  use Mix.Task

  @requirements ["app.start"]

  @impl true
  def run(args) do
    Logger.configure(level: :info)
    {opts, _, _} = OptionParser.parse(args, strict: [version: :string])

    case Deadlol.Catalog.Sync.sync_lol(opts[:version]) do
      {:ok, %{version: version, items: items}} ->
        Mix.shell().info("Data Dragon version #{version}")
        Mix.Tasks.Deadlol.Report.print("lol_items", items)

      {:error, reason} ->
        Mix.raise("LoL sync failed: #{inspect(reason)}")
    end
  end
end
