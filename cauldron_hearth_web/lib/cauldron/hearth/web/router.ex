defmodule Cauldron.Hearth.Web.Router do
  @moduledoc "The editor's routes: the editor page, the game's atlas, the theme, and the MCP endpoint (`Cauldron.Hearth.Web.Mcp`)."

  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {Cauldron.Hearth.Web.Layout, :root}
    plug :protect_from_forgery
  end

  scope "/" do
    get "/atlas.png", Cauldron.Hearth.Web.Files, :atlas_png
    get "/atlas.json", Cauldron.Hearth.Web.Files, :atlas_json
    get "/theme.css", Cauldron.Hearth.Web.Files, :theme_css
    get "/favicon.ico", Cauldron.Hearth.Web.Files, :icon
    forward "/mcp", Cauldron.Hearth.Web.Mcp
  end

  scope "/" do
    pipe_through :browser
    live "/", Cauldron.Hearth.Web.EditorLive
  end
end
