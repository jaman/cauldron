defmodule ParlorTabletop.Games.Blackjack do
  @moduledoc """
  Casino Blackjack (21) for 1–6 players against a shared parlor dealer.

  Tracks integer chip stacks per seat across hands with configurable starting bankroll,
  minimum bet, and multi-deck shoe size. Supports simultaneous betting, natural 21
  (3:2 payout), Hit, Stand, Double Down, Pair Split, dealer stand-on-all-17s, automatic
  shoe reshuffling, rebuys, and basic-strategy AI bots.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng}
  alias Cauldron.Parlor.Tabletop.Deck

  @default_starting_chips 1_000
  @default_min_bet 25
  @default_decks 6
  @dealer_stand_total 17
  @blackjack_target 21
  @min_cut_cards 20
  @cut_cards_per_deck 13

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :blackjack,
      name: "Blackjack",
      tagline: "Casino 21 with chip stacks, 3:2 naturals, double down & pair splits",
      seats: 1..6,
      genre: :card,
      tags: [:cards, :casino, :chips],
      theme: :emerald_felt,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 1, label: "1 Player"},
            %{value: 2, label: "2 Players"},
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"},
            %{value: 5, label: "5 Players"},
            %{value: 6, label: "6 Players"}
          ],
          default: 2
        },
        %{
          key: :starting_chips,
          label: "Starting Bankroll",
          choices: [
            %{value: 500, label: "$500"},
            %{value: 1_000, label: "$1,000"},
            %{value: 2_500, label: "$2,500"},
            %{value: 5_000, label: "$5,000"}
          ],
          default: @default_starting_chips
        },
        %{
          key: :min_bet,
          label: "Table Minimum",
          choices: [
            %{value: 10, label: "$10"},
            %{value: 25, label: "$25"},
            %{value: 50, label: "$50"},
            %{value: 100, label: "$100"}
          ],
          default: @default_min_bet
        },
        %{
          key: :decks,
          label: "Shoe Size",
          choices: [
            %{value: 1, label: "1 Deck (52)"},
            %{value: 2, label: "2 Decks (104)"},
            %{value: 4, label: "4 Decks (208)"},
            %{value: 6, label: "6 Decks (312)"},
            %{value: 8, label: "8 Decks (416)"}
          ],
          default: @default_decks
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

    {__MODULE__,
     sources: [:input, :decisions],
     game_opts: [
       seed: seed,
       seat_count: count,
       active_seats: active_seats,
       starting_chips: Map.get(game_options, :starting_chips, @default_starting_chips),
       min_bet: Map.get(game_options, :min_bet, @default_min_bet),
       decks: Map.get(game_options, :decks, @default_decks)
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(_view, delay_ms), do: max(delay_ms, 850)

  @impl Cauldron.Parlor.Game
  def bot_answer(view, %{kind: :place_bet}) do
    chips = Map.get(view.chips, view.seat, 0)
    min_bet = Map.get(view, :min_bet, @default_min_bet)
    starting = Map.get(view, :starting_chips, @default_starting_chips)
    desired = if chips >= starting + min_bet * 4, do: min_bet * 2, else: min_bet
    {:bet, min(chips, desired)}
  end

  def bot_answer(view, %{kind: :play_hand}) do
    seat_hands = Map.get(view.hands, view.seat, [])
    hand = Enum.at(seat_hands, view.active_hand_index || 0)
    upcard = List.first(view.dealer_cards || [])
    legal = Map.get(view, :legal_actions, [:stand])
    basic_strategy(hand, upcard, legal)
  end

  def bot_answer(_view, _decision), do: :stand

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 2)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})

    starting_chips =
      positive_int(
        Keyword.get(opts, :starting_chips, @default_starting_chips),
        @default_starting_chips
      )

    min_bet = positive_int(Keyword.get(opts, :min_bet, @default_min_bet), @default_min_bet)
    decks = positive_int(Keyword.get(opts, :decks, @default_decks), @default_decks)
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    {shoe, rng} = fresh_shoe(decks, rng)

    base = %{
      seats: seats,
      rng: rng,
      decks: decks,
      shoe: shoe,
      discard_pile: [],
      shoe_number: 1,
      just_reshuffled?: false,
      starting_chips: starting_chips,
      min_bet: min_bet,
      chips: Map.new(seats, &{&1, starting_chips}),
      rebuys: Map.new(seats, &{&1, 0}),
      ledger: Map.new(seats, &{&1, initial_ledger(starting_chips)}),
      last_bets: Map.new(seats, &{&1, min(min_bet, starting_chips)}),
      bets: %{},
      hands: Map.new(seats, &{&1, []}),
      dealer_cards: [],
      dealer_hole_hidden?: true,
      hand_number: 0,
      phase: :betting,
      turn: nil,
      active_hand_index: 0,
      decisions: Decisions.new(),
      seq: 0
    }

    open_betting(base)
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :hand_over} = state, {:decide, _id, :next_hand}) do
    next =
      state
      |> maybe_auto_rebuy_if_all_busted()
      |> open_betting()

    {next, [{:public, {:betting_opened, next.hand_number}}]}
  end

  def handle_event(%{phase: phase} = state, {:decide, {:seat, _} = id, :rebuy})
      when phase in [:betting, :hand_over] do
    if can_rebuy_seat?(state, id) do
      updated = apply_rebuy(state, id)

      final =
        if phase == :betting do
          %{
            updated
            | decisions: Decisions.ask(updated.decisions, id, :place_bet, since: updated.seq)
          }
        else
          updated
        end

      {final, [{:public, {:rebuy, id, state.starting_chips}}]}
    else
      {state, [{:private, id, {:rejected, :already_funded}}]}
    end
  end

  def handle_event(%{phase: :betting} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, {:bet, amount}, decisions} when is_integer(amount) ->
        apply_bet(%{state | decisions: decisions}, id, amount)

      {:ok, _other, _decisions} ->
        reject_bet(state, id, :invalid_bet)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, action, decisions} ->
        apply_play_action(%{state | decisions: decisions}, id, action)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table), do: build_view(state, nil)
  def view(state, {:seat, _n} = id), do: build_view(state, id)
  def view(state, _other), do: build_view(state, nil)

  @doc "Computes `{total, soft?}` for a list of Blackjack cards."
  @spec hand_value([map()]) :: {non_neg_integer(), boolean()}
  def hand_value(cards) do
    {raw_sum, aces} =
      Enum.reduce(cards, {0, 0}, fn card, {sum, ace_count} ->
        val = card_value(card.rank)
        if card.rank == :ace, do: {sum + val, ace_count + 1}, else: {sum + val, ace_count}
      end)

    reduce_aces(raw_sum, aces)
  end

  @doc "Blackjack numeric point value of a single rank (`:ace` counts as 11 initially)."
  @spec card_value(integer() | atom()) :: pos_integer()
  def card_value(:ace), do: 11
  def card_value(r) when r in [:jack, :queen, :king], do: 10
  def card_value(n) when is_integer(n), do: n

  @doc "Legal play actions for the given seat's active hand."
  @spec legal_actions(map(), non_neg_integer(), [map()]) :: [:hit | :stand | :double | :split]
  def legal_actions(hand, available_chips, all_seat_hands) do
    base = [:hit, :stand]
    with_double = if can_double?(hand, available_chips), do: base ++ [:double], else: base

    if can_split?(hand, available_chips, all_seat_hands),
      do: with_double ++ [:split],
      else: with_double
  end

  defp open_betting(state) do
    discarded = collect_table_cards(state) ++ state.discard_pile

    {shoe, discard_pile, shoe_number, reshuffled?, rng} =
      maybe_reshuffle_shoe(state.shoe, discarded, state.decks, state.shoe_number, state.rng)

    seq = state.seq + 1
    funded = Enum.filter(state.seats, &(Map.get(state.chips, &1, 0) > 0))

    decisions =
      Enum.reduce(funded, Decisions.new(), fn seat, acc ->
        Decisions.ask(acc, seat, :place_bet, since: seq)
      end)

    %{
      state
      | shoe: shoe,
        discard_pile: discard_pile,
        shoe_number: shoe_number,
        just_reshuffled?: reshuffled?,
        rng: rng,
        hand_number: state.hand_number + 1,
        phase: :betting,
        bets: %{},
        hands: Map.new(state.seats, &{&1, []}),
        dealer_cards: [],
        dealer_hole_hidden?: true,
        turn: nil,
        active_hand_index: 0,
        decisions: decisions,
        seq: seq
    }
  end

  defp maybe_auto_rebuy_if_all_busted(state) do
    any_funded? = Enum.any?(state.seats, &(Map.get(state.chips, &1, 0) > 0))

    if any_funded? do
      state
    else
      Enum.reduce(state.seats, state, &apply_rebuy(&2, &1))
    end
  end

  defp apply_rebuy(state, seat) do
    amount = state.starting_chips
    chips = Map.put(state.chips, seat, amount)
    rebuys = Map.update(state.rebuys, seat, 1, &(&1 + 1))

    ledger =
      Map.update!(state.ledger, seat, fn entry ->
        buy_in = entry.buy_in + amount

        %{
          entry
          | buy_in: buy_in,
            rebuys: entry.rebuys + 1,
            rebuy_amount: entry.rebuy_amount + amount,
            net_profit: amount - buy_in
        }
      end)

    %{state | chips: chips, rebuys: rebuys, ledger: ledger, seq: state.seq + 1}
  end

  defp apply_bet(state, seat, amount) do
    available = Map.get(state.chips, seat, 0)
    min_allowed = min(state.min_bet, available)

    if amount >= min_allowed and amount <= available and available > 0 do
      next = %{
        state
        | chips: Map.put(state.chips, seat, available - amount),
          bets: Map.put(state.bets, seat, amount),
          last_bets: Map.put(state.last_bets, seat, amount),
          seq: state.seq + 1
      }

      maybe_deal_round(next, {:bet_placed, seat, amount})
    else
      reject_bet(state, seat, :invalid_bet_amount)
    end
  end

  defp reject_bet(state, seat, reason) do
    seq = state.seq + 1
    decisions = Decisions.ask(state.decisions, seat, :place_bet, since: seq)
    {%{state | seq: seq, decisions: decisions}, [{:private, seat, {:rejected, reason}}]}
  end

  defp maybe_deal_round(state, event) do
    waiting_seats =
      Enum.filter(state.seats, fn seat ->
        Map.get(state.chips, seat, 0) > 0 and not Map.has_key?(state.bets, seat)
      end)

    if waiting_seats == [] and map_size(state.bets) > 0 do
      dealt = deal_initial_cards(state)
      {dealt, [{:public, event}, {:public, {:dealt, dealt.hand_number}}]}
    else
      {state, [{:public, event}]}
    end
  end

  defp deal_initial_cards(state) do
    active_seats = Enum.filter(state.seats, &Map.has_key?(state.bets, &1))
    {p1, state} = draw_one_each(state, active_seats, %{})
    {d1, state} = draw_from_shoe(state)
    {p2, state} = draw_one_each(state, active_seats, p1)
    {d2, state} = draw_from_shoe(state)
    dealer_cards = [d1, d2]

    hands = Map.new(state.seats, &{&1, initial_seat_hands(state.bets, p2, &1)})

    dealt = %{
      state
      | hands: hands,
        dealer_cards: dealer_cards,
        dealer_hole_hidden?: true,
        phase: :playing,
        decisions: Decisions.new(),
        seq: state.seq + 1
    }

    {dealer_total, _soft?} = hand_value(dealer_cards)

    if dealer_total == @blackjack_target do
      settle_round(dealt)
    else
      advance_to_next_hand(dealt)
    end
  end

  defp apply_play_action(state, seat, action) do
    seat_hands = Map.fetch!(state.hands, seat)
    hand = Enum.at(seat_hands, state.active_hand_index)
    legal = legal_actions(hand, Map.fetch!(state.chips, seat), seat_hands)

    if action in legal do
      execute_play(state, seat, seat_hands, hand, action)
    else
      reprompt_play(state, seat, :illegal_action)
    end
  end

  defp execute_play(state, seat, seat_hands, hand, :hit) do
    {card, state} = draw_from_shoe(state)
    cards = hand.cards ++ [card]
    {total, _soft?} = hand_value(cards)
    status = status_after_hit(total)
    updated_hand = %{hand | cards: cards, status: status}

    next = put_seat_hand(%{state | seq: state.seq + 1}, seat, seat_hands, updated_hand)

    if status == :active do
      {prompt_current_hand(next, seat, next.active_hand_index), [{:public, {:hit, seat, card}}]}
    else
      {advance_to_next_hand(next), [{:public, {:hit, seat, card}}]}
    end
  end

  defp execute_play(state, seat, seat_hands, hand, :stand) do
    updated_hand = %{hand | status: :stood}
    next = put_seat_hand(%{state | seq: state.seq + 1}, seat, seat_hands, updated_hand)
    {advance_to_next_hand(next), [{:public, {:stand, seat}}]}
  end

  defp execute_play(state, seat, seat_hands, hand, :double) do
    {card, state} = draw_from_shoe(state)
    cards = hand.cards ++ [card]
    {total, _soft?} = hand_value(cards)
    status = if total > @blackjack_target, do: :busted, else: :doubled
    updated_hand = %{hand | cards: cards, bet: hand.bet * 2, status: status}
    chips = Map.update!(state.chips, seat, &(&1 - hand.bet))

    next =
      %{state | chips: chips, seq: state.seq + 1}
      |> put_seat_hand(seat, seat_hands, updated_hand)

    {advance_to_next_hand(next), [{:public, {:double, seat, card}}]}
  end

  defp execute_play(state, seat, _seat_hands, %{cards: [c1, c2], bet: bet}, :split) do
    {draw1, state} = draw_from_shoe(state)
    {draw2, state} = draw_from_shoe(state)
    h1 = new_split_hand([c1, draw1], bet)
    h2 = new_split_hand([c2, draw2], bet)
    chips = Map.update!(state.chips, seat, &(&1 - bet))

    next = %{
      state
      | chips: chips,
        hands: Map.put(state.hands, seat, [h1, h2]),
        seq: state.seq + 1
    }

    {advance_to_next_hand(next), [{:public, {:split, seat}}]}
  end

  defp new_split_hand(cards, bet) do
    {total, _soft?} = hand_value(cards)
    status = if total == @blackjack_target, do: :stood, else: :active
    new_hand(cards, bet, status, false)
  end

  defp advance_to_next_hand(state) do
    case find_next_active_hand(state.seats, state.hands) do
      {seat, hand_idx} -> prompt_current_hand(state, seat, hand_idx)
      nil -> settle_round(state)
    end
  end

  defp initial_seat_hands(bets, dealt_map, seat) do
    case Map.fetch(bets, seat) do
      {:ok, bet} ->
        cards = Map.fetch!(dealt_map, seat)
        {total, _soft?} = hand_value(cards)
        status = if total == @blackjack_target, do: :blackjack, else: :active
        [new_hand(cards, bet, status, true)]

      :error ->
        []
    end
  end

  defp find_next_active_hand(seats, hands) do
    Enum.find_value(seats, &first_active_hand_for_seat(&1, Map.get(hands, &1, [])))
  end

  defp first_active_hand_for_seat(seat, seat_hands) do
    seat_hands
    |> Enum.with_index()
    |> Enum.find_value(fn {hand, idx} ->
      if hand.status == :active, do: {seat, idx}
    end)
  end

  defp prompt_current_hand(state, seat, hand_idx) do
    decisions = Decisions.ask(Decisions.new(), seat, :play_hand, since: state.seq)
    %{state | turn: seat, active_hand_index: hand_idx, decisions: decisions}
  end

  defp reprompt_play(state, seat, reason) do
    next = prompt_current_hand(%{state | seq: state.seq + 1}, seat, state.active_hand_index)
    {next, [{:private, seat, {:rejected, reason}}]}
  end

  defp settle_round(state) do
    needs_dealer_draw? = any_live_player_hand?(state.hands)
    {dealer_cards, state} = play_dealer_hand(state.dealer_cards, state, needs_dealer_draw?)
    {dealer_total, _soft?} = hand_value(dealer_cards)
    dealer_natural? = length(dealer_cards) == 2 and dealer_total == @blackjack_target

    {settled_hands, chips, ledger} =
      Enum.reduce(state.seats, {%{}, state.chips, state.ledger}, fn seat, {h_acc, c_acc, l_acc} ->
        seat_hands = Map.get(state.hands, seat, [])
        {resolved, won_total} = settle_seat_hands(seat_hands, dealer_total, dealer_natural?)
        new_chips = Map.fetch!(c_acc, seat) + won_total
        updated_ledger = record_settled_hands(Map.fetch!(l_acc, seat), resolved, new_chips)

        {Map.put(h_acc, seat, resolved), Map.put(c_acc, seat, new_chips),
         Map.put(l_acc, seat, updated_ledger)}
      end)

    %{
      state
      | dealer_cards: dealer_cards,
        dealer_hole_hidden?: false,
        hands: settled_hands,
        chips: chips,
        ledger: ledger,
        phase: :hand_over,
        turn: nil,
        active_hand_index: 0,
        decisions: Decisions.new(),
        seq: state.seq + 1
    }
  end

  defp settle_seat_hands(seat_hands, dealer_total, dealer_natural?) do
    Enum.map_reduce(seat_hands, 0, fn hand, total_won ->
      settled = settle_single_hand(hand, dealer_total, dealer_natural?)
      {settled, total_won + settled.payout}
    end)
  end

  defp record_settled_hands(entry, resolved_hands, final_chips) do
    updated = Enum.reduce(resolved_hands, entry, &apply_hand_to_ledger/2)
    %{updated | net_profit: final_chips - updated.buy_in}
  end

  defp apply_hand_to_ledger(%{outcome: :blackjack, bet: bet, payout: payout, net: net}, entry) do
    %{
      entry
      | hands_played: entry.hands_played + 1,
        wins: entry.wins + 1,
        blackjacks: entry.blackjacks + 1,
        total_wagered: entry.total_wagered + bet,
        total_returned: entry.total_returned + payout,
        total_won: entry.total_won + net
    }
  end

  defp apply_hand_to_ledger(%{outcome: :win, bet: bet, payout: payout, net: net}, entry) do
    %{
      entry
      | hands_played: entry.hands_played + 1,
        wins: entry.wins + 1,
        total_wagered: entry.total_wagered + bet,
        total_returned: entry.total_returned + payout,
        total_won: entry.total_won + net
    }
  end

  defp apply_hand_to_ledger(%{outcome: :push, bet: bet, payout: payout}, entry) do
    %{
      entry
      | hands_played: entry.hands_played + 1,
        pushes: entry.pushes + 1,
        total_wagered: entry.total_wagered + bet,
        total_returned: entry.total_returned + payout
    }
  end

  defp apply_hand_to_ledger(%{outcome: :lose, bet: bet, payout: payout}, entry) do
    %{
      entry
      | hands_played: entry.hands_played + 1,
        losses: entry.losses + 1,
        total_wagered: entry.total_wagered + bet,
        total_returned: entry.total_returned + payout,
        total_lost: entry.total_lost + bet
    }
  end

  defp apply_hand_to_ledger(_hand, entry), do: entry

  defp any_live_player_hand?(hands) do
    hands
    |> Map.values()
    |> List.flatten()
    |> Enum.any?(&(&1.status in [:stood, :doubled]))
  end

  defp play_dealer_hand(cards, state, false), do: {cards, state}

  defp play_dealer_hand(cards, state, true) do
    {total, _soft?} = hand_value(cards)

    if total < @dealer_stand_total do
      {next_card, next_state} = draw_from_shoe(state)
      play_dealer_hand(cards ++ [next_card], next_state, true)
    else
      {cards, state}
    end
  end

  defp settle_single_hand(%{status: :busted, bet: bet} = hand, _dealer_total, _dealer_nat?),
    do: %{hand | outcome: :lose, payout: 0, net: -bet}

  defp settle_single_hand(%{status: :blackjack, bet: bet} = hand, _dealer_total, true),
    do: %{hand | outcome: :push, payout: bet, net: 0}

  defp settle_single_hand(%{status: :blackjack, bet: bet} = hand, _dealer_total, false) do
    profit = div(bet * 3, 2)
    %{hand | outcome: :blackjack, payout: bet + profit, net: profit}
  end

  defp settle_single_hand(%{bet: bet} = hand, _dealer_total, true),
    do: %{hand | outcome: :lose, payout: 0, net: -bet}

  defp settle_single_hand(%{cards: cards, bet: bet} = hand, dealer_total, false) do
    {player_total, _soft?} = hand_value(cards)
    compare_totals(hand, bet, player_total, dealer_total)
  end

  defp compare_totals(hand, bet, _player_total, dealer_total)
       when dealer_total > @blackjack_target,
       do: %{hand | outcome: :win, payout: bet * 2, net: bet}

  defp compare_totals(hand, bet, player_total, dealer_total) when player_total > dealer_total,
    do: %{hand | outcome: :win, payout: bet * 2, net: bet}

  defp compare_totals(hand, bet, player_total, dealer_total) when player_total == dealer_total,
    do: %{hand | outcome: :push, payout: bet, net: 0}

  defp compare_totals(hand, bet, _player_total, _dealer_total),
    do: %{hand | outcome: :lose, payout: 0, net: -bet}

  defp build_view(state, viewer_seat) do
    visible_dealer = visible_dealer_cards(state)
    {dealer_total, dealer_soft?} = dealer_display_value(state)
    shoe_total = state.decks * 52
    shoe_remaining = length(state.shoe)

    base = %{
      game: :blackjack,
      phase: state.phase,
      hand_number: state.hand_number,
      seats: state.seats,
      turn: state.turn,
      active_hand_index: state.active_hand_index,
      starting_chips: state.starting_chips,
      min_bet: state.min_bet,
      decks: state.decks,
      shoe_total: shoe_total,
      shoe_remaining: shoe_remaining,
      cards_dealt: max(0, shoe_total - shoe_remaining),
      discard_count: length(state.discard_pile),
      cut_card: cut_threshold(state.decks),
      shoe_number: state.shoe_number,
      just_reshuffled?: state.just_reshuffled?,
      chips: state.chips,
      scores: state.chips,
      rebuys: state.rebuys,
      ledger: state.ledger,
      bets: state.bets,
      last_bets: state.last_bets,
      hands: annotate_hands(state.hands),
      dealer_cards: visible_dealer,
      dealer_hole_hidden?: state.dealer_hole_hidden?,
      dealer_total: dealer_total,
      dealer_soft?: dealer_soft?,
      can_continue: state.phase == :hand_over
    }

    attach_seat_view(base, state, viewer_seat)
  end

  defp attach_seat_view(view, _state, nil), do: view

  defp attach_seat_view(view, state, seat) do
    legal = current_legal_actions(state, seat)

    Map.merge(view, %{
      seat: seat,
      decision: Decisions.for_player(state.decisions, seat),
      legal_actions: legal,
      can_rebuy?: can_rebuy_seat?(state, seat),
      my_ledger: Map.get(state.ledger, seat)
    })
  end

  defp can_rebuy_seat?(%{phase: :hand_over} = state, seat),
    do: Map.get(state.chips, seat, 0) == 0

  defp can_rebuy_seat?(%{phase: :betting} = state, seat),
    do: Map.get(state.chips, seat, 0) == 0 and not Map.has_key?(state.bets, seat)

  defp can_rebuy_seat?(_state, _seat), do: false

  defp current_legal_actions(%{phase: :playing, turn: seat} = state, seat) do
    seat_hands = Map.get(state.hands, seat, [])

    case Enum.at(seat_hands, state.active_hand_index) do
      nil -> []
      hand -> legal_actions(hand, Map.get(state.chips, seat, 0), seat_hands)
    end
  end

  defp current_legal_actions(_state, _seat), do: []

  defp annotate_hands(hands) do
    Map.new(hands, fn {seat, seat_hands} ->
      enriched =
        Enum.map(seat_hands, fn hand ->
          {total, soft?} = hand_value(hand.cards)
          Map.merge(hand, %{total: total, soft?: soft?})
        end)

      {seat, enriched}
    end)
  end

  defp visible_dealer_cards(%{dealer_cards: []}), do: []
  defp visible_dealer_cards(%{dealer_cards: [up | _], dealer_hole_hidden?: true}), do: [up, nil]
  defp visible_dealer_cards(%{dealer_cards: cards}), do: cards

  defp dealer_display_value(%{dealer_cards: []}), do: {0, false}

  defp dealer_display_value(%{dealer_cards: [up | _], dealer_hole_hidden?: true}),
    do: hand_value([up])

  defp dealer_display_value(%{dealer_cards: cards}), do: hand_value(cards)

  defp new_hand(cards, bet, status, initial_deal?) do
    %{
      cards: cards,
      bet: bet,
      status: status,
      initial_deal?: initial_deal?,
      outcome: nil,
      payout: 0,
      net: 0
    }
  end

  defp put_seat_hand(state, seat, seat_hands, updated_hand) do
    replaced = List.replace_at(seat_hands, state.active_hand_index, updated_hand)
    %{state | hands: Map.put(state.hands, seat, replaced)}
  end

  defp status_after_hit(total) when total > @blackjack_target, do: :busted
  defp status_after_hit(@blackjack_target), do: :stood
  defp status_after_hit(_total), do: :active

  defp can_double?(%{cards: [_, _], bet: bet}, chips), do: chips >= bet
  defp can_double?(_hand, _chips), do: false

  defp can_split?(%{cards: [c1, c2], bet: bet}, chips, seat_hands) do
    length(seat_hands) < 2 and chips >= bet and card_value(c1.rank) == card_value(c2.rank)
  end

  defp can_split?(_hand, _chips, _seat_hands), do: false

  defp reduce_aces(total, aces) when total > @blackjack_target and aces > 0,
    do: reduce_aces(total - 10, aces - 1)

  defp reduce_aces(total, aces), do: {total, aces > 0}

  defp initial_ledger(starting_chips) do
    %{
      starting_chips: starting_chips,
      buy_in: starting_chips,
      rebuys: 0,
      rebuy_amount: 0,
      hands_played: 0,
      wins: 0,
      blackjacks: 0,
      losses: 0,
      pushes: 0,
      total_wagered: 0,
      total_returned: 0,
      total_won: 0,
      total_lost: 0,
      net_profit: 0
    }
  end

  defp cut_threshold(decks), do: max(@min_cut_cards, decks * @cut_cards_per_deck)

  defp collect_table_cards(state) do
    player_cards =
      state.hands
      |> Map.values()
      |> List.flatten()
      |> Enum.flat_map(& &1.cards)

    state.dealer_cards ++ player_cards
  end

  defp fresh_shoe(decks, rng) do
    cards =
      1..decks
      |> Enum.flat_map(fn _ -> Deck.standard() end)

    Deck.shuffle(cards, rng)
  end

  defp maybe_reshuffle_shoe(shoe, discard_pile, decks, shoe_number, rng) do
    if length(shoe) < cut_threshold(decks) do
      {fresh, next_rng} = fresh_shoe(decks, rng)
      {fresh, [], shoe_number + 1, true, next_rng}
    else
      {shoe, discard_pile, shoe_number, false, rng}
    end
  end

  defp draw_one_each(state, seats, acc) do
    Enum.reduce(seats, {acc, state}, fn seat, {hands, cur_state} ->
      {card, next_state} = draw_from_shoe(cur_state)
      {Map.update(hands, seat, [card], &(&1 ++ [card])), next_state}
    end)
  end

  defp draw_from_shoe(%{shoe: [card | rest]} = state) do
    {card, %{state | shoe: rest}}
  end

  defp draw_from_shoe(%{shoe: [], discard_pile: [_ | _] = discards} = state) do
    {[card | rest], rng} = Deck.shuffle(discards, state.rng)

    {card,
     %{
       state
       | shoe: rest,
         discard_pile: [],
         shoe_number: state.shoe_number + 1,
         just_reshuffled?: true,
         rng: rng
     }}
  end

  defp draw_from_shoe(%{shoe: [], discard_pile: []} = state) do
    {[card | rest], rng} = fresh_shoe(state.decks, state.rng)

    {card,
     %{
       state
       | shoe: rest,
         shoe_number: state.shoe_number + 1,
         just_reshuffled?: true,
         rng: rng
     }}
  end

  defp basic_strategy(nil, _upcard, _legal), do: :stand

  defp basic_strategy(%{cards: cards}, upcard, legal) do
    dealer_val = if upcard, do: card_value(upcard.rank), else: 10
    {total, soft?} = hand_value(cards)
    pair_val = pair_card_value(cards)
    decide_basic(pair_val, total, soft?, dealer_val, legal)
  end

  defp pair_card_value([c1, c2]) do
    v1 = card_value(c1.rank)
    if v1 == card_value(c2.rank), do: v1, else: nil
  end

  defp pair_card_value(_cards), do: nil

  defp decide_basic(pair_val, _total, _soft?, _dealer, legal)
       when pair_val in [8, 11] do
    if :split in legal, do: :split, else: :hit
  end

  defp decide_basic(_pair, 11, false, _dealer, legal) do
    if :double in legal, do: :double, else: :hit
  end

  defp decide_basic(_pair, 10, false, dealer, legal) when dealer <= 9 do
    if :double in legal, do: :double, else: :hit
  end

  defp decide_basic(_pair, 9, false, dealer, legal) when dealer in 3..6 do
    if :double in legal, do: :double, else: :hit
  end

  defp decide_basic(_pair, total, true, _dealer, _legal) when total >= 19, do: :stand
  defp decide_basic(_pair, 18, true, dealer, _legal) when dealer in 2..8, do: :stand
  defp decide_basic(_pair, _total, true, _dealer, _legal), do: :hit

  defp decide_basic(_pair, total, false, _dealer, _legal) when total >= 17, do: :stand

  defp decide_basic(_pair, total, false, dealer, _legal) when total in 13..16 and dealer in 2..6,
    do: :stand

  defp decide_basic(_pair, 12, false, dealer, _legal) when dealer in 4..6, do: :stand
  defp decide_basic(_pair, _total, false, _dealer, _legal), do: :hit

  defp positive_int(value, _fallback) when is_integer(value) and value > 0, do: value
  defp positive_int(_value, fallback), do: fallback
end
