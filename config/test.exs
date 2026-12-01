import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :deadlol, Deadlol.Repo,
  database: Path.expand("../deadlol_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :deadlol, DeadlolWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "62ILCxr3NIMxHFipCkpS9s4lj/eaXAUI/ChEqm1hlV7FIsz8If+k8bfVrohPsShN",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# HTTP clients are stubbed with Req.Test; retries happen without delay.
config :deadlol, Deadlol.DeadlockApi,
  base_url: "http://deadlock-api.test",
  req_options: [
    plug: {Req.Test, Deadlol.DeadlockApi},
    retry_delay: 0,
    retry_log_level: false
  ]

config :deadlol, Deadlol.LolData,
  base_url: "http://ddragon.test",
  req_options: [
    plug: {Req.Test, Deadlol.LolData},
    retry_delay: 0,
    retry_log_level: false
  ]
