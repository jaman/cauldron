defmodule ParlorTabletop.Games.Poker do
  @moduledoc """
  No-Limit Texas Hold'em Poker for 2–6 seats on a standard 52-card deck.

  Tracks per-seat integer chip stacks across hands with configurable starting stacks,
  blinds, and optional rebuys. Supports heads-up and multi-way blind posting,
  pre-flop/flop/turn/river betting rounds (`:fold`, `:check`, `:call`, `{:bet, amount}`,
  `{:raise_to, amount}`, `:all_in`), automatic all-in runouts, exact 7-card best-5
  evaluation, multi-way side pots, and split-pot odd-chip rules.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}
  alias ParlorTabletop.Games.Poker.HandRank

  @default_starting_chips 1_000
  @default_small_blind 10

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :poker,
      name: "Texas Hold'em",
      tagline: "No-Limit Texas Hold'em with chip stacks, blinds, side pots & showdown",
      seats: 2..6,
      genre: :card,
      tags: [:cards, :poker, :chips],
      theme: :emerald_felt,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 2, label: "2 Players"},
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"},
            %{value: 5, label: "5 Players"},
            %{value: 6, label: "6 Players"}
          ],
          default: 4
        },
        %{
          key: :starting_chips,
          label: "Starting Stack",
          choices: [
            %{value: 500, label: "$500"},
            %{value: 1_000, label: "$1,000"},
            %{value: 2_500, label: "$2,500"},
            %{value: 5_000, label: "$5,000"}
          ],
          default: @default_starting_chips
        },
        %{
          key: :small_blind,
          label: "Blinds (SB / BB)",
          choices: [
            %{value: 5, label: "$5 / $10"},
            %{value: 10, label: "$10 / $20"},
            %{value: 25, label: "$25 / $50"},
            %{value: 50, label: "$50 / $100"}
          ],
          default: @default_small_blind
        },
        %{
          key: :allow_rebuy?,
          label: "Rebuys",
          choices: [
            %{value: true, label: "Allowed"},
            %{value: false, label: "Freezeout"}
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
       starting_chips: Map.get(game_options, :starting_chips, @default_starting_chips),
       small_blind: Map.get(game_options, :small_blind, @default_small_blind),
       allow_rebuy?: Map.get(game_options, :allow_rebuy?, true)
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(_view, delay_ms), do: max(delay_ms, 950)

  @impl Cauldron.Parlor.Game
  def bot_answer(view, %{kind: :act}) do
    hole = seat_hand_from_view(view)
    community = Map.get(view, :community, [])
    meta = Map.get(view, :action_meta, %{})
    strength = estimate_strength(hole, community)
    choose_bot_action(strength, meta, view)
  end

  def bot_answer(_view, _decision), do: :check

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 4)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})

    starting_chips =
      positive_int(
        Keyword.get(opts, :starting_chips, @default_starting_chips),
        @default_starting_chips
      )

    small_blind =
      positive_int(Keyword.get(opts, :small_blind, @default_small_blind), @default_small_blind)

    allow_rebuy? = Keyword.get(opts, :allow_rebuy?, true)
    rng = Rng.new(Keyword.get(opts, :seed, 1))

    base = %{
      seats: seats,
      rng: rng,
      deck: [],
      zones: Zones.new(),
      starting_chips: starting_chips,
      small_blind: small_blind,
      big_blind: small_blind * 2,
      allow_rebuy?: allow_rebuy?,
      chips: Map.new(seats, &{&1, starting_chips}),
      rebuys: Map.new(seats, &{&1, 0}),
      hand_number: 0,
      dealer_seat: nil,
      sb_seat: nil,
      bb_seat: nil,
      phase: :playing,
      street: :preflop,
      community: [],
      pot: 0,
      street_bets: %{},
      total_bets: %{},
      current_bet: 0,
      min_raise: small_blind * 2,
      hand_seats: [],
      folded: MapSet.new(),
      all_in: MapSet.new(),
      acted: MapSet.new(),
      turn: nil,
      last_action: nil,
      seat_actions: %{},
      showdown: nil,
      winner: nil,
      decisions: Decisions.new(),
      seq: 0
    }

    start_hand(base)
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :hand_over} = state, {:decide, _id, :next_hand}) do
    start_next_or_finish(state)
  end

  def handle_event(
        %{phase: :hand_over, allow_rebuy?: true} = state,
        {:decide, {:seat, _} = id, :rebuy}
      ) do
    if Map.get(state.chips, id, 0) == 0 do
      chips = Map.put(state.chips, id, state.starting_chips)
      rebuys = Map.update(state.rebuys, id, 1, &(&1 + 1))
      next = %{state | chips: chips, rebuys: rebuys, seq: state.seq + 1}
      {next, [{:public, {:rebuy, id, state.starting_chips}}]}
    else
      {state, [{:private, id, {:rejected, :already_funded}}]}
    end
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, action, decisions} -> apply_action(%{state | decisions: decisions}, id, action)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table), do: build_view(state, :table, nil)
  def view(state, {:seat, _n} = id), do: build_view(state, :seat, id)
  def view(state, _other), do: build_view(state, :table, nil)

  @doc "Computes side pots and payouts from total seat contributions and non-folded seat evaluations."
  @spec settle_pots(map(), MapSet.t(), map(), [term()], term()) ::
          {map(), [%{amount: pos_integer(), winners: [term()]}]}
  def settle_pots(total_bets, folded, evaluations, hand_seats, dealer_seat) do
    levels =
      total_bets
      |> Map.values()
      |> Enum.filter(&(&1 > 0))
      |> Enum.uniq()
      |> Enum.sort()

    {pots, _prev} =
      Enum.map_reduce(levels, 0, fn level, prev ->
        slice = level - prev
        contributors = Enum.filter(hand_seats, &(Map.get(total_bets, &1, 0) >= level))
        eligible = Enum.reject(contributors, &MapSet.member?(folded, &1))
        {%{amount: slice * length(contributors), eligible: eligible}, level}
      end)

    pots
    |> Enum.filter(&(&1.amount > 0))
    |> Enum.reduce({%{}, []}, fn pot, {payouts, summary} ->
      winners = pot_winners(pot.eligible, evaluations)
      ordered = order_clockwise_from_left_of(winners, hand_seats, dealer_seat)
      distributed = split_chips(pot.amount, ordered)
      next_payouts = Map.merge(payouts, distributed, fn _k, a, b -> a + b end)
      {next_payouts, summary ++ [%{amount: pot.amount, winners: ordered}]}
    end)
  end

  defp start_next_or_finish(state) do
    funded = funded_seats(state)
    resolve_next_hand(state, funded, length(funded) >= 2, state.allow_rebuy?)
  end

  defp resolve_next_hand(state, _funded, true, _allow_rebuy?) do
    next = start_hand(state)
    {next, [{:public, {:hand_started, next.hand_number}}]}
  end

  defp resolve_next_hand(state, _funded, false, true) do
    started = state |> auto_rebuy_busted_for_next_hand() |> start_hand()
    {started, [{:public, {:hand_started, started.hand_number}}]}
  end

  defp resolve_next_hand(state, funded, false, false) do
    winner = List.first(funded)
    {%{state | phase: :game_over, winner: winner, decisions: Decisions.new()}, []}
  end

  defp auto_rebuy_busted_for_next_hand(state) do
    {chips, rebuys} =
      Enum.reduce(state.seats, {state.chips, state.rebuys}, fn seat, {c_acc, r_acc} ->
        if Map.get(c_acc, seat, 0) == 0 do
          {Map.put(c_acc, seat, state.starting_chips), Map.update(r_acc, seat, 1, &(&1 + 1))}
        else
          {c_acc, r_acc}
        end
      end)

    %{state | chips: chips, rebuys: rebuys}
  end

  defp start_hand(state) do
    hand_seats = funded_seats(state)
    dealer_seat = next_dealer(state.dealer_seat, hand_seats)
    {sb_seat, bb_seat, first_actor} = blind_and_first_positions(hand_seats, dealer_seat)
    {shuffled, rng} = Deck.shuffle(Deck.standard(), state.rng)
    {hands, deck} = deal_hole_cards(shuffled, hand_seats)

    zones =
      Enum.reduce(state.seats, Zones.new(), fn seat, acc ->
        Zones.put(acc, {:hand, seat}, {:owner, seat}, Map.get(hands, seat, []))
      end)

    base = %{
      state
      | rng: rng,
        deck: deck,
        zones: zones,
        hand_number: state.hand_number + 1,
        dealer_seat: dealer_seat,
        sb_seat: sb_seat,
        bb_seat: bb_seat,
        phase: :playing,
        street: :preflop,
        community: [],
        pot: 0,
        street_bets: Map.new(state.seats, &{&1, 0}),
        total_bets: Map.new(state.seats, &{&1, 0}),
        current_bet: 0,
        min_raise: state.big_blind,
        hand_seats: hand_seats,
        folded: MapSet.new(),
        all_in: MapSet.new(),
        acted: MapSet.new(),
        turn: nil,
        last_action: nil,
        seat_actions: %{},
        showdown: nil,
        winner: nil,
        decisions: Decisions.new(),
        seq: state.seq + 1
    }

    base
    |> post_blind(sb_seat, state.small_blind, :small_blind)
    |> post_blind(bb_seat, state.big_blind, :big_blind)
    |> begin_preflop_action(first_actor)
  end

  defp post_blind(state, seat, blind_amount, action_tag) do
    available = Map.fetch!(state.chips, seat)
    posted = min(available, blind_amount)
    new_chips = Map.put(state.chips, seat, available - posted)
    new_street_bet = Map.get(state.street_bets, seat, 0) + posted
    new_street_bets = Map.put(state.street_bets, seat, new_street_bet)
    new_total_bets = Map.update(state.total_bets, seat, posted, &(&1 + posted))
    all_in = if available - posted == 0, do: MapSet.put(state.all_in, seat), else: state.all_in

    %{
      state
      | chips: new_chips,
        pot: state.pot + posted,
        street_bets: new_street_bets,
        total_bets: new_total_bets,
        current_bet: max(state.current_bet, new_street_bet),
        all_in: all_in,
        seat_actions: Map.put(state.seat_actions, seat, %{action: action_tag, amount: posted})
    }
  end

  defp begin_preflop_action(state, first_actor) do
    if can_continue_betting?(state) do
      actor = next_actionable_seat(state, first_actor, true)
      prompt_seat(state, actor)
    else
      runout_to_showdown(state)
    end
  end

  defp apply_action(state, seat, :fold) do
    next = %{
      state
      | folded: MapSet.put(state.folded, seat),
        acted: MapSet.put(state.acted, seat),
        last_action: %{seat: seat, action: :fold, amount: 0},
        seat_actions: Map.put(state.seat_actions, seat, %{action: :fold, amount: 0}),
        seq: state.seq + 1
    }

    advance_after_action(next, seat, {:folded, seat})
  end

  defp apply_action(state, seat, :check) do
    if to_call(state, seat) == 0 do
      next = %{
        state
        | acted: MapSet.put(state.acted, seat),
          last_action: %{seat: seat, action: :check, amount: 0},
          seat_actions: Map.put(state.seat_actions, seat, %{action: :check, amount: 0}),
          seq: state.seq + 1
      }

      advance_after_action(next, seat, {:checked, seat})
    else
      reject_and_reprompt(state, seat, :cannot_check)
    end
  end

  defp apply_action(state, seat, :call) do
    due = to_call(state, seat)
    available = Map.fetch!(state.chips, seat)
    paid = min(due, available)
    action_tag = call_action_tag(paid, available)

    next =
      state
      |> commit_chips(seat, paid)
      |> Map.put(:acted, MapSet.put(state.acted, seat))
      |> Map.put(:last_action, %{seat: seat, action: action_tag, amount: paid})
      |> put_in([:seat_actions, seat], %{action: action_tag, amount: paid})
      |> Map.put(:seq, state.seq + 1)

    advance_after_action(next, seat, {action_tag, seat, paid})
  end

  defp apply_action(state, seat, :all_in) do
    available = Map.fetch!(state.chips, seat)
    target_total = Map.get(state.street_bets, seat, 0) + available
    apply_wager_to(state, seat, target_total, true)
  end

  defp apply_action(state, seat, {:bet, amount}) when is_integer(amount) and amount > 0 do
    if state.current_bet == 0 do
      apply_wager_to(state, seat, amount, false)
    else
      reject_and_reprompt(state, seat, :use_raise_to)
    end
  end

  defp apply_action(state, seat, {:raise_to, target}) when is_integer(target) and target > 0 do
    apply_wager_to(state, seat, target, false)
  end

  defp apply_action(state, seat, _invalid), do: reject_and_reprompt(state, seat, :invalid_action)

  defp apply_wager_to(state, seat, target, all_in_intent?) do
    already = Map.get(state.street_bets, seat, 0)
    available = Map.fetch!(state.chips, seat)
    max_total = already + available
    min_total = min_raise_target(state)

    case validate_wager(
           available,
           target,
           state.current_bet,
           min_total,
           max_total,
           all_in_intent?
         ) do
      :ok -> commit_wager(state, seat, target, already, max_total)
      {:error, reason} -> reject_and_reprompt(state, seat, reason)
    end
  end

  defp validate_wager(0, _target, _cur, _min, _max, _all_in?), do: {:error, :no_chips}

  defp validate_wager(_avail, target, _cur, _min, max_total, _all_in?) when target > max_total,
    do: {:error, :insufficient_chips}

  defp validate_wager(_avail, target, _cur, min_total, max_total, false)
       when target < min_total and target < max_total,
       do: {:error, :below_min_raise}

  defp validate_wager(_avail, target, current_bet, _min, max_total, _all_in?)
       when target <= current_bet and target < max_total,
       do: {:error, :not_a_raise}

  defp validate_wager(_avail, _target, _cur, _min, _max, _all_in?), do: :ok

  defp commit_wager(state, seat, target, already, max_total) do
    added = target - already
    prev_bet = state.current_bet
    is_full_raise? = target >= prev_bet + state.min_raise

    next_min_raise =
      if is_full_raise?, do: max(state.min_raise, target - prev_bet), else: state.min_raise

    next_current = max(prev_bet, target)

    next_acted =
      if target > prev_bet do
        MapSet.new([seat])
      else
        MapSet.put(state.acted, seat)
      end

    action_tag = wager_action_tag(prev_bet, target, max_total)

    next =
      state
      |> commit_chips(seat, added)
      |> Map.merge(%{
        current_bet: next_current,
        min_raise: next_min_raise,
        acted: next_acted,
        last_action: %{seat: seat, action: action_tag, amount: target},
        seq: state.seq + 1
      })
      |> put_in([:seat_actions, seat], %{action: action_tag, amount: target})

    advance_after_action(next, seat, {action_tag, seat, target})
  end

  defp commit_chips(state, seat, added) do
    remaining = Map.fetch!(state.chips, seat) - added
    all_in = if remaining == 0, do: MapSet.put(state.all_in, seat), else: state.all_in

    %{
      state
      | chips: Map.put(state.chips, seat, remaining),
        pot: state.pot + added,
        street_bets: Map.update(state.street_bets, seat, added, &(&1 + added)),
        total_bets: Map.update(state.total_bets, seat, added, &(&1 + added)),
        all_in: all_in
    }
  end

  defp advance_after_action(state, seat, event) do
    case non_folded_seats(state) do
      [lone_winner] ->
        {finish_by_fold(state, lone_winner),
         [{:public, event}, {:public, {:won_by_fold, lone_winner}}]}

      _multiple ->
        advance_multi_contender(state, seat, event, betting_round_complete?(state))
    end
  end

  defp advance_multi_contender(state, _seat, event, true),
    do: {advance_street(state), [{:public, event}]}

  defp advance_multi_contender(state, seat, event, false) do
    next_seat = next_actionable_seat(state, seat, false)
    {prompt_seat(state, next_seat), [{:public, event}]}
  end

  defp finish_by_fold(state, winner) do
    chips = Map.update!(state.chips, winner, &(&1 + state.pot))

    showdown = %{
      winners: [winner],
      pots: [%{amount: state.pot, winners: [winner]}],
      hands: %{},
      revealed: %{},
      won_by_fold?: true
    }

    finalize_hand(%{state | chips: chips, showdown: showdown})
  end

  defp advance_street(%{street: :river} = state), do: resolve_showdown(state)

  defp advance_street(state) do
    {next_street, draw_count} = next_street_spec(state.street)
    {dealt, deck} = Enum.split(state.deck, draw_count)

    next = %{
      state
      | street: next_street,
        deck: deck,
        community: state.community ++ dealt,
        street_bets: Map.new(state.seats, &{&1, 0}),
        current_bet: 0,
        min_raise: state.big_blind,
        acted: MapSet.new(),
        seat_actions: %{},
        seq: state.seq + 1
    }

    if can_continue_betting?(next) do
      first = first_postflop_seat(next)
      prompt_seat(next, first)
    else
      runout_to_showdown(next)
    end
  end

  defp runout_to_showdown(state) do
    needed = max(0, 5 - length(state.community))
    {dealt, deck} = Enum.split(state.deck, needed)

    resolve_showdown(%{
      state
      | deck: deck,
        community: state.community ++ dealt,
        street: :showdown
    })
  end

  defp resolve_showdown(state) do
    contenders = non_folded_seats(state)

    revealed =
      Map.new(contenders, fn seat ->
        {seat, Zones.items(state.zones, {:hand, seat})}
      end)

    evaluations =
      Map.new(contenders, fn seat ->
        cards = Map.fetch!(revealed, seat) ++ state.community
        {seat, HandRank.evaluate(cards)}
      end)

    {payouts, pot_summary} =
      settle_pots(
        state.total_bets,
        state.folded,
        evaluations,
        state.hand_seats,
        state.dealer_seat
      )

    chips =
      Enum.reduce(payouts, state.chips, fn {seat, won}, acc ->
        Map.update!(acc, seat, &(&1 + won))
      end)

    winners =
      pot_summary
      |> Enum.flat_map(& &1.winners)
      |> Enum.uniq()

    hands_summary =
      Map.new(evaluations, fn {seat, eval} ->
        {seat, %{label: eval.label, category: eval.category, best_five: eval.best_five}}
      end)

    showdown = %{
      winners: winners,
      pots: pot_summary,
      hands: hands_summary,
      revealed: revealed,
      won_by_fold?: false
    }

    finalize_hand(%{state | street: :showdown, chips: chips, showdown: showdown})
  end

  defp finalize_hand(state) do
    funded = funded_seats(state)
    freezeout_over? = not state.allow_rebuy? and length(funded) <= 1

    %{
      state
      | phase: if(freezeout_over?, do: :game_over, else: :hand_over),
        winner: if(freezeout_over?, do: List.first(funded), else: nil),
        turn: nil,
        decisions: Decisions.new(),
        seq: state.seq + 1
    }
  end

  defp prompt_seat(state, seat) do
    decisions = Decisions.ask(Decisions.new(), seat, :act, since: state.seq)
    %{state | turn: seat, decisions: decisions}
  end

  defp reject_and_reprompt(state, seat, reason) do
    reprompted = prompt_seat(%{state | seq: state.seq + 1}, seat)
    {reprompted, [{:private, seat, {:rejected, reason}}]}
  end

  defp build_view(state, role, viewer_seat) do
    base = %{
      game: :poker,
      phase: state.phase,
      street: state.street,
      hand_number: state.hand_number,
      turn: state.turn,
      seats: state.seats,
      hand_seats: state.hand_seats,
      dealer_seat: state.dealer_seat,
      sb_seat: state.sb_seat,
      bb_seat: state.bb_seat,
      starting_chips: state.starting_chips,
      small_blind: state.small_blind,
      big_blind: state.big_blind,
      allow_rebuy?: state.allow_rebuy?,
      chips: state.chips,
      scores: state.chips,
      rebuys: state.rebuys,
      pot: state.pot,
      current_bet: state.current_bet,
      min_raise: state.min_raise,
      street_bets: state.street_bets,
      total_bets: state.total_bets,
      community: state.community,
      folded: MapSet.to_list(state.folded),
      all_in: MapSet.to_list(state.all_in),
      last_action: state.last_action,
      seat_actions: state.seat_actions,
      showdown: state.showdown,
      winner: state.winner,
      can_continue: state.phase == :hand_over,
      zones: Zones.project(state.zones, role, viewer_seat || :table)
    }

    attach_seat_fields(base, state, viewer_seat)
  end

  defp attach_seat_fields(view, _state, nil), do: view

  defp attach_seat_fields(view, state, seat) do
    hole = Zones.items(state.zones, {:hand, seat})
    hand_hint = if hole != [], do: HandRank.describe(hole ++ state.community), else: ""
    action_meta = if state.turn == seat, do: action_meta_for(state, seat), else: nil

    Map.merge(view, %{
      seat: seat,
      decision: Decisions.for_player(state.decisions, seat),
      hand_hint: hand_hint,
      action_meta: action_meta,
      can_rebuy?:
        state.phase == :hand_over and state.allow_rebuy? and Map.get(state.chips, seat, 0) == 0
    })
  end

  defp action_meta_for(state, seat) do
    available = Map.get(state.chips, seat, 0)
    already = Map.get(state.street_bets, seat, 0)
    due = to_call(state, seat)
    max_total = already + available
    min_target = min(max_total, min_raise_target(state))

    %{
      to_call: min(due, available),
      can_check?: due == 0,
      can_raise?: max_total > state.current_bet and available > due,
      current_bet: state.current_bet,
      street_bet: already,
      min_raise_to: min_target,
      max_raise_to: max_total,
      chips: available,
      pot: state.pot,
      big_blind: state.big_blind
    }
  end

  defp min_raise_target(%{current_bet: 0, big_blind: bb}), do: bb
  defp min_raise_target(%{current_bet: cur, min_raise: mr}), do: cur + mr

  defp to_call(state, seat),
    do: max(0, state.current_bet - Map.get(state.street_bets, seat, 0))

  defp call_action_tag(0, _available), do: :check
  defp call_action_tag(paid, available) when paid >= available, do: :all_in
  defp call_action_tag(_paid, _available), do: :call

  defp wager_action_tag(_prev_bet, target, max_total) when target >= max_total, do: :all_in
  defp wager_action_tag(0, _target, _max_total), do: :bet
  defp wager_action_tag(_prev_bet, _target, _max_total), do: :raise

  defp next_street_spec(:preflop), do: {:flop, 3}
  defp next_street_spec(:flop), do: {:turn, 1}
  defp next_street_spec(:turn), do: {:river, 1}

  defp funded_seats(state), do: Enum.filter(state.seats, &(Map.get(state.chips, &1, 0) > 0))

  defp non_folded_seats(state),
    do: Enum.reject(state.hand_seats, &MapSet.member?(state.folded, &1))

  defp actionable_seats(state) do
    Enum.reject(state.hand_seats, fn seat ->
      MapSet.member?(state.folded, seat) or MapSet.member?(state.all_in, seat)
    end)
  end

  defp can_continue_betting?(state), do: length(actionable_seats(state)) >= 2

  defp betting_round_complete?(state) do
    Enum.all?(actionable_seats(state), fn seat ->
      MapSet.member?(state.acted, seat) and
        Map.get(state.street_bets, seat, 0) == state.current_bet
    end)
  end

  defp next_dealer(nil, [first | _]), do: first

  defp next_dealer(prev_dealer, hand_seats) do
    case Enum.find_index(hand_seats, &(&1 == prev_dealer)) do
      nil -> hd(hand_seats)
      idx -> Enum.at(hand_seats, rem(idx + 1, length(hand_seats)))
    end
  end

  defp blind_and_first_positions([s1, s2] = hand_seats, dealer_seat) do
    other = if dealer_seat == s1, do: s2, else: s1
    _ = hand_seats
    {dealer_seat, other, dealer_seat}
  end

  defp blind_and_first_positions(hand_seats, dealer_seat) do
    idx = Enum.find_index(hand_seats, &(&1 == dealer_seat)) || 0
    len = length(hand_seats)
    sb = Enum.at(hand_seats, rem(idx + 1, len))
    bb = Enum.at(hand_seats, rem(idx + 2, len))
    utg = Enum.at(hand_seats, rem(idx + 3, len))
    {sb, bb, utg}
  end

  defp first_postflop_seat(state) do
    next_actionable_seat(state, state.dealer_seat, false)
  end

  defp next_actionable_seat(state, from_seat, include_self?) do
    ring = rotate_from(state.hand_seats, from_seat, include_self?)

    Enum.find(ring, fn seat ->
      not MapSet.member?(state.folded, seat) and not MapSet.member?(state.all_in, seat)
    end)
  end

  defp rotate_from(seats, from_seat, include_self?) do
    idx = Enum.find_index(seats, &(&1 == from_seat)) || 0
    {before, after_inc} = Enum.split(seats, idx)
    ordered = after_inc ++ before
    if include_self?, do: ordered, else: tl(ordered) ++ [hd(ordered)]
  end

  defp deal_hole_cards(deck, hand_seats) do
    {first_round, rest1} = deal_one_each(deck, hand_seats, %{})
    deal_one_each(rest1, hand_seats, first_round)
  end

  defp deal_one_each(deck, seats, acc) do
    Enum.reduce(seats, {acc, deck}, fn seat, {hands, [card | tail]} ->
      {Map.update(hands, seat, [card], &(&1 ++ [card])), tail}
    end)
  end

  defp pot_winners([], _evaluations), do: []

  defp pot_winners(eligible, evaluations) do
    best_score =
      eligible
      |> Enum.map(&Map.fetch!(evaluations, &1).score)
      |> Enum.max()

    Enum.filter(eligible, &(Map.fetch!(evaluations, &1).score == best_score))
  end

  defp order_clockwise_from_left_of(winners, hand_seats, dealer_seat) do
    ring = rotate_from(hand_seats, dealer_seat, false)
    winner_set = MapSet.new(winners)
    Enum.filter(ring, &MapSet.member?(winner_set, &1))
  end

  defp split_chips(_amount, []), do: %{}

  defp split_chips(amount, ordered_winners) do
    count = length(ordered_winners)
    base = div(amount, count)
    remainder = rem(amount, count)

    ordered_winners
    |> Enum.with_index()
    |> Map.new(fn {seat, idx} ->
      extra = if idx < remainder, do: 1, else: 0
      {seat, base + extra}
    end)
  end

  defp seat_hand_from_view(%{seat: seat, zones: zones}) do
    case Map.get(zones, {:hand, seat}) do
      %{visible: true, items: items} -> items
      _other -> []
    end
  end

  defp seat_hand_from_view(_view), do: []

  defp estimate_strength(hole, community) when length(hole) == 2 and length(community) >= 3 do
    eval = HandRank.evaluate(hole ++ community)
    category_strength(eval.category, eval.score)
  end

  defp estimate_strength(hole, _community), do: HandRank.preflop_strength(hole)

  defp category_strength(0, _score), do: 22
  defp category_strength(1, {1, [pair | _]}), do: 42 + min(20, pair)
  defp category_strength(2, _score), do: 72
  defp category_strength(3, _score), do: 82
  defp category_strength(4, _score), do: 88
  defp category_strength(5, _score), do: 92
  defp category_strength(6, _score), do: 96
  defp category_strength(_high, _score), do: 99

  defp choose_bot_action(strength, meta, view) do
    to_call = Map.get(meta, :to_call, 0)
    can_check? = Map.get(meta, :can_check?, to_call == 0)
    can_raise? = Map.get(meta, :can_raise?, false)
    pot = max(1, Map.get(meta, :pot, 1))
    jitter = :erlang.phash2({view[:hand_number], view[:street], view[:seat], pot}, 17) - 8
    score = strength + jitter
    pick_bot_move(can_check?, can_raise?, score, call_threshold(to_call, pot), meta)
  end

  defp pick_bot_move(true, true, score, _threshold, meta) when score >= 74,
    do: bot_bet_or_raise(meta, score)

  defp pick_bot_move(true, _can_raise?, _score, _threshold, _meta), do: :check

  defp pick_bot_move(false, true, score, _threshold, meta) when score >= 82,
    do: bot_bet_or_raise(meta, score)

  defp pick_bot_move(false, _can_raise?, score, threshold, _meta) when score >= threshold,
    do: :call

  defp pick_bot_move(false, _can_raise?, _score, _threshold, _meta), do: :fold

  defp call_threshold(to_call, pot) do
    pct = div(to_call * 100, max(1, pot + to_call))
    24 + div(pct * 3, 4)
  end

  defp bot_bet_or_raise(meta, score) do
    min_to = Map.fetch!(meta, :min_raise_to)
    max_to = Map.fetch!(meta, :max_raise_to)
    pot = Map.get(meta, :pot, 0)
    current = Map.get(meta, :current_bet, 0)

    desired =
      if score >= 92,
        do: current + pot,
        else: current + max(div(pot, 2), Map.get(meta, :big_blind, 20))

    clamped = desired |> max(min_to) |> min(max_to)
    format_bot_wager(clamped, max_to, current)
  end

  defp format_bot_wager(clamped, max_to, _current) when clamped >= max_to, do: :all_in
  defp format_bot_wager(clamped, _max_to, 0), do: {:bet, clamped}
  defp format_bot_wager(clamped, _max_to, _current), do: {:raise_to, clamped}

  defp positive_int(value, _fallback) when is_integer(value) and value > 0, do: value
  defp positive_int(_value, fallback), do: fallback
end
