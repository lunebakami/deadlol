defmodule Mix.Tasks.Deadlol.SyncDeadlock do
  @shortdoc "Syncs Deadlock shop items and heroes from api.deadlock-api.com"
  @moduledoc """
  Fetches the Deadlock item and hero catalogs and upserts them (idempotent).

      mix deadlol.sync_deadlock
  """
  use Mix.Task

  @requirements ["app.start"]

  @impl true
  def run(_args) do
    Logger.configure(level: :info)

    case Deadlol.Catalog.Sync.sync_deadlock() do
      {:ok, %{items: items, heroes: heroes}} ->
        Mix.Tasks.Deadlol.Report.print("deadlock_items", items)
        Mix.Tasks.Deadlol.Report.print("deadlock_heroes", heroes)

      {:error, reason} ->
        Mix.raise("Deadlock sync failed: #{inspect(reason)}")
    end
  end
end
