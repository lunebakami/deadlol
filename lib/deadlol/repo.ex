defmodule Deadlol.Repo do
  use Ecto.Repo,
    otp_app: :deadlol,
    adapter: Ecto.Adapters.SQLite3
end
