defmodule Cauldron.Parlor.Host do
  @moduledoc """
  Local-first Parlor host process.

  Supervises a Bandit HTTP/WebSocket listener on the local network, manages the `Lobby` and
  `Seats` state, starts and stops the active `Cauldron.World`, broadcasts lobby updates to
  connected clients, and advertises the host through the configured `Cauldron.Parlor.Discovery`
  adapter.

  All configuration is passed at runtime via options rather than Application env, so multiple
  isolated hosts can run side by side in tests or multi-room setups.
  """

  use GenServer

  alias Cauldron.Parlor.HostAdapter
  alias Cauldron.Parlor.HostAdapter.Default, as: DefaultAdapter
  alias Cauldron.Parlor.{Lobby, QR, Seats, Web}
  alias Cauldron.{Player, World}

  @service_type "_parlor._tcp"
  @default_group Cauldron.Parlor.Group
  @default_camera %{yaw: 0.0, tilt: 22.0, zoom: 1.0, controller: nil}

  @type t :: %{
          games: [module()],
          adapter: module(),
          discovery: module(),
          discovery_handle: term(),
          lobby: Lobby.t(),
          server: pid(),
          port: :inet.port_number(),
          lan_host: String.t(),
          world: pid() | nil,
          world_monitor: reference() | nil,
          active_game: module() | nil,
          group: atom(),
          topic: String.t(),
          bots: [pid()],
          secret: binary()
        }

  @doc """
  Starts a Parlor host.

  Options:
    * `:games` — non-empty list of `Cauldron.Parlor.Game` modules (required)
    * `:adapter` — `Cauldron.Parlor.HostAdapter` module (default `Cauldron.Parlor.HostAdapter.Default`)
    * `:discovery` — `Cauldron.Parlor.Discovery` module (default `adapter.discovery()`)
    * `:port` — TCP port to listen on; `0` picks an ephemeral port (default `4320`)
    * `:ip` — bind address tuple (default `{0, 0, 0, 0}`)
    * `:pin` — explicit room PIN (default generated 4-char PIN)
    * `:name` — optional GenServer name
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name)
    gen_opts = if name, do: [name: name], else: []
    GenServer.start_link(__MODULE__, opts, gen_opts)
  end

  @doc "Stops the host, its Bandit listener, active world, and discovery advertisement."
  @spec stop(GenServer.server()) :: :ok
  def stop(host), do: GenServer.stop(host, :normal)

  @doc "Public host info: `port`, `pin`, `join_url`, `host_name`, `lobby` view, and `world` pid."
  @spec info(GenServer.server()) :: map()
  def info(host), do: GenServer.call(host, :info)

  @doc "Encoded `Cauldron.Parlor.QR` matrix for the host's LAN join URL."
  @spec qr(GenServer.server()) :: QR.matrix()
  def qr(host), do: GenServer.call(host, :qr)

  @doc "Applies an abstract navigation action to the host lobby."
  @spec lobby_action(GenServer.server(), Lobby.action()) :: {:ok, map()}
  def lobby_action(host, action), do: GenServer.call(host, {:lobby_action, action})

  @doc "Selects game at `index` directly in the lobby."
  @spec select_game(GenServer.server(), non_neg_integer()) :: {:ok, map()}
  def select_game(host, index), do: GenServer.call(host, {:select_game, index})

  @doc "Updates a declared table option for the currently selected game."
  @spec set_option(GenServer.server(), atom() | String.t(), term()) :: {:ok, map()}
  def set_option(host, key, value), do: GenServer.call(host, {:set_option, key, value})

  @doc "Claims or resumes a seat or spectator role for a connecting client."
  @spec claim(GenServer.server(), atom(), String.t(), String.t(), keyword()) ::
          {:ok, term(), map()} | {:error, term()}
  def claim(host, role, token, name, opts \\ []),
    do: GenServer.call(host, {:claim, role, token, name, opts})

  @doc "Moves a seated or spectating human player to `target_seat` before a match starts."
  @spec move_seat(GenServer.server(), String.t(), pos_integer()) ::
          {:ok, {:seat, pos_integer()}, map()} | {:error, term()}
  def move_seat(host, token, target_seat),
    do: GenServer.call(host, {:move_seat, token, target_seat})

  @doc "Marks `token` as disconnected while keeping its seat reserved."
  @spec disconnect(GenServer.server(), String.t()) :: :ok
  def disconnect(host, token), do: GenServer.cast(host, {:disconnect, token})

  @doc "Updates the shared 3D TV table camera (`yaw`, `tilt`, `zoom`) from a controlling client."
  @spec update_camera(GenServer.server(), term(), map()) :: :ok
  def update_camera(host, controller, params) when is_map(params),
    do: GenServer.cast(host, {:update_camera, controller, params})

  @doc "Resets the shared 3D TV table camera back to its default living-room angle."
  @spec reset_camera(GenServer.server(), term()) :: :ok
  def reset_camera(host, controller \\ nil),
    do: GenServer.cast(host, {:reset_camera, controller})

  @doc "Broadcasts a purely expressive table flair (`:slam`, `:flourish`, `:thunder`, `:knock`) to the TV."
  @spec broadcast_flair(GenServer.server(), term(), atom(), String.t() | nil) :: :ok
  def broadcast_flair(host, player_id, kind, label \\ nil) when is_atom(kind),
    do: GenServer.cast(host, {:broadcast_flair, player_id, kind, label})

  @doc """
  Subscribes the calling process to lobby and world-lifecycle notifications via `Group`.

  Joins the host's process group before reading the current lobby/world snapshot so no
  transition can be missed between subscription and initial sync.
  """
  @spec subscribe(GenServer.server(), map()) :: {:ok, map(), pid() | nil}
  def subscribe(host, meta \\ %{}) when is_map(meta) do
    {group, topic} = GenServer.call(host, :group_info)
    :ok = Group.join(group, topic, meta)
    {lobby_view, world} = GenServer.call(host, :snapshot)
    {:ok, lobby_view, world}
  end

  @doc "Removes the calling process from the host's `Group` topic."
  @spec unsubscribe(GenServer.server()) :: :ok
  def unsubscribe(host) do
    {group, topic} = GenServer.call(host, :group_info)
    Group.leave(group, topic)
  end

  @doc "Lists live subscribed processes and their presence metadata from `Group`."
  @spec subscribers(GenServer.server()) :: [{pid(), map()}]
  def subscribers(host) do
    {group, topic} = GenServer.call(host, :group_info)
    Group.members(group, topic)
  end

  @doc "Returns the active `Cauldron.World` pid, or `nil` when in the lobby."
  @spec world(GenServer.server()) :: pid() | nil
  def world(host), do: GenServer.call(host, :world)

  @doc "Verifies `pin` against the room's PIN (always true when `require_pin?` is false)."
  @spec valid_pin?(GenServer.server(), String.t()) :: boolean()
  def valid_pin?(host, pin), do: GenServer.call(host, {:valid_pin?, pin})

  @doc "Whether this host requires a room PIN to join."
  @spec require_pin?(GenServer.server()) :: boolean()
  def require_pin?(host), do: GenServer.call(host, :require_pin?)

  @doc "Returns the current seat or spectator role assigned to `token`, or `nil`."
  @spec role_for_token(GenServer.server(), String.t()) ::
          {:seat, pos_integer()} | :spectator | nil
  def role_for_token(host, token), do: GenServer.call(host, {:role_for_token, token})

  @impl GenServer
  def init(opts) do
    games = Keyword.fetch!(opts, :games)
    adapter = Keyword.get(opts, :adapter, DefaultAdapter)
    capabilities = resolve_capabilities(adapter, Keyword.get(opts, :platform))
    discovery = Keyword.get(opts, :discovery, adapter.discovery())
    port = Keyword.get(opts, :port, 4320)
    ip = Keyword.get(opts, :ip, {0, 0, 0, 0})
    assets_dir = Keyword.get(opts, :assets_dir)
    explicit_pin = Keyword.get(opts, :pin)
    require_pin? = Keyword.get(opts, :require_pin?, explicit_pin != nil)
    group = Keyword.get(opts, :group, @default_group)
    host_id = :crypto.strong_rand_bytes(8) |> Base.url_encode64(padding: false)
    topic = "parlor/host/#{host_id}"

    lobby =
      Lobby.new(games,
        pin: explicit_pin,
        fill_bots?: Keyword.get(opts, :fill_bots?, adapter.default_standalone?())
      )

    {:ok, server} =
      Bandit.start_link(
        plug: {Web, host: self(), assets_dir: assets_dir},
        ip: ip,
        port: port,
        startup_log: false
      )

    {:ok, {_addr, actual_port}} = ThousandIsland.listener_info(server)
    lan_host = List.first(adapter.lan_addresses()) || "127.0.0.1"

    join_url =
      if require_pin?,
        do: "http://#{lan_host}:#{actual_port}/j/#{lobby.seats.pin}",
        else: "http://#{lan_host}:#{actual_port}/join"

    lobby = Lobby.put_join_url(lobby, join_url)

    discovery_handle =
      start_discovery(discovery, %{
        service: @service_type,
        name: adapter.host_name(),
        port: actual_port,
        txt: %{"pin" => lobby.seats.pin, "v" => "1"}
      })

    {:ok,
     %{
       games: games,
       adapter: adapter,
       capabilities: capabilities,
       discovery: discovery,
       discovery_handle: discovery_handle,
       lobby: lobby,
       server: server,
       port: actual_port,
       lan_host: lan_host,
       require_pin?: require_pin?,
       world: nil,
       world_monitor: nil,
       active_game: nil,
       group: group,
       topic: topic,
       bots: [],
       bot_delay_ms: Keyword.get(opts, :bot_delay_ms, 250),
       camera: @default_camera,
       secret: :crypto.strong_rand_bytes(32)
     }}
  end

  @impl GenServer
  def terminate(_reason, state) do
    if state.discovery_handle != nil, do: state.discovery.stop(state.discovery_handle)
    stop_bots(state.bots)
    if state.world && Process.alive?(state.world), do: GenServer.stop(state.world, :normal)
    if Process.alive?(state.server), do: Supervisor.stop(state.server, :normal)
    :ok
  end

  @impl GenServer
  def handle_call(:info, _from, state) do
    {:reply,
     %{
       host_name: state.adapter.host_name(),
       platform: state.capabilities.platform,
       capabilities: state.capabilities,
       port: state.port,
       pin: state.lobby.seats.pin,
       require_pin?: state.require_pin?,
       join_url: state.lobby.join_url,
       lobby: Lobby.view(state.lobby),
       world: state.world,
       active_game: state.active_game
     }, state}
  end

  def handle_call(:qr, _from, state) do
    {:reply, QR.encode!(state.lobby.join_url), state}
  end

  def handle_call(:world, _from, state), do: {:reply, state.world, state}

  def handle_call(:require_pin?, _from, state), do: {:reply, state.require_pin?, state}

  def handle_call({:valid_pin?, _pin}, _from, %{require_pin?: false} = state),
    do: {:reply, true, state}

  def handle_call({:valid_pin?, pin}, _from, state),
    do: {:reply, Seats.valid_pin?(state.lobby.seats, pin), state}

  def handle_call({:role_for_token, token}, _from, state),
    do: {:reply, Seats.role_for_token(state.lobby.seats, token), state}

  def handle_call(:group_info, _from, state) do
    {:reply, {state.group, state.topic}, state}
  end

  def handle_call(:snapshot, _from, state) do
    {:reply, {Lobby.view(state.lobby), state.world}, state}
  end

  def handle_call({:lobby_action, action}, _from, state) do
    {lobby, effects} = Lobby.handle_action(state.lobby, action)
    state = %{state | lobby: lobby} |> apply_effects(effects)
    broadcast_lobby(state)
    {:reply, {:ok, Lobby.view(state.lobby)}, state}
  end

  def handle_call({:select_game, index}, _from, state) do
    {lobby, effects} = Lobby.select_game(state.lobby, index)
    state = %{state | lobby: lobby} |> apply_effects(effects)
    broadcast_lobby(state)
    {:reply, {:ok, Lobby.view(state.lobby)}, state}
  end

  def handle_call({:set_option, key, value}, _from, state) do
    {lobby, effects} = Lobby.set_option(state.lobby, key, value)
    state = %{state | lobby: lobby} |> apply_effects(effects)
    broadcast_lobby(state)
    {:reply, {:ok, Lobby.view(state.lobby)}, state}
  end

  def handle_call({:claim, :table, token, _name, _opts}, _from, state) do
    {:reply, {:ok, {:table, token}, Lobby.view(state.lobby)}, state}
  end

  def handle_call({:claim, :spectator, token, name, opts}, _from, state) do
    {:ok, :spectator, seats} = Seats.join_spectator(state.lobby.seats, token, name, opts)
    state = %{state | lobby: Lobby.put_seats(state.lobby, seats)}
    broadcast_lobby(state)
    {:reply, {:ok, :spectator, Lobby.view(state.lobby)}, state}
  end

  def handle_call({:claim, :seat, token, name, opts}, _from, state) do
    case Seats.claim_seat(state.lobby.seats, token, name, opts) do
      {:ok, seat_id, seats} ->
        state = %{state | lobby: Lobby.put_seats(state.lobby, seats)}
        broadcast_lobby(state)
        {:reply, {:ok, seat_id, Lobby.view(state.lobby)}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:move_seat, _token, _target}, _from, %{lobby: %{screen: screen}} = state)
      when screen not in [:pick_game, :join_table] do
    {:reply, {:error, :game_in_progress}, state}
  end

  def handle_call({:move_seat, token, target_seat}, _from, state) do
    case Seats.move_seat(state.lobby.seats, token, target_seat) do
      {:ok, seat_id, seats} ->
        state = %{state | lobby: Lobby.put_seats(state.lobby, seats)}
        broadcast_lobby(state)
        {:reply, {:ok, seat_id, Lobby.view(state.lobby)}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl GenServer
  def handle_cast({:disconnect, token}, state) do
    role = Seats.role_for_token(state.lobby.seats, token)
    seats = Seats.disconnect(state.lobby.seats, token)
    state = %{state | lobby: Lobby.put_seats(state.lobby, seats)}
    state = maybe_reset_camera_for(state, role)
    broadcast_lobby(state)
    {:noreply, state}
  end

  def handle_cast({:update_camera, controller, params}, state) do
    camera = %{
      yaw: clamp_float(params["yaw"], state.camera.yaw, -360.0, 360.0),
      tilt: clamp_float(params["tilt"], state.camera.tilt, 0.0, 48.0),
      zoom: clamp_float(params["zoom"], state.camera.zoom, 0.72, 1.85),
      controller: controller
    }

    next = %{state | camera: camera}
    broadcast_camera(next)
    {:noreply, next}
  end

  def handle_cast({:reset_camera, controller}, state) do
    if controller == nil or state.camera.controller == nil or
         state.camera.controller == controller do
      next = %{state | camera: @default_camera}
      broadcast_camera(next)
      {:noreply, next}
    else
      {:noreply, state}
    end
  end

  def handle_cast({:broadcast_flair, player_id, kind, label}, state) do
    flair = %{
      seat: player_id,
      kind: kind,
      label: label,
      id: :erlang.unique_integer([:positive])
    }

    Group.dispatch(state.group, state.topic, {:parlor_flair, flair})
    {:noreply, state}
  end

  @impl GenServer
  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{world_monitor: ref} = state) do
    stop_bots(state.bots)
    state = %{state | world: nil, world_monitor: nil, active_game: nil, bots: []}
    broadcast_world(state, nil)
    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp apply_effects(state, effects) do
    Enum.reduce(effects, state, &apply_effect/2)
  end

  defp apply_effect({:start_game, game_module, seats}, state) do
    state = stop_active_world(state)

    active_seats =
      seats.seats
      |> Map.keys()
      |> Enum.sort()
      |> Enum.map(&{:seat, &1})

    spec_opts = [
      seats: seats,
      active_seats: active_seats,
      seat_count: length(active_seats),
      game_options: state.lobby.game_options,
      seed: :binary.decode_unsigned(:crypto.strong_rand_bytes(4))
    ]

    {world_mod, world_opts} = game_module.world_spec(spec_opts)
    {:ok, world} = World.start_link(Keyword.put(world_opts, :game, world_mod))
    monitor = Process.monitor(world)
    bots = spawn_bots(game_module, world, seats, state.bot_delay_ms)
    next = %{state | world: world, world_monitor: monitor, active_game: game_module, bots: bots}
    broadcast_world(next, world)
    next
  end

  defp apply_effect(:stop_game, state) do
    next = stop_active_world(state)
    broadcast_world(next, nil)
    next
  end

  defp apply_effect(_other, state), do: state

  defp stop_active_world(state) do
    stop_bots(state.bots)
    if state.world_monitor, do: Process.demonitor(state.world_monitor, [:flush])
    if state.world && Process.alive?(state.world), do: GenServer.stop(state.world, :normal)

    next = %{
      state
      | world: nil,
        world_monitor: nil,
        active_game: nil,
        bots: [],
        camera: @default_camera
    }

    broadcast_camera(next)
    next
  end

  defp spawn_bots(game_module, world, %Seats{seats: seats}, delay_ms) do
    if function_exported?(game_module, :bot_answer, 2) do
      for {seat_num, %{kind: :bot, name: name}} <- seats do
        start_bot(game_module, world, seat_num, name, delay_ms)
      end
    else
      []
    end
  end

  defp start_bot(game_module, world, seat_num, name, delay_ms) do
    seat_id = {:seat, seat_num}

    {:ok, pid} =
      Task.start(fn ->
        :ok =
          Player.join(
            world,
            seat_id,
            %{parlor_role: :seat, seat: seat_num, username: name},
            initial_frame: true
          )

        bot_loop(game_module, world, seat_id, delay_ms, nil)
      end)

    pid
  end

  defp bot_loop(game_module, world, seat_id, delay_ms, last_dec_key) do
    receive do
      {:cauldron_frame, %{view: %{decision: %{id: dec_id, since: since} = decision} = view}}
      when {since, dec_id} != last_dec_key ->
        pause_ms = bot_pause_ms(view, delay_ms)
        if pause_ms > 0, do: Process.sleep(pause_ms)
        answer = game_module.bot_answer(view, decision)
        Player.decide(world, seat_id, %{since: since, value: answer})
        bot_loop(game_module, world, seat_id, delay_ms, {since, dec_id})

      {:cauldron_frame, _frame} ->
        bot_loop(game_module, world, seat_id, delay_ms, last_dec_key)
    end
  end

  defp bot_pause_ms(_view, 0), do: 0

  defp bot_pause_ms(%{just_finished_trick: trick}, delay_ms) when trick != nil,
    do: max(delay_ms, 1_400)

  defp bot_pause_ms(%{just_cleared: cleared}, delay_ms) when cleared != nil,
    do: max(delay_ms, 1_200)

  defp bot_pause_ms(%{revealed_chien: chien}, delay_ms) when is_list(chien) and chien != [],
    do: max(delay_ms, 1_400)

  defp bot_pause_ms(%{game: :lettercraft, last_play: play}, delay_ms) when play != nil,
    do: max(delay_ms, 1_200)

  defp bot_pause_ms(%{game: :wordshake}, delay_ms),
    do: max(delay_ms, 2_800)

  defp bot_pause_ms(%{game: :poker}, delay_ms),
    do: max(delay_ms, 950)

  defp bot_pause_ms(%{game: :blackjack}, delay_ms),
    do: max(delay_ms, 850)

  defp bot_pause_ms(_view, delay_ms), do: delay_ms

  defp stop_bots(bots) do
    Enum.each(bots, fn pid -> if Process.alive?(pid), do: Process.exit(pid, :normal) end)
  end

  defp broadcast_lobby(state) do
    view = Lobby.view(state.lobby)
    Group.dispatch(state.group, state.topic, {:parlor_lobby, view})
  end

  defp broadcast_world(state, world) do
    Group.dispatch(state.group, state.topic, {:parlor_world, world, state.active_game})
  end

  defp broadcast_camera(state) do
    Group.dispatch(state.group, state.topic, {:parlor_camera, state.camera})
  end

  defp maybe_reset_camera_for(%{camera: %{controller: role}} = state, role) when role != nil do
    next = %{state | camera: @default_camera}
    broadcast_camera(next)
    next
  end

  defp maybe_reset_camera_for(state, _role), do: state

  defp clamp_float(val, _fallback, lo, hi) when is_number(val),
    do: (val * 1.0) |> max(lo) |> min(hi)

  defp clamp_float(_val, fallback, _lo, _hi), do: fallback

  defp start_discovery(module, opts) do
    case module.advertise(opts) do
      {:ok, handle} -> handle
      {:error, _reason} -> nil
    end
  end

  defp resolve_capabilities(adapter, nil), do: HostAdapter.capabilities_for(adapter)

  defp resolve_capabilities(_adapter, platform)
       when platform in [:tvos, :android_tv, :desktop, :browser],
       do: HostAdapter.default_capabilities(platform)

  defp resolve_capabilities(adapter, _other), do: HostAdapter.capabilities_for(adapter)
end
