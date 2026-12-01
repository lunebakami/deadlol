defmodule Mix.Tasks.Deadlol.Report do
  @moduledoc false

  def print(label, stats) do
    Mix.shell().info(
      "#{label}: created=#{stats.created} updated=#{stats.updated} unchanged=#{stats.unchanged} removed=#{stats.removed}" <>
        kept(stats.kept_referenced)
    )
  end

  defp kept([]), do: ""
  defp kept(ids), do: " kept_referenced=#{length(ids)} #{inspect(ids)}"
end
