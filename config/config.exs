# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :deadlol,
  ecto_repos: [Deadlol.Repo],
  generators: [timestamp_type: :utc_datetime]

# Minimum mapping confidence for showing a LoL equivalent in a translated build.
config :deadlol, min_confidence: 0.6

config :deadlol, Deadlol.DeadlockApi,
  base_url: "https://api.deadlock-api.com",
  cache_ttl_ms: :timer.minutes(10),
  req_options: []

config :deadlol, Deadlol.LolData,
  base_url: "https://ddragon.leagueoflegends.com",
  req_options: []

# Configure the endpoint
config :deadlol, DeadlolWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: DeadlolWeb.ErrorHTML, json: DeadlolWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Deadlol.PubSub,
  live_view: [signing_salt: "SaPGXpMR"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  deadlol: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  deadlol: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
