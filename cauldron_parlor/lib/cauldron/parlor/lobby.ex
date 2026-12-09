defmodule Cauldron.Parlor.Lobby do
  @moduledoc """
  Input-agnostic host lobby and pause scaffold.

  Driven purely by abstract navigation actions (`:up`, `:down`, `:left`, `:right`, `:confirm`,
  `:back`, `:menu`) so keyboard, mouse/touch, gamepad, Android TV D-pad, and Apple TV Siri
  Remote adapters all drive the exact same state machine.
  """

  alias Cauldron.Parlor.{Game, Seats}

  @type screen :: :pick_game | :join_table | :playing | :pause_overlay
  @type action ::
          :up
          | :down
          | :left
          | :right
          | :confirm
          | :back
          | :menu
          | :quit_game
          | :rematch
          | :toggle_renege
          | :cycle_target_score
          | :toggle_tarot_prise
          | :cycle_table_size

  @type t :: %__MODULE__{
          games: [module()],
          selected_index: non_neg_integer(),
          screen: screen(),
          seats: Seats.t(),
          fill_bots?: boolean(),
          game_options: map(),
          focus_index: non_neg_integer(),
          pause_index: non_neg_integer(),
          join_url: String.t() | nil
        }

  @pause_items [:resume, :toggle_qr, :return_to_lobby]

  @enforce_keys [:games, :screen, :seats]
  defstruct [
    :games,
    :screen,
    :seats,
    selected_index: 0,
    fill_bots?: false,
    game_options: %{},
    focus_index: 0,
    pause_index: 0,
    join_url: nil
  ]

  @doc """
  Initializes a lobby for `games` (a non-empty list of `Cauldron.Parlor.Game` modules).

  Single-game apps skip `:pick_game` and land directly on `:join_table`.
  """
  @spec new([module()], keyword()) :: t()
  def new([first | _rest] = games, opts \\ []) do
    game_options = default_options(first)
    {min_seats, max_seats} = effective_seat_bounds(first, game_options)
    pin = Keyword.get(opts, :pin)
    seat_opts = [min_seats: min_seats, max_seats: max_seats] ++ if(pin, do: [pin: pin], else: [])
    screen = if length(games) == 1, do: :join_table, else: :pick_game

    %__MODULE__{
      games: games,
      screen: screen,
      seats: Seats.new(seat_opts),
      fill_bots?: Keyword.get(opts, :fill_bots?, false),
      game_options: game_options,
      join_url: Keyword.get(opts, :join_url)
    }
  end

  @doc "The currently selected `Cauldron.Parlor.Game` module."
  @spec selected_game(t()) :: module()
  def selected_game(%__MODULE__{games: games, selected_index: idx}), do: Enum.at(games, idx)

  @doc "Applies an abstract navigation `action`, returning `{lobby, effects}`."
  @spec handle_action(t(), action()) :: {t(), [term()]}
  def handle_action(%__MODULE__{screen: screen} = lobby, :quit_game)
      when screen in [:playing, :pause_overlay] do
    target = if length(lobby.games) == 1, do: :join_table, else: :pick_game
    seats = Seats.clear_bots(lobby.seats)
    {%{lobby | screen: target, pause_index: 0, seats: seats}, [:stop_game]}
  end

  def handle_action(%__MODULE__{screen: screen} = lobby, :rematch)
      when screen in [:playing, :pause_overlay] do
    next = %{lobby | screen: :playing, pause_index: 0}
    {next, [{:start_game, selected_game(next), next.seats}]}
  end

  def handle_action(%__MODULE__{screen: :pick_game} = lobby, action),
    do: pick_game_action(lobby, action)

  def handle_action(%__MODULE__{screen: :join_table} = lobby, action),
    do: join_table_action(lobby, action)

  def handle_action(%__MODULE__{screen: :playing} = lobby, :menu),
    do: {%{lobby | screen: :pause_overlay, pause_index: 0}, []}

  def handle_action(%__MODULE__{screen: :playing} = lobby, _action), do: {lobby, []}

  def handle_action(%__MODULE__{screen: :pause_overlay} = lobby, action),
    do: pause_action(lobby, action)

  @doc "Updates the seat registry inside the lobby."
  @spec put_seats(t(), Seats.t()) :: t()
  def put_seats(%__MODULE__{} = lobby, %Seats{} = seats), do: %{lobby | seats: seats}

  @doc "Selects game at `index` directly and advances to `:join_table`."
  @spec select_game(t(), non_neg_integer()) :: {t(), [term()]}
  def select_game(%__MODULE__{games: games} = lobby, index)
      when is_integer(index) and index >= 0 and index < length(games) do
    picked = %{lobby | selected_index: index}
    pick_game_action(picked, :confirm)
  end

  def select_game(%__MODULE__{} = lobby, _index), do: {lobby, []}

  @doc "Updates a declared option on the currently selected game (resizing seats when `:target_seats` changes)."
  @spec set_option(t(), atom() | String.t(), term()) :: {t(), [term()]}
  def set_option(%__MODULE__{} = lobby, key, value) do
    game = selected_game(lobby)
    options = Map.get(game.meta(), :options, [])

    with {:ok, opt} <- find_option(options, key),
         {:ok, choice} <- find_choice(opt.choices, value) do
      next_opts = Map.put(lobby.game_options, opt.key, choice.value)
      {min_s, max_s} = effective_seat_bounds(game, next_opts)

      seats =
        if opt.key == :target_seats do
          Seats.reseat(lobby.seats, min_s, max_s)
        else
          lobby.seats
        end

      {%{lobby | game_options: next_opts, seats: seats}, []}
    else
      :error -> {lobby, []}
    end
  end

  @doc "Sets the LAN join URL shown alongside the QR code."
  @spec put_join_url(t(), String.t()) :: t()
  def put_join_url(%__MODULE__{} = lobby, url), do: %{lobby | join_url: url}

  @doc "Builds a plain view map any renderer (2D, 3D, SwiftUI, HTML) can display."
  @spec view(t()) :: map()
  def view(%__MODULE__{} = lobby) do
    game = selected_game(lobby)

    %{
      screen: lobby.screen,
      games: Enum.map(lobby.games, & &1.meta()),
      selected_index: lobby.selected_index,
      selected_game: game.meta(),
      pin: lobby.seats.pin,
      join_url: lobby.join_url,
      roster: Seats.roster(lobby.seats),
      ready?: Seats.ready?(lobby.seats) or lobby.fill_bots?,
      fill_bots?: lobby.fill_bots?,
      game_options: lobby.game_options,
      focus_index: lobby.focus_index,
      pause_items: @pause_items,
      pause_index: lobby.pause_index
    }
  end

  defp pick_game_action(lobby, :up), do: {move_game(lobby, -1), []}
  defp pick_game_action(lobby, :left), do: {move_game(lobby, -1), []}
  defp pick_game_action(lobby, :down), do: {move_game(lobby, 1), []}
  defp pick_game_action(lobby, :right), do: {move_game(lobby, 1), []}

  defp pick_game_action(lobby, :confirm) do
    game = selected_game(lobby)
    game_options = default_options(game)
    {min_seats, max_seats} = effective_seat_bounds(game, game_options)
    seats = Seats.reseat(lobby.seats, min_seats, max_seats)

    {%{lobby | screen: :join_table, seats: seats, game_options: game_options, focus_index: 0},
     [{:game_selected, game}]}
  end

  defp pick_game_action(lobby, _other), do: {lobby, []}

  defp join_table_action(lobby, :up), do: {move_join_focus(lobby, -1), []}
  defp join_table_action(lobby, :down), do: {move_join_focus(lobby, 1), []}
  defp join_table_action(%{focus_index: 0} = lobby, :left), do: {toggle_bots(lobby), []}
  defp join_table_action(%{focus_index: 0} = lobby, :right), do: {toggle_bots(lobby), []}
  defp join_table_action(lobby, :left), do: {cycle_focused_option(lobby, -1), []}
  defp join_table_action(lobby, :right), do: {cycle_focused_option(lobby, 1), []}

  defp join_table_action(lobby, :toggle_renege) do
    cur = Map.get(lobby.game_options, :allow_renege?, false)
    {%{lobby | game_options: Map.put(lobby.game_options, :allow_renege?, not cur)}, []}
  end

  defp join_table_action(lobby, :cycle_target_score) do
    next =
      case Map.get(lobby.game_options, :target_score, 500) do
        500 -> 250
        250 -> 300
        _other -> 500
      end

    {%{lobby | game_options: Map.put(lobby.game_options, :target_score, next)}, []}
  end

  defp join_table_action(lobby, :toggle_tarot_prise) do
    cur = Map.get(lobby.game_options, :allow_prise?, true)
    {%{lobby | game_options: Map.put(lobby.game_options, :allow_prise?, not cur)}, []}
  end

  defp join_table_action(lobby, :cycle_table_size) do
    %{min_seats: min_s, max_seats: max_s} = lobby.seats
    cur = Map.get(lobby.game_options, :target_seats, min_s)
    next = if cur >= max_s, do: min_s, else: max(min_s, cur + 1)
    {%{lobby | game_options: Map.put(lobby.game_options, :target_seats, next)}, []}
  end

  defp join_table_action(%{focus_index: idx} = lobby, :confirm) when idx > 0 do
    {cycle_focused_option(lobby, 1), []}
  end

  defp join_table_action(lobby, :confirm) do
    resolved = Seats.resolve_requests(lobby.seats)
    target = Map.get(lobby.game_options, :target_seats)
    seats = if lobby.fill_bots?, do: Seats.fill_bots(resolved, target), else: resolved

    if Seats.ready?(seats) do
      next = %{lobby | screen: :playing, seats: seats}
      {next, [{:start_game, selected_game(next), seats}]}
    else
      {lobby, [{:notice, :need_more_players}]}
    end
  end

  defp join_table_action(%__MODULE__{games: [_only]} = lobby, :back), do: {lobby, []}
  defp join_table_action(%__MODULE__{games: [_only]} = lobby, :menu), do: {lobby, []}

  defp join_table_action(lobby, :back), do: {%{lobby | screen: :pick_game}, []}
  defp join_table_action(lobby, :menu), do: {%{lobby | screen: :pick_game}, []}
  defp join_table_action(lobby, _other), do: {lobby, []}

  defp pause_action(lobby, :up),
    do: {%{lobby | pause_index: Integer.mod(lobby.pause_index - 1, length(@pause_items))}, []}

  defp pause_action(lobby, :down),
    do: {%{lobby | pause_index: Integer.mod(lobby.pause_index + 1, length(@pause_items))}, []}

  defp pause_action(lobby, :back), do: {%{lobby | screen: :playing}, []}
  defp pause_action(lobby, :menu), do: {%{lobby | screen: :playing}, []}

  defp pause_action(lobby, :confirm) do
    case Enum.at(@pause_items, lobby.pause_index) do
      :resume ->
        {%{lobby | screen: :playing}, []}

      :toggle_qr ->
        {lobby, [:toggle_qr]}

      :return_to_lobby ->
        target = if length(lobby.games) == 1, do: :join_table, else: :pick_game
        {%{lobby | screen: target}, [:stop_game]}
    end
  end

  defp pause_action(lobby, _other), do: {lobby, []}

  defp move_game(%__MODULE__{games: games, selected_index: idx} = lobby, delta) do
    %{lobby | selected_index: Integer.mod(idx + delta, length(games))}
  end

  defp move_join_focus(%__MODULE__{focus_index: idx} = lobby, delta) do
    total_rows = 1 + length(Map.get(selected_game(lobby).meta(), :options, []))
    %{lobby | focus_index: Integer.mod(idx + delta, total_rows)}
  end

  defp cycle_focused_option(%__MODULE__{focus_index: idx} = lobby, delta) when idx > 0 do
    options = Map.get(selected_game(lobby).meta(), :options, [])

    case Enum.at(options, idx - 1) do
      %{key: key, choices: [_ | _] = choices, default: default} ->
        current = Map.get(lobby.game_options, key, default)
        cur_idx = Enum.find_index(choices, &(&1.value == current)) || 0
        next_choice = Enum.at(choices, Integer.mod(cur_idx + delta, length(choices)))
        {next_lobby, _effects} = set_option(lobby, key, next_choice.value)
        next_lobby

      _other ->
        lobby
    end
  end

  defp cycle_focused_option(lobby, _delta), do: lobby

  defp toggle_bots(%__MODULE__{fill_bots?: fill?} = lobby) do
    next_fill? = not fill?
    seats = if next_fill?, do: lobby.seats, else: Seats.clear_bots(lobby.seats)
    %{lobby | fill_bots?: next_fill?, seats: seats}
  end

  defp default_options(game) do
    game.meta()
    |> Map.get(:options, [])
    |> Map.new(fn opt -> {opt.key, opt.default} end)
  end

  defp effective_seat_bounds(game, game_options) do
    {min_s, max_s} = Game.seat_bounds(game)
    open? = Map.get(game.meta(), :open_seats, false)

    case {open?, Map.get(game_options, :target_seats)} do
      {false, n} when is_integer(n) and n >= min_s and n <= max_s -> {n, n}
      _other -> {min_s, max_s}
    end
  end

  defp find_option(options, key) do
    key_str = to_string(key)

    case Enum.find(options, fn opt -> opt.key == key or Atom.to_string(opt.key) == key_str end) do
      nil -> :error
      opt -> {:ok, opt}
    end
  end

  defp find_choice(choices, value) do
    case Enum.find(choices, &choice_matches?(&1.value, value)) do
      nil -> :error
      choice -> {:ok, choice}
    end
  end

  defp choice_matches?(target, raw) when target == raw, do: true

  defp choice_matches?(target, raw) when is_atom(target) and is_binary(raw),
    do: Atom.to_string(target) == raw

  defp choice_matches?(_target, _raw), do: false
end
