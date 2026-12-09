defmodule ParlorTabletop.Games.Hearts do
  @moduledoc """
  4-player Hearts built on `Cauldron.Parlor`.

  Exercises simultaneous hidden `Cauldron.Decisions` (each seat chooses 3 cards to pass
  before play begins), 2-of-clubs opening lead, hearts-broken rules, Queen of Spades (13 pts),
  and Shoot the Moon scoring.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Tricks, Zones}

  @seats [{:seat, 1}, {:seat, 2}, {:seat, 3}, {:seat, 4}]
  @two_of_clubs %{suit: :clubs, rank: 2}
  @queen_of_spades %{suit: :spades, rank: :queen}

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :hearts,
      name: "Hearts",
      tagline: "Simultaneous passing, penalty avoidance, and moon shots",
      seats: 4,
      genre: :trump,
      tags: [:cards, :tricks],
      theme: :emerald_felt,
      options: [
        %{
          key: :pass_cards?,
          label: "Opening Pass",
          choices: [
            %{value: true, label: "Pass 3 Cards"},
            %{value: false, label: "No Pass"}
          ],
          default: true
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    game_options = Keyword.get(opts, :game_options, %{})
    pass_cards? = Map.get(game_options, :pass_cards?, true)
    {__MODULE__, sources: [:input, :decisions], game_opts: [seed: seed, pass_cards?: pass_cards?]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(%{just_finished_trick: trick}, delay_ms) when trick != nil,
    do: max(delay_ms, 1_400)

  def bot_pause_ms(_view, delay_ms), do: delay_ms

  @impl Cauldron.Parlor.Game
  def bot_answer(view, %{kind: :pass_three}) do
    view.zones[{:hand, view.seat}].items |> Enum.take(3)
  end

  def bot_answer(_view, %{kind: :play_card, options: [first | _]}), do: first

  @impl Cauldron.Game
  def init(opts) do
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    {cards, rng} = Deck.shuffle(Deck.standard(), rng)
    chunks = Enum.chunk_every(cards, 13)

    zones =
      @seats
      |> Enum.zip(chunks)
      |> Enum.reduce(Zones.new() |> Zones.put(:trick, :public, []), fn {seat, hand}, acc ->
        Zones.put(acc, {:hand, seat}, {:owner, seat}, hand)
      end)

    pass_cards? = Keyword.get(opts, :pass_cards?, true)

    {phase, turns, decisions} =
      if pass_cards? do
        decs =
          Enum.reduce(@seats, Decisions.new(), fn seat, acc ->
            hand = Zones.items(zones, {:hand, seat})

            Decisions.ask(acc, seat, :pass_three,
              options: fn chosen -> valid_pass?(chosen, hand) end,
              since: 1
            )
          end)

        {:passing, Turns.new(@seats), decs}
      else
        leader = find_two_of_clubs(zones)
        t = Turns.focus(Turns.new(@seats), leader)

        dec =
          Decisions.ask(Decisions.new(), leader, :play_card, options: [@two_of_clubs], since: 1)

        {:playing, t, dec}
      end

    %{
      phase: phase,
      zones: zones,
      turns: turns,
      decisions: decisions,
      passes: %{},
      trick_number: 0,
      tricks_won: Map.new(@seats, &{&1, 0}),
      trick: [],
      just_finished_trick: nil,
      captured: Map.new(@seats, &{&1, []}),
      hearts_broken?: false,
      scores: Map.new(@seats, &{&1, 0}),
      seq: 1,
      rng: rng
    }
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :passing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, three_cards, decisions} ->
        record_pass(state, id, three_cards, decisions)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, card, decisions} ->
        apply_play(state, id, card, decisions)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :hearts,
      phase: state.phase,
      turn: Turns.current(state.turns),
      trick: state.trick,
      just_finished_trick: state.just_finished_trick,
      tricks_won: state.tricks_won,
      hand_penalties:
        Map.new(state.captured, fn {seat, cards} -> {seat, penalty_points(cards)} end),
      hearts_broken?: state.hearts_broken?,
      scores: state.scores,
      passed_count: map_size(state.passes),
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :hearts,
      phase: state.phase,
      seat: id,
      turn: Turns.current(state.turns),
      trick: state.trick,
      just_finished_trick: state.just_finished_trick,
      tricks_won: state.tricks_won,
      hearts_broken?: state.hearts_broken?,
      scores: state.scores,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  defp valid_pass?(chosen, hand) when is_list(chosen) do
    length(chosen) == 3 and length(Enum.uniq(chosen)) == 3 and Enum.all?(chosen, &(&1 in hand))
  end

  defp valid_pass?(_chosen, _hand), do: false

  defp record_pass(state, id, cards, decisions) do
    passes = Map.put(state.passes, id, cards)

    if map_size(passes) == 4 do
      complete_passing(%{state | passes: passes}, decisions)
    else
      {%{state | passes: passes, decisions: decisions}, [{:private, id, :pass_locked}]}
    end
  end

  defp complete_passing(state, decisions) do
    zones =
      Enum.reduce(@seats, state.zones, fn {:seat, n} = from, acc ->
        to = {:seat, rem(n, 4) + 1}
        outgoing = Map.fetch!(state.passes, from)
        acc = Zones.update(acc, {:hand, from}, &(&1 -- outgoing))
        Zones.update(acc, {:hand, to}, &(&1 ++ outgoing))
      end)

    leader = find_two_of_clubs(zones)
    turns = Turns.focus(state.turns, leader)
    seq = state.seq + 1
    next_dec = Decisions.ask(decisions, leader, :play_card, options: [@two_of_clubs], since: seq)

    private_events =
      for {:seat, n} = from <- @seats do
        to = {:seat, rem(n, 4) + 1}
        {:private, to, {:received_pass, Map.fetch!(state.passes, from)}}
      end

    {%{state | phase: :playing, zones: zones, turns: turns, decisions: next_dec, seq: seq},
     [{:public, :passing_complete} | private_events]}
  end

  defp find_two_of_clubs(zones) do
    Enum.find(@seats, fn seat -> @two_of_clubs in Zones.items(zones, {:hand, seat}) end)
  end

  defp apply_play(state, id, card, decisions) do
    {:ok, zones} = Zones.move(state.zones, {:hand, id}, :trick, card)
    trick = state.trick ++ [{id, card}]
    broken? = state.hearts_broken? or card.suit == :hearts
    seq = state.seq + 1

    if length(trick) == 4 do
      finish_trick(
        %{state | zones: zones, trick: trick, hearts_broken?: broken?, seq: seq},
        decisions
      )
    else
      turns = Turns.advance(state.turns)
      next = Turns.current(turns)
      legal = legal_cards(Zones.items(zones, {:hand, next}), trick, broken?)
      next_dec = Decisions.ask(decisions, next, :play_card, options: legal, since: seq)

      {%{
         state
         | zones: zones,
           trick: trick,
           just_finished_trick: nil,
           hearts_broken?: broken?,
           turns: turns,
           decisions: next_dec,
           seq: seq
       }, [{:public, {:played, id, card}}, {:public, :card_snap}]}
    end
  end

  defp finish_trick(state, decisions) do
    {winner, _card} = Tricks.winner(state.trick)
    cards = Enum.map(state.trick, &elem(&1, 1))
    captured = Map.update!(state.captured, winner, &(&1 ++ cards))
    trick_num = state.trick_number + 1
    tricks_won = Map.update!(state.tricks_won, winner, &(&1 + 1))
    finished = %{book: trick_num, plays: state.trick, winner: winner}
    zones = Zones.put(state.zones, :trick, :public, [])
    turns = Turns.focus(state.turns, winner)
    remaining = Zones.items(zones, {:hand, winner})

    if remaining == [] do
      {scores, moon_shooter} = score_hand(captured)

      events =
        [{:public, {:trick_won, winner}}, {:public, {:hand_scored, scores}}] ++
          if(moon_shooter, do: [{:public, {:moon_shot, moon_shooter}}], else: [])

      {%{
         state
         | phase: :hand_over,
           zones: zones,
           captured: captured,
           trick_number: trick_num,
           tricks_won: tricks_won,
           just_finished_trick: finished,
           trick: [],
           scores: scores,
           decisions: decisions
       }, events}
    else
      legal = legal_cards(remaining, [], state.hearts_broken?)
      next_dec = Decisions.ask(decisions, winner, :play_card, options: legal, since: state.seq)

      {%{
         state
         | zones: zones,
           captured: captured,
           trick_number: trick_num,
           tricks_won: tricks_won,
           just_finished_trick: finished,
           trick: [],
           turns: turns,
           decisions: next_dec
       }, [{:public, {:trick_won, winner}}, {:public, :trick_sweep}]}
    end
  end

  defp legal_cards(hand, [], false) do
    non_hearts = Enum.reject(hand, &(&1.suit == :hearts))
    if non_hearts == [], do: hand, else: non_hearts
  end

  defp legal_cards(hand, trick, _broken?), do: Tricks.legal_plays(hand, trick, [])

  defp score_hand(captured) do
    raw = Map.new(captured, fn {seat, cards} -> {seat, penalty_points(cards)} end)

    case Enum.find(raw, fn {_seat, pts} -> pts == 26 end) do
      {shooter, 26} ->
        adjusted = Map.new(@seats, fn seat -> {seat, if(seat == shooter, do: 0, else: 26)} end)
        {adjusted, shooter}

      nil ->
        {raw, nil}
    end
  end

  defp penalty_points(cards) do
    Enum.reduce(cards, 0, fn
      @queen_of_spades, acc -> acc + 13
      %{suit: :hearts}, acc -> acc + 1
      _other, acc -> acc
    end)
  end
end
