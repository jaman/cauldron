defmodule ParlorTabletop.Games.Dominoes do
  @moduledoc """
  2- to 4-player Double-Six Dominoes built on `Cauldron.Parlor`.

  Supports three classic living-room rulesets via Table Options:
    * **All-Fives (Muggins)** — open chain ends totaling a multiple of 5 score immediately,
      with end-of-hand opponent pips rounded to the nearest 5.
    * **Classic Draw** — draw from the boneyard when unable to match either open end;
      hand winner scores exact remaining opponent pips.
    * **Block** — no boneyard drawing; pass when blocked until a player dominoes or the
      board locks and lowest remaining pip count takes the hand.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}

  @hand_size 7

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :dominoes,
      name: "Dominoes",
      tagline: "28 ivory bones, 3D snaking chain, All-Fives, Draw & Block modes",
      seats: 2..4,
      genre: :tile,
      tags: [:tiles, :dominoes, :classic],
      theme: :warm_oak,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 2, label: "2 Players"},
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"}
          ],
          default: 2
        },
        %{
          key: :variant,
          label: "Ruleset",
          choices: [
            %{value: :all_fives, label: "All-Fives (Muggins)"},
            %{value: :draw, label: "Classic Draw"},
            %{value: :block, label: "Block"}
          ],
          default: :all_fives
        },
        %{
          key: :target_score,
          label: "Match Target",
          choices: [
            %{value: 50, label: "50 pts"},
            %{value: 100, label: "100 pts"},
            %{value: 150, label: "150 pts"}
          ],
          default: 100
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    count = Keyword.get(opts, :seat_count, 2)
    active_seats = Keyword.get(opts, :active_seats)
    game_options = Keyword.get(opts, :game_options, %{})
    variant = Map.get(game_options, :variant, :all_fives)
    target_score = Map.get(game_options, :target_score, 100)

    {__MODULE__,
     sources: [:input, :decisions],
     game_opts: [
       seed: seed,
       seat_count: count,
       active_seats: active_seats,
       variant: variant,
       target_score: target_score
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_answer(_view, %{options: [single]}), do: single

  def bot_answer(view, %{options: options}) do
    play_opts = Enum.filter(options, &(Map.get(&1, :op) == :play))
    choose_best_play(view, play_opts, options)
  end

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 2)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})
    variant = Keyword.get(opts, :variant, :all_fives)
    target_score = Keyword.get(opts, :target_score, 100)
    rng = Rng.new(Keyword.get(opts, :seed, 1))

    deal_hand(%{
      seats: seats,
      scores: Map.new(seats, &{&1, 0}),
      variant: variant,
      target_score: target_score,
      hand_number: 1,
      next_leader: nil,
      seq: 0,
      rng: rng
    })
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, move, decisions} -> apply_move(state, id, move, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :hand_over} = state, {:decide, _id, :next_hand}) do
    leader = state.last_hand_winner || hd(state.seats)

    next =
      deal_hand(%{
        seats: state.seats,
        scores: state.scores,
        variant: state.variant,
        target_score: state.target_score,
        hand_number: state.hand_number + 1,
        next_leader: leader,
        seq: state.seq,
        rng: state.rng
      })

    {next, [{:public, {:next_hand, next.hand_number}}]}
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :dominoes,
      phase: state.phase,
      variant: state.variant,
      target_score: state.target_score,
      hand_number: state.hand_number,
      can_continue: state.phase == :hand_over,
      seats: state.seats,
      turn: Turns.current(state.turns),
      chain: state.chain,
      left_end: chain_left_end(state.chain),
      right_end: chain_right_end(state.chain),
      open_sum: chain_open_sum(state.chain),
      boneyard_count: length(Zones.items(state.zones, :boneyard)),
      scores: state.scores,
      winner: state.winner,
      round_result: state.round_result,
      last_action: state.last_action,
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :dominoes,
      phase: state.phase,
      variant: state.variant,
      target_score: state.target_score,
      hand_number: state.hand_number,
      can_continue: state.phase == :hand_over,
      seat: id,
      seats: state.seats,
      turn: Turns.current(state.turns),
      chain: state.chain,
      left_end: chain_left_end(state.chain),
      right_end: chain_right_end(state.chain),
      open_sum: chain_open_sum(state.chain),
      boneyard_count: length(Zones.items(state.zones, :boneyard)),
      scores: state.scores,
      winner: state.winner,
      round_result: state.round_result,
      last_action: state.last_action,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  defp deal_hand(cfg) do
    {tiles, rng} = Deck.shuffle(Deck.dominoes(), cfg.rng)

    {zones, boneyard} =
      Enum.reduce(cfg.seats, {Zones.new(), tiles}, fn seat, {z, rest} ->
        {hand, rem_tiles} = Enum.split(rest, @hand_size)
        sorted = sort_hand(hand)
        {Zones.put(z, {:hand, seat}, {:owner, seat}, sorted), rem_tiles}
      end)

    zones = Zones.put(zones, :boneyard, :hidden, boneyard)
    {leader, forced_tile} = choose_opening_leader(cfg, zones)
    rotated = rotate_to(cfg.seats, leader)
    seq = cfg.seq + 1

    state = %{
      seats: cfg.seats,
      scores: cfg.scores,
      variant: cfg.variant,
      target_score: cfg.target_score,
      hand_number: cfg.hand_number,
      phase: :playing,
      zones: zones,
      chain: [],
      turns: Turns.new(rotated),
      decisions: Decisions.new(),
      consecutive_passes: 0,
      forced_opener: forced_tile,
      last_hand_winner: nil,
      winner: nil,
      round_result: nil,
      last_action: nil,
      seq: seq,
      rng: rng
    }

    prompt_current(state)
  end

  defp choose_opening_leader(%{hand_number: 1, seats: seats}, zones) do
    all =
      for seat <- seats, tile <- Zones.items(zones, {:hand, seat}) do
        {seat, tile}
      end

    case Enum.filter(all, fn {_seat, tile} -> tile.double? end) do
      [] ->
        {seat, _tile} = Enum.max_by(all, fn {_s, t} -> {t.pips, t.right} end)
        {seat, nil}

      doubles ->
        {seat, tile} = Enum.max_by(doubles, fn {_s, t} -> t.right end)
        {seat, tile}
    end
  end

  defp choose_opening_leader(%{next_leader: leader, seats: seats}, _zones) do
    valid = if leader in seats, do: leader, else: hd(seats)
    {valid, nil}
  end

  defp apply_move(state, seat, %{op: :play, tile: tile, side: side}, decisions) do
    hand = Zones.items(state.zones, {:hand, seat})
    remaining = Enum.reject(hand, &(&1.id == tile.id))
    zones = Zones.put(state.zones, {:hand, seat}, {:owner, seat}, remaining)
    seq = state.seq + 1
    chain = place_on_chain(state.chain, tile, side, seat, seq)
    fives_pts = all_fives_score(state.variant, chain)
    scores = Map.update!(state.scores, seat, &(&1 + fives_pts))

    last_action = %{
      kind: :play,
      seat: seat,
      tile: tile,
      side: side,
      scored: fives_pts,
      open_sum: chain_open_sum(chain),
      seq: seq
    }

    next = %{
      state
      | zones: zones,
        chain: chain,
        scores: scores,
        decisions: decisions,
        consecutive_passes: 0,
        forced_opener: nil,
        last_action: last_action,
        seq: seq
    }

    events = [{:public, {:domino_played, seat, tile.id, side, fives_pts}}]

    if remaining == [] do
      finish_domino(next, seat, events)
    else
      advanced = %{next | turns: Turns.advance(next.turns)}
      {prompt_current(advanced), events}
    end
  end

  defp apply_move(state, seat, %{op: :draw}, decisions) do
    case Zones.items(state.zones, :boneyard) do
      [drawn | rest] ->
        hand = sort_hand([drawn | Zones.items(state.zones, {:hand, seat})])

        zones =
          state.zones
          |> Zones.put({:hand, seat}, {:owner, seat}, hand)
          |> Zones.put(:boneyard, :hidden, rest)

        seq = state.seq + 1

        next = %{
          state
          | zones: zones,
            decisions: decisions,
            last_action: %{kind: :draw, seat: seat, remaining: length(rest), seq: seq},
            seq: seq
        }

        {prompt_current(next), [{:public, {:domino_drawn, seat, length(rest)}}]}

      [] ->
        apply_move(state, seat, %{op: :pass}, decisions)
    end
  end

  defp apply_move(state, seat, %{op: :pass}, decisions) do
    passes = state.consecutive_passes + 1
    seq = state.seq + 1

    next = %{
      state
      | decisions: decisions,
        consecutive_passes: passes,
        last_action: %{kind: :pass, seat: seat, seq: seq},
        seq: seq
    }

    events = [{:public, {:domino_passed, seat}}]

    if passes >= length(state.seats) do
      finish_blocked(next, events)
    else
      advanced = %{next | turns: Turns.advance(next.turns)}
      {prompt_current(advanced), events}
    end
  end

  defp finish_domino(state, winner, events) do
    hand_pips = hand_pip_totals(state)

    raw_pips =
      hand_pips
      |> Enum.reject(fn {s, _p} -> s == winner end)
      |> Enum.reduce(0, fn {_s, p}, acc -> acc + p end)

    pts = score_hand_pips(raw_pips, state.variant)
    scores = Map.update!(state.scores, winner, &(&1 + pts))

    round_result = %{
      kind: :domino,
      winner: winner,
      points: pts,
      raw_pips: raw_pips,
      hand_pips: hand_pips
    }

    finalize_hand(state, scores, winner, round_result, events)
  end

  defp finish_blocked(state, events) do
    hand_pips = hand_pip_totals(state)
    min_pips = hand_pips |> Map.values() |> Enum.min()
    leaders = Enum.filter(state.seats, &(hand_pips[&1] == min_pips))

    case leaders do
      [winner] ->
        raw_pips =
          hand_pips
          |> Enum.reject(fn {s, _p} -> s == winner end)
          |> Enum.reduce(0, fn {_s, p}, acc -> acc + p end)

        pts = score_hand_pips(raw_pips, state.variant)
        scores = Map.update!(state.scores, winner, &(&1 + pts))

        round_result = %{
          kind: :blocked,
          winner: winner,
          points: pts,
          raw_pips: raw_pips,
          hand_pips: hand_pips
        }

        finalize_hand(state, scores, winner, round_result, events)

      tied ->
        round_result = %{
          kind: :blocked_tie,
          winner: nil,
          tied: tied,
          points: 0,
          raw_pips: 0,
          hand_pips: hand_pips
        }

        finalize_hand(state, state.scores, nil, round_result, events)
    end
  end

  defp finalize_hand(state, scores, hand_winner, round_result, events) do
    zones = reveal_all_hands(state.zones, state.seats)
    {top_seat, top_score} = Enum.max_by(scores, fn {_s, p} -> p end)
    match_over? = top_score >= state.target_score
    phase = if match_over?, do: :game_over, else: :hand_over
    match_winner = if match_over?, do: top_seat, else: nil

    done = %{
      state
      | phase: phase,
        zones: zones,
        scores: scores,
        last_hand_winner: hand_winner,
        winner: match_winner,
        round_result: round_result,
        decisions: Decisions.new()
    }

    {done, events ++ [{:public, {:hand_over, round_result}}]}
  end

  defp reveal_all_hands(zones, seats) do
    Enum.reduce(seats, zones, fn seat, acc ->
      hand = Zones.items(acc, {:hand, seat})
      Zones.put(acc, {:hand, seat}, :public, hand)
    end)
  end

  defp prompt_current(state) do
    seat = Turns.current(state.turns)
    options = legal_options(state, seat)

    %{
      state
      | decisions:
          Decisions.ask(state.decisions, seat, :domino_turn, options: options, since: state.seq)
    }
  end

  defp legal_options(state, seat) do
    hand = Zones.items(state.zones, {:hand, seat})
    plays = legal_plays(state, hand)

    cond do
      plays != [] ->
        plays

      can_draw?(state) ->
        [%{op: :draw}]

      true ->
        [%{op: :pass}]
    end
  end

  defp legal_plays(%{chain: [], forced_opener: opener}, _hand) when is_map(opener) do
    [%{op: :play, tile: opener, side: :center}]
  end

  defp legal_plays(%{chain: []}, hand) do
    Enum.map(hand, &%{op: :play, tile: &1, side: :center})
  end

  defp legal_plays(%{chain: chain}, hand) do
    left_end = chain_left_end(chain)
    right_end = chain_right_end(chain)

    Enum.flat_map(hand, fn tile ->
      left_match =
        if matches_pip?(tile, left_end), do: [%{op: :play, tile: tile, side: :left}], else: []

      right_match =
        if matches_pip?(tile, right_end), do: [%{op: :play, tile: tile, side: :right}], else: []

      left_match ++ right_match
    end)
  end

  defp can_draw?(%{variant: :block}), do: false
  defp can_draw?(%{zones: zones}), do: Zones.items(zones, :boneyard) != []

  defp matches_pip?(%{left: a, right: b}, pip), do: a == pip or b == pip

  defp place_on_chain([], tile, _side, seat, seq) do
    [
      %{
        id: tile.id,
        a: tile.left,
        b: tile.right,
        double?: tile.double?,
        played_by: seat,
        seq: seq
      }
    ]
  end

  defp place_on_chain([first | _] = chain, tile, :left, seat, seq) do
    target = first.a
    {a, b} = if tile.right == target, do: {tile.left, tile.right}, else: {tile.right, tile.left}
    [%{id: tile.id, a: a, b: b, double?: tile.double?, played_by: seat, seq: seq} | chain]
  end

  defp place_on_chain(chain, tile, :right, seat, seq) do
    target = List.last(chain).b
    {a, b} = if tile.left == target, do: {tile.left, tile.right}, else: {tile.right, tile.left}
    chain ++ [%{id: tile.id, a: a, b: b, double?: tile.double?, played_by: seat, seq: seq}]
  end

  defp chain_left_end([]), do: nil
  defp chain_left_end([first | _]), do: first.a

  defp chain_right_end([]), do: nil
  defp chain_right_end(chain), do: List.last(chain).b

  defp chain_open_sum([]), do: 0
  defp chain_open_sum([only]), do: only.a + only.b

  defp chain_open_sum([first | rest]) do
    last = List.last(rest)
    left_val = if first.double?, do: first.a * 2, else: first.a
    right_val = if last.double?, do: last.b * 2, else: last.b
    left_val + right_val
  end

  defp all_fives_score(:all_fives, chain) do
    sum = chain_open_sum(chain)
    if sum > 0 and rem(sum, 5) == 0, do: sum, else: 0
  end

  defp all_fives_score(_variant, _chain), do: 0

  defp score_hand_pips(raw_pips, :all_fives), do: div(raw_pips + 2, 5) * 5
  defp score_hand_pips(raw_pips, _variant), do: raw_pips

  defp hand_pip_totals(state) do
    Map.new(state.seats, fn seat ->
      pips =
        state.zones
        |> Zones.items({:hand, seat})
        |> Enum.reduce(0, &(&1.pips + &2))

      {seat, pips}
    end)
  end

  defp choose_best_play(_view, [], [first | _]), do: first

  defp choose_best_play(view, play_opts, _all_opts) do
    variant = Map.get(view, :variant, :all_fives)
    chain = Map.get(view, :chain, [])

    Enum.max_by(play_opts, fn %{tile: tile, side: side} ->
      next_chain = place_on_chain(chain, tile, side, :bot, 0)
      fives = all_fives_score(variant, next_chain)
      double_bonus = if tile.double?, do: 1, else: 0
      {fives, double_bonus, tile.pips}
    end)
  end

  defp sort_hand(hand) do
    Enum.sort_by(hand, fn t -> {-t.pips, -t.right, -t.left} end)
  end

  defp rotate_to(seats, leader) do
    case Enum.find_index(seats, &(&1 == leader)) do
      nil -> seats
      0 -> seats
      idx -> Enum.slice(seats, idx..-1//1) ++ Enum.slice(seats, 0..(idx - 1)//1)
    end
  end
end
