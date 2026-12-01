defmodule DeadlolWeb.Router do
  use DeadlolWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {DeadlolWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", DeadlolWeb do
    pipe_through :browser

    live "/", HomeLive
    live "/builds/:build_id", BuildLive
  end

  # Other scopes may use custom stacks.
  # scope "/api", DeadlolWeb do
  #   pipe_through :api
  # end
end
