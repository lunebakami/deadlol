defmodule Deadlol.DeadlockApi.Cache do
  @moduledoc """
  Tiny TTL cache backed by a named public ETS table. The GenServer only owns the
  table and periodically sweeps expired entries; reads and writes go straight to ETS.
  """
  use GenServer

  @table :deadlol_build_cache
  @sweep_interval :timer.minutes(1)

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Returns `{:ok, value}` if `key` is cached and fresh, `:miss` otherwise."
  @spec get(term()) :: {:ok, term()} | :miss
  def get(key) do
    now = now()

    case :ets.lookup(@table, key) do
      [{^key, value, expires_at}] when expires_at > now -> {:ok, value}
      _ -> :miss
    end
  rescue
    ArgumentError -> :miss
  end

  @doc "Caches `value` under `key` for `ttl_ms` (defaults to the configured TTL). A TTL <= 0 is a no-op."
  @spec put(term(), term(), integer() | nil) :: :ok
  def put(key, value, ttl_ms \\ nil) do
    ttl_ms = ttl_ms || ttl()

    if ttl_ms > 0 do
      :ets.insert(@table, {key, value, now() + ttl_ms})
    end

    :ok
  rescue
    ArgumentError -> :ok
  end

  @doc "Removes every entry."
  @spec clear() :: :ok
  def clear do
    :ets.delete_all_objects(@table)
    :ok
  rescue
    ArgumentError -> :ok
  end

  @doc "Configured TTL in milliseconds (default 10 minutes)."
  def ttl do
    :deadlol
    |> Application.get_env(Deadlol.DeadlockApi, [])
    |> Keyword.get(:cache_ttl_ms, :timer.minutes(10))
  end

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    schedule_sweep()
    {:ok, nil}
  end

  @impl true
  def handle_info(:sweep, state) do
    now = now()
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}])
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_interval)
  defp now, do: System.monotonic_time(:millisecond)
end
