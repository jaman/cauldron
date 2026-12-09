defmodule Cauldron.Parlor.HostIntegrationTest do
  use ExUnit.Case, async: false

  alias Cauldron.{Decisions, Turns, World}
  alias Cauldron.Parlor.Adapters.TvOS
  alias Cauldron.Parlor.{Host, Lobby}
  alias Cauldron.Parlor.Tabletop.Zones

  defmodule MockDiscovery do
    @behaviour Cauldron.Parlor.Discovery

    @impl true
    def advertise(opts) do
      if pid = Process.whereis(:parlor_discovery_spy), do: send(pid, {:advertised, opts})
      {:ok, :mock_handle}
    end

    @impl true
    def stop(:mock_handle) do
      if pid = Process.whereis(:parlor_discovery_spy), do: send(pid, :stopped)
      :ok
    end
  end

  defmodule TwoSeatCardWorld do
    @behaviour Cauldron.Game

    @impl true
    def init(_opts) do
      zones =
        Zones.new()
        |> Zones.put(:table, :public, [])
        |> Zones.put({:hand, 1}, {:owner, {:seat, 1}}, ["AS", "KH"])
        |> Zones.put({:hand, 2}, {:owner, {:seat, 2}}, ["QD", "JC"])

      decisions =
        Decisions.new()
        |> Decisions.ask({:seat, 1}, :play_card, options: ["AS", "KH"], since: 1)

      %{
        zones: zones,
        decisions: decisions,
        turns: Turns.new([{:seat, 1}, {:seat, 2}]),
        seq: 1
      }
    end

    @impl true
    def join(state, _id, _props), do: {:ok, state}

    @impl true
    def leave(state, _id), do: state

    @impl true
    def handle_event(state, {:decide, {:seat, n} = id, answer}) do
      case Decisions.answer(state.decisions, id, answer) do
        {:ok, card, decisions} ->
          {:ok, zones} = Zones.move(state.zones, {:hand, n}, :table, card)
          turns = Turns.advance(state.turns)
          {:seat, next_n} = next_id = Turns.current(turns)
          seq = state.seq + 1

          decisions =
            Decisions.ask(decisions, next_id, :play_card,
              options: Zones.items(zones, {:hand, next_n}),
              since: seq
            )

          {%{state | zones: zones, decisions: decisions, turns: turns, seq: seq},
           [{:public, {:played, n, card}}, {:private, id, {:secret_ack, card}}]}

        {:error, reason} ->
          {state, [{:private, id, {:error, reason}}]}
      end
    end

    def handle_event(state, _event), do: state

    @impl true
    def view(state, {:table, _token}), do: view(state, :table)

    def view(state, :table) do
      %{
        role: :table,
        zones: Zones.project(state.zones, :table, :table),
        turn: Turns.current(state.turns)
      }
    end

    def view(state, {:seat, _n} = id) do
      %{
        role: :seat,
        zones: Zones.project(state.zones, :seat, id),
        decision: Decisions.for_player(state.decisions, id)
      }
    end
  end

  defmodule TwoSeatCardGame do
    @behaviour Cauldron.Parlor.Game

    @impl true
    def meta, do: %{id: :two_seat, name: "Two Seat Cards", seats: 2..2}

    @impl true
    def world_spec(_opts), do: {TwoSeatCardWorld, sources: [:input, :decisions]}

    @impl true
    def drawer_for(_role, _opts), do: :json
  end

  defmodule OptionedTestGame do
    @behaviour Cauldron.Parlor.Game

    @impl true
    def meta do
      %{
        id: :optioned,
        name: "Optioned Test",
        seats: 2..2,
        options: [
          %{
            key: :stakes,
            label: "Stakes",
            choices: [
              %{value: 25, label: "$25"},
              %{value: 50, label: "$50"},
              %{value: 100, label: "$100"}
            ],
            default: 25
          }
        ]
      }
    end

    @impl true
    def world_spec(_opts), do: {TwoSeatCardWorld, sources: [:input, :decisions]}

    @impl true
    def drawer_for(_role, _opts), do: :json
  end

  test "serves HTTP/QR/PIN, isolates private hands over WebSockets, and resumes seats" do
    Process.register(self(), :parlor_discovery_spy)

    {:ok, host} =
      Host.start_link(
        games: [TwoSeatCardGame],
        discovery: MockDiscovery,
        port: 0,
        pin: "GAME"
      )

    assert_receive {:advertised, %{service: "_parlor._tcp", txt: %{"pin" => "GAME"}}}

    info = Host.info(host)
    assert info.pin == "GAME"
    assert info.port > 0

    {302, redir_headers, _body} = http_get(info.port, "/")
    assert Enum.any?(redir_headers, fn {k, v} -> k == "location" and v == "/table" end)

    {200, _headers, table_html} = http_get(info.port, "/table")
    assert String.contains?(table_html, "Parlor Table")
    assert String.contains?(table_html, "/parlor/ws?role=table")

    {200, _headers, qr_body} = http_get(info.port, "/parlor/qr.svg")
    assert String.starts_with?(qr_body, "<svg ")

    {403, _headers, _body} = http_get(info.port, "/j/NOPE")

    {200, headers, html} = http_get(info.port, "/j/GAME?name=Alice")
    assert String.contains?(html, "Two Seat Cards")

    assert Enum.any?(headers, fn {k, v} ->
             k == "set-cookie" and String.contains?(v, "parlor_token=")
           end)

    table_ws = ws_start(info.port, "/parlor/ws?role=table&name=TV")
    assert %{"type" => "welcome", "role" => "table"} = ws_recv(table_ws)

    alice_ws = ws_start(info.port, "/parlor/ws?role=seat&pin=GAME&token=tok-a&name=Alice")
    assert %{"type" => "welcome", "player_id" => ["seat", 1]} = ws_recv(alice_ws)

    bob_ws = ws_start(info.port, "/parlor/ws?role=seat&pin=GAME&token=tok-b&name=Bob")
    assert %{"type" => "welcome", "player_id" => ["seat", 2]} = ws_recv(bob_ws)

    assert {:ok, {:seat, 2}, lobby_contested} = Host.move_seat(host, "tok-b", 1)
    assert Enum.at(lobby_contested.roster, 0).challengers == ["Bob"]
    assert {:ok, {:seat, 2}, lobby_cleared} = Host.move_seat(host, "tok-b", 2)
    assert Enum.at(lobby_cleared.roster, 0).challengers == []

    members = Host.subscribers(host)
    assert length(members) == 3
    assert Enum.any?(members, fn {_pid, meta} -> meta.role == :table end)
    assert Enum.any?(members, fn {_pid, meta} -> meta.role == :seat and meta.name == "Alice" end)
    assert Enum.any?(members, fn {_pid, meta} -> meta.role == :seat and meta.name == "Bob" end)

    {:ok, lobby_view} = Host.lobby_action(host, :confirm)
    assert lobby_view.screen == :playing

    world = Host.world(host)

    _initial_table = ws_recv_until(table_ws, &(&1["type"] == "frame"))
    _initial_alice = ws_recv_until(alice_ws, &(&1["type"] == "frame"))
    _initial_bob = ws_recv_until(bob_ws, &(&1["type"] == "frame"))
    assert length(World.players(world)) == 3

    :ok = ws_send(alice_ws, %{type: "decide_option", index: 0, since: 1, flair: "slam"})

    %{"flair" => flair_msg, "frame" => table_frame} = ws_recv_each(table_ws, ["flair", "frame"])
    assert flair_msg["flair"]["kind"] == "slam"
    assert flair_msg["flair"]["seat"] == ["seat", 1]

    alice_frame = ws_recv_until(alice_ws, &(&1["type"] == "frame"))
    bob_frame = ws_recv_until(bob_ws, &(&1["type"] == "frame"))

    assert table_frame["view"]["zones"]["{:hand, 1}"]["visible"] == false
    assert table_frame["view"]["zones"]["{:hand, 2}"]["visible"] == false
    assert table_frame["view"]["zones"]["table"]["items"] == ["AS"]

    assert alice_frame["view"]["zones"]["{:hand, 1}"]["items"] == ["KH"]
    assert alice_frame["view"]["zones"]["{:hand, 2}"]["visible"] == false
    assert ["secret_ack", "AS"] in alice_frame["events"]

    assert bob_frame["view"]["zones"]["{:hand, 2}"]["items"] == ["QD", "JC"]
    assert bob_frame["view"]["zones"]["{:hand, 1}"]["visible"] == false
    refute ["secret_ack", "AS"] in bob_frame["events"]

    ws_close(alice_ws)
    alice_resumed = ws_start(info.port, "/parlor/ws?role=seat&pin=GAME&token=tok-a&name=Alice")
    assert %{"type" => "welcome", "player_id" => ["seat", 1]} = ws_recv(alice_resumed)

    ws_close(table_ws)
    ws_close(bob_ws)
    ws_close(alice_resumed)

    :ok = Host.stop(host)
    assert_receive :stopped
  end

  test "defaults to PIN-free local LAN /join when no explicit :pin is passed" do
    {:ok, host} =
      Host.start_link(
        games: [TwoSeatCardGame],
        discovery: MockDiscovery,
        port: 0
      )

    info = Host.info(host)
    assert info.require_pin? == false
    assert String.ends_with?(info.join_url, "/join")
    assert Host.valid_pin?(host, "")

    {200, _headers, table_html} = http_get(info.port, "/table")
    assert String.contains?(table_html, "Local LAN")
    assert String.contains?(table_html, "const REQUIRE_PIN = false;")

    {200, _headers, seat_html} = http_get(info.port, "/join?name=Dana")
    assert String.contains?(seat_html, "Two Seat Cards")

    dana_ws = ws_start(info.port, "/parlor/ws?role=seat&token=tok-dana&name=Dana")
    assert %{"type" => "welcome", "player_id" => ["seat", 1]} = ws_recv(dana_ws)

    table_ws = ws_start(info.port, "/parlor/ws?role=table&name=TV")
    assert %{"type" => "welcome", "role" => "table"} = ws_recv(table_ws)

    :ok = ws_send(dana_ws, %{type: "table_camera", op: "update", yaw: 90, tilt: 12, zoom: 1.35})
    cam_msg = ws_recv_until(table_ws, &(&1["type"] == "camera"))
    assert cam_msg["camera"]["yaw"] == 90.0
    assert cam_msg["camera"]["tilt"] == 12.0
    assert cam_msg["camera"]["zoom"] == 1.35

    :ok = ws_send(dana_ws, %{type: "table_camera", op: "reset"})
    reset_msg = ws_recv_until(table_ws, &(&1["type"] == "camera" and &1["camera"]["yaw"] == 0.0))
    assert reset_msg["camera"]["tilt"] == 22.0
    assert reset_msg["camera"]["zoom"] == 1.0

    ws_close(table_ws)
    ws_close(dana_ws)
    :ok = Host.stop(host)
  end

  test "adapts Table UI chrome for Apple TV / TV platforms and navigates options by controller" do
    {:ok, tv_host} =
      Host.start_link(
        games: [TwoSeatCardGame],
        adapter: TvOS,
        discovery: MockDiscovery,
        port: 0
      )

    tv_info = Host.info(tv_host)
    assert tv_info.platform == :tvos
    assert tv_info.capabilities.show_lan_badge? == false
    assert tv_info.capabilities.show_keyboard_hints? == false
    assert tv_info.capabilities.show_local_test_tab? == false

    {200, _headers, tv_html} = http_get(tv_info.port, "/table")
    assert String.contains?(tv_html, ~s(data-platform="tvos"))
    assert String.contains?(tv_html, ">Menu</button>")
    refute String.contains?(tv_html, ">Menu (Esc)</button>")
    refute String.contains?(tv_html, ">Local LAN</span>")
    assert String.contains?(tv_html, ~s("show_local_test_tab?":false))

    {200, _headers, info_json} = http_get(tv_info.port, "/parlor/info")
    decoded = Jason.decode!(info_json)
    assert decoded["platform"] == "tvos"
    assert decoded["capabilities"]["show_lan_badge?"] == false
    :ok = Host.stop(tv_host)

    {:ok, browser_host} =
      Host.start_link(
        games: [TwoSeatCardGame],
        discovery: MockDiscovery,
        port: 0
      )

    b_info = Host.info(browser_host)

    {200, _headers, ua_tv_html} =
      http_get(b_info.port, "/table", [{"user-agent", "AppleTV11,1/17.4"}])

    assert String.contains?(ua_tv_html, ~s(data-platform="tvos"))
    refute String.contains?(ua_tv_html, ">Menu (Esc)</button>")
    :ok = Host.stop(browser_host)

    lobby = Lobby.new([OptionedTestGame])
    assert lobby.focus_index == 0
    {lobby, []} = Lobby.handle_action(lobby, :down)
    assert lobby.focus_index == 1
    {lobby, []} = Lobby.handle_action(lobby, :right)
    assert lobby.game_options.stakes == 50
    {lobby, []} = Lobby.handle_action(lobby, :confirm)
    assert lobby.game_options.stakes == 100
    {lobby, []} = Lobby.handle_action(lobby, :up)
    assert lobby.focus_index == 0
    {lobby, []} = Lobby.handle_action(lobby, :right)
    assert lobby.fill_bots? == true
  end

  defp ws_start(port, path) do
    owner = self()

    spawn_link(fn ->
      client = ws_connect(port, path)
      Enum.each(client.initial_msgs, &send(owner, {:ws_msg, self(), &1}))
      ws_loop(client, owner)
    end)
  end

  defp ws_send(pid, map) do
    send(pid, {:send, map})
    :ok
  end

  defp ws_recv(pid) do
    receive do
      {:ws_msg, ^pid, msg} -> msg
    after
      2_000 -> flunk("WebSocket receive timeout")
    end
  end

  defp ws_recv_until(pid, pred) do
    msg = ws_recv(pid)
    if pred.(msg), do: msg, else: ws_recv_until(pid, pred)
  end

  defp ws_recv_each(pid, types, received \\ %{}) do
    if Enum.all?(types, &Map.has_key?(received, &1)) do
      received
    else
      msg = ws_recv(pid)
      type = msg["type"]

      if type in types and not Map.has_key?(received, type),
        do: ws_recv_each(pid, types, Map.put(received, type, msg)),
        else: ws_recv_each(pid, types, received)
    end
  end

  defp ws_close(pid) do
    send(pid, :close)
    :ok
  end

  defp ws_loop(client, owner) do
    receive do
      {:send, map} ->
        ws_loop(ws_send_json(client, map), owner)

      :close ->
        {:ok, _} = Mint.HTTP.close(client.conn)
        :ok

      message ->
        case Mint.WebSocket.stream(client.conn, message) do
          {:ok, conn, responses} ->
            {ws, msgs} = decode_ws_responses(client.ws, client.ref, responses)
            Enum.each(msgs, &send(owner, {:ws_msg, self(), &1}))
            ws_loop(%{client | conn: conn, ws: ws}, owner)

          _other ->
            ws_loop(client, owner)
        end
    end
  end

  defp http_get(port, path, req_headers \\ []) do
    {:ok, conn} = Mint.HTTP.connect(:http, "127.0.0.1", port)
    {:ok, conn, ref} = Mint.HTTP.request(conn, "GET", path, req_headers, nil)
    {status, headers, body} = collect_http(conn, ref, nil, [], [])
    {:ok, _conn} = Mint.HTTP.close(conn)
    {status, headers, IO.iodata_to_binary(body)}
  end

  defp collect_http(conn, ref, status, headers, body) do
    receive do
      message ->
        {:ok, conn, responses} = Mint.HTTP.stream(conn, message)

        Enum.reduce_while(responses, {status, headers, body}, fn
          {:status, ^ref, s}, {_, h, b} -> {:cont, {s, h, b}}
          {:headers, ^ref, hs}, {s, h, b} -> {:cont, {s, h ++ hs, b}}
          {:data, ^ref, data}, {s, h, b} -> {:cont, {s, h, [b, data]}}
          {:done, ^ref}, acc -> {:halt, {:done, acc}}
          _other, acc -> {:cont, acc}
        end)
        |> case do
          {:done, acc} -> acc
          {s, h, b} -> collect_http(conn, ref, s, h, b)
        end
    after
      2_000 -> flunk("HTTP response timeout")
    end
  end

  defp ws_connect(port, path) do
    {:ok, conn} = Mint.HTTP.connect(:http, "127.0.0.1", port)
    {:ok, conn, ref} = Mint.WebSocket.upgrade(:ws, conn, path, [])
    {conn, status, headers, trailing} = collect_ws_upgrade(conn, ref, nil, [], [])
    {:ok, conn, websocket} = Mint.WebSocket.new(conn, ref, status, headers)
    {websocket, initial_msgs} = decode_ws_responses(websocket, ref, trailing)
    %{conn: conn, ref: ref, ws: websocket, initial_msgs: initial_msgs}
  end

  defp collect_ws_upgrade(conn, ref, status, headers, trailing) do
    receive do
      message ->
        {:ok, conn, responses} = Mint.HTTP.stream(conn, message)

        {done?, s, h, extra} =
          Enum.reduce(responses, {false, status, headers, trailing}, fn
            {:status, ^ref, st}, {d, _, hs, ex} -> {d, st, hs, ex}
            {:headers, ^ref, hs}, {d, st, old, ex} -> {d, st, old ++ hs, ex}
            {:done, ^ref}, {_, st, hs, ex} -> {true, st, hs, ex}
            {:data, ^ref, data}, {d, st, hs, ex} -> {d, st, hs, ex ++ [{:data, ref, data}]}
            _other, acc -> acc
          end)

        if done?, do: {conn, s, h, extra}, else: collect_ws_upgrade(conn, ref, s, h, extra)
    after
      2_000 -> flunk("WebSocket upgrade timeout")
    end
  end

  defp ws_send_json(client, map) do
    {:ok, ws, data} = Mint.WebSocket.encode(client.ws, {:text, Jason.encode!(map)})
    {:ok, conn} = Mint.WebSocket.stream_request_body(client.conn, client.ref, data)
    %{client | conn: conn, ws: ws}
  end

  defp decode_ws_responses(ws, ref, responses) do
    Enum.reduce(responses, {ws, []}, fn
      {:data, ^ref, data}, {w, acc} ->
        {:ok, w, frames} = Mint.WebSocket.decode(w, data)

        decoded =
          for {:text, text} <- frames, do: Jason.decode!(text)

        {w, acc ++ decoded}

      _other, acc ->
        acc
    end)
  end
end
