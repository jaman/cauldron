defmodule Cauldron.Parlor.Web do
  @moduledoc """
  Local LAN HTTP & WebSocket Plug router for a `Cauldron.Parlor.Host`.

  Serves:
    * `GET /j/:pin` — mobile-friendly landing shell that sets sticky seat cookies
      (`parlor_token`, `parlor_name`) and connects to `/parlor/ws`
    * `GET /parlor/qr.svg` — live QR code SVG for the host's LAN join URL
    * `GET /parlor/info` — JSON host/lobby metadata
    * `GET /parlor/ws` — role-aware WebSocket upgrade (`Cauldron.Parlor.WebSocket`)
  """

  use Plug.Router

  alias Cauldron.Parlor.{Host, HostAdapter, QR, Seats, WebSocket}
  alias Cauldron.Parlor.Web.{SeatPage, TablePage}

  @cookie_max_age 365 * 24 * 60 * 60
  @allowed_platforms %{
    "tvos" => :tvos,
    "android_tv" => :android_tv,
    "desktop" => :desktop,
    "browser" => :browser
  }
  @allowed_roles %{
    "table" => :table,
    "seat" => :seat,
    "gm" => :gm,
    "spectator" => :spectator
  }

  plug(:match)
  plug(:fetch_cookies)
  plug(:fetch_query_params)
  plug(:dispatch)

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    conn
    |> Plug.Conn.put_private(:parlor_host, Keyword.fetch!(opts, :host))
    |> Plug.Conn.put_private(:parlor_assets_dir, Keyword.get(opts, :assets_dir))
    |> super(opts)
  end

  get "/" do
    conn
    |> put_resp_header("location", "/table")
    |> send_resp(302, "")
  end

  get "/table" do
    host = conn.private.parlor_host
    info = conn |> resolve_table_info(Host.info(host))

    conn
    |> put_resp_content_type("text/html")
    |> send_resp(200, TablePage.render(info))
  end

  get "/parlor/info" do
    host = conn.private.parlor_host
    info = conn |> resolve_table_info(Host.info(host))

    payload = %{
      host_name: info.host_name,
      platform: info.platform,
      capabilities: info.capabilities,
      port: info.port,
      pin: info.pin,
      join_url: info.join_url,
      screen: info.lobby.screen,
      game: info.lobby.selected_game.name,
      roster: info.lobby.roster
    }

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, Jason.encode!(payload))
  end

  get "/parlor/assets/*parts" do
    serve_asset(conn, conn.private.parlor_assets_dir, parts)
  end

  get "/parlor/qr.svg" do
    host = conn.private.parlor_host
    svg = host |> Host.qr() |> QR.to_svg()

    conn
    |> put_resp_content_type("image/svg+xml")
    |> send_resp(200, svg)
  end

  get "/join" do
    host = conn.private.parlor_host

    if Host.require_pin?(host) do
      send_resp(conn, 403, "Room PIN required — scan the QR code on the Table screen")
    else
      render_seat_page(conn, host, "")
    end
  end

  get "/j/:pin" do
    host = conn.private.parlor_host

    if Host.valid_pin?(host, pin) do
      render_seat_page(conn, host, pin)
    else
      send_resp(conn, 403, "Invalid room PIN")
    end
  end

  get "/parlor/ws" do
    host = conn.private.parlor_host
    role = Map.get(@allowed_roles, conn.query_params["role"] || "seat", :seat)
    pin = conn.query_params["pin"] || ""

    if role == :table or Host.valid_pin?(host, pin) do
      token = conn.query_params["token"] || conn.cookies["parlor_token"] || Seats.generate_token()
      name = player_name(conn)

      WebSockAdapter.upgrade(
        conn,
        WebSocket,
        [host: host, role: role, token: token, name: name],
        timeout: 60_000
      )
    else
      send_resp(conn, 403, "Invalid room PIN")
    end
  end

  match _ do
    send_resp(conn, 404, "Not found")
  end

  defp render_seat_page(conn, host, pin) do
    token = conn.cookies["parlor_token"] || Seats.generate_token()
    name = player_name(conn)
    info = Host.info(host)

    conn
    |> put_resp_cookie("parlor_token", token, max_age: @cookie_max_age, same_site: "Lax")
    |> put_resp_cookie("parlor_name", name, max_age: @cookie_max_age, same_site: "Lax")
    |> put_resp_content_type("text/html")
    |> send_resp(200, SeatPage.render(info, pin, token, name))
  end

  defp serve_asset(conn, nil, _parts), do: send_resp(conn, 404, "No assets configured")

  defp serve_asset(conn, root, parts) when is_binary(root) do
    if Enum.any?(parts, &(&1 in [".", ".."] or String.contains?(&1, ["/", "\\", "\0"]))) do
      send_resp(conn, 403, "Forbidden")
    else
      path = Path.join([root | parts])

      if File.regular?(path) do
        conn
        |> put_resp_content_type(asset_content_type(Path.extname(path)))
        |> put_resp_header("cache-control", "public, max-age=86400")
        |> send_file(200, path)
      else
        send_resp(conn, 404, "Asset not found")
      end
    end
  end

  defp asset_content_type(".png"), do: "image/png"
  defp asset_content_type(".jpg"), do: "image/jpeg"
  defp asset_content_type(".webp"), do: "image/webp"
  defp asset_content_type(".svg"), do: "image/svg+xml"
  defp asset_content_type(".glb"), do: "model/gltf-binary"
  defp asset_content_type(_other), do: "application/octet-stream"

  defp resolve_table_info(conn, info) do
    caps = detect_client_capabilities(conn, info)
    %{info | platform: caps.platform, capabilities: caps}
  end

  defp detect_client_capabilities(conn, info) do
    case Map.fetch(@allowed_platforms, conn.query_params["platform"]) do
      {:ok, platform} -> HostAdapter.default_capabilities(platform)
      :error -> resolve_host_or_ua_capabilities(conn, info)
    end
  end

  defp resolve_host_or_ua_capabilities(_conn, %{capabilities: %{platform: platform} = caps})
       when platform in [:tvos, :android_tv] do
    caps
  end

  defp resolve_host_or_ua_capabilities(conn, info) do
    ua = conn |> Plug.Conn.get_req_header("user-agent") |> List.first("")
    detected = detect_ua_platform(ua)

    if detected do
      HostAdapter.default_capabilities(detected)
    else
      Map.get(info, :capabilities, HostAdapter.default_capabilities(:browser))
    end
  end

  defp detect_ua_platform(ua) when is_binary(ua) do
    lower = String.downcase(ua)
    match_ua_platform(String.contains?(lower, ["appletv", "tvos"]), lower)
  end

  defp detect_ua_platform(_ua), do: nil

  defp match_ua_platform(true, _lower), do: :tvos

  defp match_ua_platform(false, lower) do
    if String.contains?(lower, [
         "android tv",
         "googletv",
         "aft",
         "smarttv",
         "tizen",
         "web0s",
         "crkey"
       ]),
       do: :android_tv,
       else: nil
  end

  defp player_name(conn) do
    raw = conn.query_params["name"] || conn.cookies["parlor_name"]

    if is_binary(raw) and String.trim(raw) != "" do
      raw |> String.trim() |> String.slice(0, 24)
    else
      "Player-" <> Base.encode16(:crypto.strong_rand_bytes(2), case: :upper)
    end
  end
end
