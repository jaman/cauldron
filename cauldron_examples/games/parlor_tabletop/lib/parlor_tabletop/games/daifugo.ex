defmodule ParlorTabletop.Games.Daifugo do
  @moduledoc """
  Japanese family climbing/shedding card game *Daifugo / Daihinmin (大富豪)*.

  Supports 3–6 seats on a standard 52-card (+ 2 Jokers) deck with Japanese strength ordering
  (`3 < 4 < ... < A < 2 < Joker`), singles/pairs/triples/quads, **Kakumei (Revolution)**
  inverting card ranks when 4-of-a-kind is played, and **8-giri** clearing the pile on any 8.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}

  @strength %{
    3 => 1,
    4 => 2,
    5 => 3,
    6 => 4,
    7 => 5,
    8 => 6,
    9 => 7,
    10 => 8,
    :jack => 9,
    :queen => 10,
    :king => 11,
    :ace => 12,
    2 => 13
  }

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :daifugo,
      name: "Daifugo (大富豪)",
      tagline: "Japanese climbing card game with Revolution and 8-giri",
      seats: 3..6,
      genre: :card,
      tags: [:cards, :japanese, :family],
      theme: :kyoto_cedar,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"},
            %{value: 5, label: "5 Players"},
            %{value: 6, label: "6 Players"}
          ],
          default: 4
        },
        %{
          key: :allow_eight_giri?,
          label: "8-Giri (8 Clears)",
          choices: [
            %{value: true, label: "On"},
            %{value: false, label: "Off"}
          ],
          default: true
        },
        %{
          key: :allow_revolution?,
          label: "Revolution (4-of-a-Kind)",
          choices: [
            %{value: true, label: "On"},
            %{value: false, label: "Off"}
          ],
          default: true
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    count = Keyword.get(opts, :seat_count, 4)
    active_seats = Keyword.get(opts, :active_seats)
    game_options = Keyword.get(opts, :game_options, %{})

    {__MODULE__,
     sources: [:input, :decisions],
     game_opts: [
       seed: seed,
       seat_count: count,
       active_seats: active_seats,
       allow_eight_giri?: Map.get(game_options, :allow_eight_giri?, true),
       allow_revolution?: Map.get(game_options, :allow_revolution?, true)
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(%{just_cleared: cleared}, delay_ms) when cleared != nil,
    do: max(delay_ms, 1_200)

  def bot_pause_ms(_view, delay_ms), do: delay_ms

  @impl Cauldron.Parlor.Game
  def bot_answer(_view, %{kind: :play_or_pass, options: [first | _]}), do: first

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 4)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    {cards, rng} = Deck.shuffle(Deck.standard(jokers: 2), rng)

    hands = deal_round_robin(cards, seats)

    zones =
      Enum.reduce(hands, Zones.new() |> Zones.put(:pile, :public, []), fn {seat, hand}, acc ->
        Zones.put(acc, {:hand, seat}, {:owner, seat}, hand)
      end)

    turns = Turns.new(seats)
    first = Turns.current(turns)
    legal = legal_plays(Zones.items(zones, {:hand, first}), nil, false)
    decisions = Decisions.ask(Decisions.new(), first, :play_or_pass, options: legal, since: 1)

    %{
      phase: :playing,
      seats: seats,
      zones: zones,
      turns: turns,
      decisions: decisions,
      pile_top: nil,
      last_player: nil,
      just_cleared: nil,
      passed: MapSet.new(),
      allow_eight_giri?: Keyword.get(opts, :allow_eight_giri?, true),
      allow_revolution?: Keyword.get(opts, :allow_revolution?, true),
      revolution?: false,
      finished: [],
      seq: 1,
      rng: rng
    }
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, :pass, decisions} -> apply_pass(state, id, decisions)
      {:ok, cards, decisions} -> apply_play(state, id, cards, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :daifugo,
      phase: state.phase,
      turn: Turns.current(state.turns),
      pile_top: state.pile_top,
      last_player: state.last_player,
      passed: MapSet.to_list(state.passed),
      just_cleared: state.just_cleared,
      revolution?: state.revolution?,
      finished: state.finished,
      ranks: rank_titles(state.finished),
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :daifugo,
      phase: state.phase,
      seat: id,
      turn: Turns.current(state.turns),
      pile_top: state.pile_top,
      last_player: state.last_player,
      passed: MapSet.to_list(state.passed),
      just_cleared: state.just_cleared,
      revolution?: state.revolution?,
      finished: state.finished,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  @doc "Computes legal play groups (each a list of cards) plus `:pass` when a pile is active."
  @spec legal_plays([map()], [map()] | nil, boolean()) :: [:pass | [map()]]
  def legal_plays(hand, pile_top, revolution?) do
    groups =
      hand
      |> Enum.group_by(&card_rank_key/1)
      |> Enum.flat_map(fn {_rank, cards} ->
        for size <- 1..length(cards), do: Enum.take(cards, size)
      end)

    valid =
      case pile_top do
        nil ->
          groups

        top ->
          Enum.filter(groups, &(length(&1) == length(top) and beats?(&1, top, revolution?)))
      end

    if pile_top == nil, do: valid, else: valid ++ [:pass]
  end

  @doc "Strength of a card under normal or Revolution (`revolution?: true`) ordering."
  @spec card_strength(map(), boolean()) :: integer()
  def card_strength(%{suit: :joker}, _revolution?), do: 100

  def card_strength(%{rank: rank}, false), do: Map.fetch!(@strength, rank)
  def card_strength(%{rank: rank}, true), do: 14 - Map.fetch!(@strength, rank)

  defp beats?([a | _], [b | _], revolution?),
    do: card_strength(a, revolution?) > card_strength(b, revolution?)

  defp card_rank_key(%{suit: :joker}), do: :joker
  defp card_rank_key(%{rank: rank}), do: rank

  defp apply_pass(state, id, decisions) do
    passed = MapSet.put(state.passed, id)
    seq = state.seq + 1
    active = active_seats(state)

    if MapSet.size(passed) >= length(active) - 1 and state.last_player != nil do
      clear_pile(%{state | seq: seq}, state.last_player, :all_passed, decisions, [
        {:public, {:passed, id}}
      ])
    else
      advance_to_next(%{state | passed: passed, seq: seq}, decisions, [{:public, {:passed, id}}])
    end
  end

  defp apply_play(state, id, cards, decisions) do
    zones =
      state.zones
      |> Zones.update({:hand, id}, &(&1 -- cards))
      |> Zones.put(:pile, :public, cards)

    revolution? =
      if state.allow_revolution?,
        do: next_revolution(state.revolution?, cards),
        else: state.revolution?

    eight_giri? = state.allow_eight_giri? and Enum.any?(cards, &(&1.rank == 8))
    empty? = Zones.items(zones, {:hand, id}) == []
    finished = append_if(state.finished, id, empty?)
    turns = remove_if(state.turns, id, empty?)
    events = play_events(id, cards, revolution?, eight_giri?)

    next_state = %{
      state
      | zones: zones,
        turns: turns,
        pile_top: cards,
        last_player: id,
        just_cleared: nil,
        passed: MapSet.new(),
        revolution?: revolution?,
        finished: finished,
        seq: state.seq + 1
    }

    finish_or_continue_play(next_state, id, empty?, eight_giri?, decisions, events)
  end

  defp next_revolution(current, cards) when length(cards) >= 4, do: not current
  defp next_revolution(current, _cards), do: current

  defp append_if(list, item, true), do: list ++ [item]
  defp append_if(list, _item, false), do: list

  defp remove_if(turns, id, true), do: Turns.remove_seat(turns, id)
  defp remove_if(turns, _id, false), do: turns

  defp play_events(id, cards, revolution?, eight_giri?) do
    base = [{:public, {:played, id, cards}}, {:public, :card_snap}]

    rev =
      if length(cards) >= 4,
        do: [{:public, {:revolution, revolution?}}, {:public, :call_gong}],
        else: []

    eight = if eight_giri?, do: [{:public, {:eight_giri, id}}], else: []
    base ++ rev ++ eight
  end

  defp finish_or_continue_play(state, id, empty?, eight_giri?, decisions, events) do
    remaining = active_seats(state)

    cond do
      length(remaining) <= 1 ->
        final_order = state.finished ++ remaining

        {%{state | phase: :hand_over, finished: final_order, decisions: decisions},
         events ++ [{:public, {:round_over, rank_titles(final_order)}}]}

      eight_giri? ->
        leader = if empty?, do: Turns.current(state.turns), else: id
        clear_pile(state, leader, :eight_giri, decisions, events)

      true ->
        advance_to_next(state, decisions, events)
    end
  end

  defp clear_pile(state, leader, reason, decisions, events) do
    active = active_seats(state)
    target = if leader in active, do: leader, else: hd(active)
    turns = Turns.focus(state.turns, target)
    zones = Zones.put(state.zones, :pile, :public, [])
    legal = legal_plays(Zones.items(zones, {:hand, target}), nil, state.revolution?)
    next_dec = Decisions.ask(decisions, target, :play_or_pass, options: legal, since: state.seq)

    cleared = %{
      cards: state.pile_top,
      by: state.last_player,
      reason: reason,
      next_leader: target
    }

    {%{
       state
       | zones: zones,
         turns: turns,
         pile_top: nil,
         just_cleared: cleared,
         passed: MapSet.new(),
         decisions: next_dec
     }, events ++ [{:public, :pile_cleared}, {:public, :trick_sweep}]}
  end

  defp advance_to_next(state, decisions, events) do
    turns = next_unpassed_turn(Turns.advance(state.turns), state.passed)
    next = Turns.current(turns)

    legal =
      legal_plays(Zones.items(state.zones, {:hand, next}), state.pile_top, state.revolution?)

    next_dec = Decisions.ask(decisions, next, :play_or_pass, options: legal, since: state.seq)
    {%{state | turns: turns, decisions: next_dec}, events}
  end

  defp next_unpassed_turn(turns, passed) do
    if MapSet.member?(passed, Turns.current(turns)),
      do: next_unpassed_turn(Turns.advance(turns), passed),
      else: turns
  end

  defp active_seats(state), do: Enum.reject(state.seats, &(&1 in state.finished))

  defp deal_round_robin(cards, seats) do
    count = length(seats)
    initial = Map.new(seats, &{&1, []})

    cards
    |> Enum.with_index()
    |> Enum.reduce(initial, fn {card, idx}, acc ->
      seat = Enum.at(seats, rem(idx, count))
      Map.update!(acc, seat, &[card | &1])
    end)
  end

  defp rank_titles([]), do: %{}

  defp rank_titles(order) do
    count = length(order)

    order
    |> Enum.with_index()
    |> Map.new(fn {seat, idx} -> {seat, title_for(idx, count)} end)
  end

  defp title_for(0, _count), do: :daifugo
  defp title_for(idx, count) when idx == count - 1, do: :daihinmin
  defp title_for(1, count) when count >= 4, do: :fugo
  defp title_for(idx, count) when count >= 4 and idx == count - 2, do: :hinmin
  defp title_for(_idx, _count), do: :heimin
end
