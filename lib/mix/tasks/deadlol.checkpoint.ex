defmodule Mix.Tasks.Deadlol.Checkpoint do
  @shortdoc "Moves all WAL content into the main SQLite file"

  @moduledoc """
  Runs `PRAGMA wal_checkpoint(TRUNCATE)` so the `.db` file holds every row on its own.

  SQLite (WAL mode) keeps recent writes in `<db>-wal`. The Docker build ships only the
  `.db` file, so it must be checkpointed first, or the image gets empty tables.

      mix deadlol.checkpoint
  """
  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    case Deadlol.Repo.query!("PRAGMA wal_checkpoint(TRUNCATE)") do
      # With TRUNCATE the counters describe the WAL after it was emptied, so a complete
      # checkpoint reports busy=0 and equal (usually zero) frame counts.
      %{rows: [[0, log, checkpointed]]} when log == checkpointed ->
        Mix.shell().info("checkpoint: ok, WAL merged into the database file")

      %{rows: [[busy, log, checkpointed]]} ->
        Mix.raise(
          "checkpoint incomplete: busy=#{busy} log=#{log} checkpointed=#{checkpointed}; " <>
            "the .db file alone would be missing data"
        )
    end
  end
end
