defmodule Cauldron.Hearth.Web.Endpoint do
  @moduledoc "The editor's endpoint: its LiveView socket, its scripts and styles, and its router."

  use Phoenix.Endpoint, otp_app: :cauldron_hearth_web

  @session [store: :cookie, key: "_hearth", signing_salt: "hearth-session"]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]]
  socket "/terminal", Cauldron.Hearth.Web.TerminalSocket, websocket: true, longpoll: false

  plug Plug.Static,
    at: "/",
    from: {:cauldron_hearth_web, "priv/static"},
    only: ~w(hearth.js hearth.css terminal.css)

  plug Plug.Session, @session
  plug Cauldron.Hearth.Web.Router
end
