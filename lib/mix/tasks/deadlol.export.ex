defmodule Mix.Tasks.Deadlol.Export do
  @shortdoc "Exports summarized catalogs to priv/data/export/"
  @moduledoc """
  Writes `priv/data/export/deadlock_items.json` and `priv/data/export/lol_items.json`.

      mix deadlol.export
  """
  use Mix.Task

  @requirements ["app.start"]

  @impl true
  def run(_args) do
    Logger.configure(level: :info)
    dir = Deadlol.Catalog.Export.default_dir()
    {:ok, counts} = Deadlol.Catalog.Export.run(dir)

    Mix.shell().info(
      "Exported #{counts.deadlock_items} Deadlock items and #{counts.lol_items} LoL items to #{Path.relative_to_cwd(dir)}"
    )
  end
end
