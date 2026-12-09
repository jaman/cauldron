defmodule Cauldron.Parlor.WebSocket do
  @moduledoc """
  Role-aware WebSocket handler (`WebSock`) for a Parlor host.

  Each connection attaches to `Cauldron.Parlor.Host` as `:table`, `:seat`, `:gm`, or
  `:spectator`, subscribes to lobby/world transitions, joins the active `Cauldron.World`
  under its own player id, and forwards ONLY its filtered `view/2` and visible events.

  Retains the player's latest raw Elixir `view` so browser clients can submit type-safe
  decisions by option index (`"decide_option"`), hand indices (`"decide_hand_indices"`), or
  structured tile placements (`"lettercraft"`) without untrusted atom conversion.
  """

  @behaviour WebSock

  alias Cauldron.Parlor.Host
  alias Cauldron.Player

  @keepalive_ms 25_000

  @allowed_actions %{
    "up" => :up,
    "down" => :down,
    "left" => :left,
    "right" => :right,
    "confirm" => :confirm,
    "back" => :back,
    "menu" => :menu,
    "quit_game" => :quit_game,
    "rematch" => :rematch,
    "toggle_renege" => :toggle_renege,
    "cycle_target_score" => :cycle_target_score,
    "toggle_tarot_prise" => :toggle_tarot_prise,
    "cycle_table_size" => :cycle_table_size
  }

  @allowed_flairs %{
    "slam" => :slam,
    "flourish" => :flourish,
    "thunder" => :thunder,
    "knock" => :knock
  }

  @impl WebSock
  def init(opts) do
    host = Keyword.fetch!(opts, :host)
    role = Keyword.fetch!(opts, :role)
    token = Keyword.fetch!(opts, :token)
    name = Keyword.fetch!(opts, :name)

    with {:ok, player_id, lobby_view} <- Host.claim(host, role, token, name),
         {:ok, _view, world} <-
           Host.subscribe(host, %{role: role, player_id: player_id, name: name}) do
      state = %{
        host: host,
        role: role,
        player_id: player_id,
        token: token,
        name: name,
        world: nil,
        last_view: nil
      }

      state = attach_world(state, world)
      Process.send_after(self(), :keepalive, @keepalive_ms)

      hello =
        encode_frame(%{
          type: "welcome",
          role: role,
          player_id: encode_term(player_id),
          name: name,
          lobby: encode_term(lobby_view)
        })

      {:push, {:text, hello}, state}
    else
      {:error, reason} ->
        {:stop, :normal, {4001, to_string(reason)}, %{}}
    end
  end

  @impl WebSock
  def handle_in({text, [opcode: :text]}, state) do
    case Jason.decode(text) do
      {:ok, payload} -> handle_command(payload, state)
      {:error, _reason} -> {:ok, state}
    end
  end

  def handle_in(_other, state), do: {:ok, state}

  @impl WebSock
  def handle_info({:parlor_lobby, view}, state) do
    next = sync_seat_assignment(state)

    payload = %{
      type: "lobby",
      lobby: encode_term(view),
      player_id: encode_term(next.player_id)
    }

    {:push, {:text, encode_frame(payload)}, next}
  end

  def handle_info({:parlor_world, world, _game}, state) do
    next = attach_world(%{state | last_view: nil}, world)
    {:push, {:text, encode_frame(%{type: "world", active: world != nil})}, next}
  end

  def handle_info({:parlor_camera, camera}, state) do
    payload = %{type: "camera", camera: encode_term(camera)}
    {:push, {:text, encode_frame(payload)}, state}
  end

  def handle_info({:parlor_flair, flair}, %{role: :table} = state) do
    payload = %{type: "flair", flair: encode_term(flair)}
    {:push, {:text, encode_frame(payload)}, state}
  end

  def handle_info({:parlor_flair, _flair}, state), do: {:ok, state}

  def handle_info({:cauldron_frame, %{view: view, events: []}}, %{last_view: view} = state) do
    {:ok, state}
  end

  def handle_info({:cauldron_frame, %{tick: seq, view: view, events: events}}, state) do
    payload = %{
      type: "frame",
      seq: seq,
      view: encode_term(view),
      events: encode_term(events)
    }

    {:push, {:text, encode_frame(payload)}, %{state | last_view: view}}
  end

  def handle_info(:keepalive, state) do
    Process.send_after(self(), :keepalive, @keepalive_ms)
    {:push, {:ping, <<>>}, state}
  end

  def handle_info(_other, state), do: {:ok, state}

  @impl WebSock
  def terminate(_reason, %{host: host, token: token}) do
    if Process.alive?(host), do: Host.disconnect(host, token)
    :ok
  end

  def terminate(_reason, _state), do: :ok

  defp handle_command(%{"type" => "ping"}, state),
    do: {:push, {:text, encode_frame(%{type: "pong"})}, state}

  defp handle_command(
         %{"type" => "decide", "answer" => answer} = payload,
         %{world: world} = state
       )
       when is_pid(world) do
    Player.decide(world, state.player_id, stamp(answer, payload["since"]))
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "decide_option", "index" => idx} = payload,
         %{world: world, last_view: %{decision: %{options: options}}} = state
       )
       when is_pid(world) and is_list(options) and is_integer(idx) and idx >= 0 do
    case Enum.fetch(options, idx) do
      {:ok, option} ->
        maybe_broadcast_flair(state, payload["flair"], payload["flair_label"])
        Player.decide(world, state.player_id, stamp(option, payload["since"]))

      :error ->
        :ok
    end

    {:ok, state}
  end

  defp handle_command(%{"type" => "flair", "kind" => kind} = payload, %{world: world} = state)
       when is_pid(world) and is_binary(kind) do
    maybe_broadcast_flair(state, kind, payload["label"])
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "decide_hand_indices", "indices" => indices} = payload,
         %{world: world, last_view: %{zones: zones}} = state
       )
       when is_pid(world) and is_list(indices) do
    hand = player_zone_items(zones, :hand, state.player_id)

    chosen =
      for i <- indices, is_integer(i), {:ok, card} <- [Enum.fetch(hand, i)], do: card

    Player.decide(world, state.player_id, stamp(chosen, payload["since"]))
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "lettercraft", "op" => op} = payload,
         %{world: world} = state
       )
       when is_pid(world) do
    submit_lettercraft(op, payload, state)
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "wordshake", "op" => op} = payload,
         %{world: world} = state
       )
       when is_pid(world) do
    submit_wordshake(op, payload, state)
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "poker", "op" => op} = payload,
         %{world: world} = state
       )
       when is_pid(world) do
    submit_poker(op, payload, state)
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "blackjack", "op" => op} = payload,
         %{world: world} = state
       )
       when is_pid(world) do
    submit_blackjack(op, payload, state)
    {:ok, state}
  end

  defp handle_command(%{"type" => "next_hand"}, %{world: world} = state)
       when is_pid(world) do
    Player.decide(world, state.player_id, :next_hand)
    {:ok, state}
  end

  defp handle_command(%{"type" => "peek"}, %{world: world} = state)
       when is_pid(world) do
    Player.decide(world, state.player_id, :peek)
    {:ok, state}
  end

  defp handle_command(
         %{"type" => "call_renege", "accused_seat" => accused, "book" => book},
         %{world: world} = state
       )
       when is_pid(world) and is_integer(accused) and accused in 1..4 and is_integer(book) and
              book >= 1 do
    Player.decide(world, state.player_id, {:call_renege, {:seat, accused}, book})
    {:ok, state}
  end

  defp handle_command(%{"type" => "move_seat", "seat" => target}, %{role: role} = state)
       when role in [:seat, :spectator] and is_integer(target) and target >= 1 do
    case Host.move_seat(state.host, state.token, target) do
      {:ok, seat_id, _view} -> {:ok, %{state | player_id: seat_id}}
      {:error, _reason} -> {:ok, state}
    end
  end

  defp handle_command(%{"type" => "lobby_select", "index" => idx}, state)
       when is_integer(idx) and idx >= 0 do
    case Host.select_game(state.host, idx) do
      {:ok, _view} -> {:ok, state}
      {:error, _reason} -> {:ok, state}
    end
  end

  defp handle_command(%{"type" => "set_option", "key" => key, "value" => value}, state)
       when is_binary(key) do
    case Host.set_option(state.host, key, value) do
      {:ok, _view} -> {:ok, state}
      {:error, _reason} -> {:ok, state}
    end
  end

  defp handle_command(%{"type" => "table_camera", "op" => "update"} = payload, state) do
    if can_control_camera?(state) do
      Host.update_camera(state.host, state.player_id, payload)
    end

    {:ok, state}
  end

  defp handle_command(%{"type" => "table_camera", "op" => "reset"}, state) do
    Host.reset_camera(state.host, state.player_id)
    {:ok, state}
  end

  defp handle_command(%{"type" => "lobby_action", "action" => action_name}, state)
       when is_binary(action_name) do
    case Map.fetch(@allowed_actions, action_name) do
      {:ok, action} ->
        case Host.lobby_action(state.host, action) do
          {:ok, _view} -> {:ok, state}
          {:error, _reason} -> {:ok, state}
        end

      :error ->
        {:ok, state}
    end
  end

  defp handle_command(_unknown, state), do: {:ok, state}

  defp submit_lettercraft("clear", _payload, state),
    do: Player.decide(state.world, state.player_id, :clear_draft)

  defp submit_lettercraft("pass", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:pass, payload["since"]))

  defp submit_lettercraft("commit", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:commit_draft, payload["since"]))

  defp submit_lettercraft("draft", %{"placements" => raw}, %{last_view: %{zones: zones}} = state)
       when is_list(raw) do
    rack = player_zone_items(zones, :rack, state.player_id)
    placements = Enum.flat_map(raw, &decode_placement(&1, rack))
    Player.decide(state.world, state.player_id, {:draft, placements})
  end

  defp submit_lettercraft(_op, _payload, _state), do: :ok

  defp submit_wordshake("submit", %{"word" => word}, state) when is_binary(word),
    do: Player.decide(state.world, state.player_id, {:submit_word, word})

  defp submit_wordshake("remove", %{"word" => word}, state) when is_binary(word),
    do: Player.decide(state.world, state.player_id, {:remove_word, word})

  defp submit_wordshake("end_round", _payload, state),
    do: Player.decide(state.world, state.player_id, :end_round)

  defp submit_wordshake("next_round", _payload, state),
    do: Player.decide(state.world, state.player_id, :next_round)

  defp submit_wordshake("shake", _payload, state),
    do: Player.decide(state.world, state.player_id, :shake)

  defp submit_wordshake(_op, _payload, _state), do: :ok

  defp submit_poker("fold", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:fold, payload["since"]))

  defp submit_poker("check", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:check, payload["since"]))

  defp submit_poker("call", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:call, payload["since"]))

  defp submit_poker("all_in", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:all_in, payload["since"]))

  defp submit_poker("bet", %{"amount" => amt} = payload, state) when is_integer(amt) and amt > 0,
    do: Player.decide(state.world, state.player_id, stamp({:bet, amt}, payload["since"]))

  defp submit_poker("raise_to", %{"amount" => amt} = payload, state)
       when is_integer(amt) and amt > 0,
       do: Player.decide(state.world, state.player_id, stamp({:raise_to, amt}, payload["since"]))

  defp submit_poker("rebuy", _payload, state),
    do: Player.decide(state.world, state.player_id, :rebuy)

  defp submit_poker("next_hand", _payload, state),
    do: Player.decide(state.world, state.player_id, :next_hand)

  defp submit_poker(_op, _payload, _state), do: :ok

  defp submit_blackjack("bet", %{"amount" => amt} = payload, state)
       when is_integer(amt) and amt > 0,
       do: Player.decide(state.world, state.player_id, stamp({:bet, amt}, payload["since"]))

  defp submit_blackjack("hit", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:hit, payload["since"]))

  defp submit_blackjack("stand", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:stand, payload["since"]))

  defp submit_blackjack("double", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:double, payload["since"]))

  defp submit_blackjack("split", payload, state),
    do: Player.decide(state.world, state.player_id, stamp(:split, payload["since"]))

  defp submit_blackjack("rebuy", _payload, state),
    do: Player.decide(state.world, state.player_id, :rebuy)

  defp submit_blackjack("next_hand", _payload, state),
    do: Player.decide(state.world, state.player_id, :next_hand)

  defp submit_blackjack(_op, _payload, _state), do: :ok

  defp decode_placement(%{"row" => r, "col" => c, "rack_index" => i} = item, rack)
       when is_integer(r) and is_integer(c) and is_integer(i) do
    case Enum.fetch(rack, i) do
      {:ok, tile} ->
        base = %{row: r, col: c, tile: tile}
        as_letter = item["as"]

        [
          if(is_binary(as_letter) and as_letter != "",
            do: Map.put(base, :as, as_letter),
            else: base
          )
        ]

      :error ->
        []
    end
  end

  defp decode_placement(_item, _rack), do: []

  defp player_zone_items(zones, kind, player_id) do
    case Map.get(zones, {kind, player_id}) do
      %{visible: true, items: items} -> items
      _other -> []
    end
  end

  defp stamp(value, since) when is_integer(since), do: %{since: since, value: value}
  defp stamp(value, _since), do: value

  defp maybe_broadcast_flair(state, kind_str, label) when is_binary(kind_str) do
    case Map.fetch(@allowed_flairs, kind_str) do
      {:ok, kind} ->
        clean_label = if is_binary(label), do: String.slice(label, 0, 24), else: nil
        Host.broadcast_flair(state.host, state.player_id, kind, clean_label)

      :error ->
        :ok
    end
  end

  defp maybe_broadcast_flair(_state, _kind, _label), do: :ok

  defp attach_world(state, nil), do: %{state | world: nil}
  defp attach_world(%{world: world} = state, world), do: state

  defp attach_world(state, world) when is_pid(world) do
    state = sync_seat_assignment(state)
    effective_role = if state.player_id == :spectator, do: :spectator, else: state.role

    props = %{
      parlor_role: effective_role,
      seat: seat_number(state.player_id),
      player_token: state.token,
      username: state.name,
      client_kind: :web
    }

    case Player.join(world, state.player_id, props, initial_frame: true) do
      :ok -> %{state | world: world}
      {:error, _reason} -> state
    end
  end

  defp seat_number({:seat, n}), do: n
  defp seat_number(_other), do: nil

  defp sync_seat_assignment(%{role: :seat, host: host, token: token} = state) do
    case Host.role_for_token(host, token) do
      nil -> state
      role -> %{state | player_id: role}
    end
  end

  defp sync_seat_assignment(state), do: state

  defp encode_frame(map), do: Jason.encode!(map)

  defp encode_term(fun) when is_function(fun), do: "custom"
  defp encode_term(%MapSet{} = set), do: set |> MapSet.to_list() |> Enum.map(&encode_term/1)
  defp encode_term(%_{} = struct), do: struct |> Map.from_struct() |> encode_term()

  defp encode_term(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {encode_key(k), encode_term(v)} end)
  end

  defp encode_term(list) when is_list(list), do: Enum.map(list, &encode_term/1)

  defp encode_term(tuple) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.map(&encode_term/1)

  defp encode_term(atom) when is_atom(atom) and not is_boolean(atom) and not is_nil(atom),
    do: Atom.to_string(atom)

  defp encode_term(other), do: other

  defp can_control_camera?(%{role: :table}), do: true
  defp can_control_camera?(%{last_view: nil}), do: true
  defp can_control_camera?(%{last_view: %{decision: dec}}) when dec != nil, do: true

  defp can_control_camera?(%{player_id: id, last_view: %{turn: id}}), do: true

  defp can_control_camera?(%{last_view: %{phase: phase}})
       when phase in [:hand_over, :game_over, :redeal, :exhaustive_draw],
       do: true

  defp can_control_camera?(_state), do: false

  defp encode_key({:seat, n}) when is_integer(n), do: "seat:#{n}"

  defp encode_key({zone, {:seat, n}}) when is_atom(zone) and is_integer(n),
    do: "#{zone}:seat:#{n}"

  defp encode_key(key) when is_atom(key), do: Atom.to_string(key)
  defp encode_key(key) when is_binary(key), do: key
  defp encode_key(key), do: inspect(key)
end
