defmodule ParlorTabletop.Games.Spades do
  @moduledoc """
  4-player partnership Spades built on `Cauldron.Parlor`.

  Seats 1 & 3 partner (`:team_a`) against seats 2 & 4 (`:team_b`). Supports:
    * Blind bidding before peeking (`:blind_nil` ±200, `:blind_6` ±120) or `:peek` to view cards
    * Standard clockwise bidding (`Nil`/`0` ±100 through `13`) with partner bid visibility
    * Board minimum team bid (`4` combined non-Nil books per partnership)
    * Follow-suit & spades-broken enforcement, sandbag tracking (10 bags = -100), and smart bots
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Tricks, Zones}

  @seats [{:seat, 1}, {:seat, 2}, {:seat, 3}, {:seat, 4}]
  @partners %{
    {:seat, 1} => {:seat, 3},
    {:seat, 3} => {:seat, 1},
    {:seat, 2} => {:seat, 4},
    {:seat, 4} => {:seat, 2}
  }
  @suit_order %{spades: 0, hearts: 1, clubs: 2, diamonds: 3}
  @min_team_bid 4
  @target_score 500
  @renege_penalty_books 3

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :spades,
      name: "Spades",
      tagline: "4-player partnership trick-taking with Blind Nil, Board min 4, and sandbags",
      seats: 4,
      genre: :trump,
      tags: [:cards, :tricks, :teams],
      theme: :emerald_felt,
      options: [
        %{
          key: :target_score,
          label: "Play To",
          choices: [
            %{value: 250, label: "250 pts"},
            %{value: 300, label: "300 pts"},
            %{value: 500, label: "500 pts"}
          ],
          default: 500
        },
        %{
          key: :min_team_bid,
          label: "Board Minimum",
          choices: [
            %{value: 4, label: "Board 4"},
            %{value: 3, label: "Board 3"},
            %{value: 1, label: "No Min"}
          ],
          default: 4
        },
        %{
          key: :allow_renege?,
          label: "Renege Rules",
          choices: [
            %{value: false, label: "Strict (Auto)"},
            %{value: true, label: "Kitchen Table (Call Book)"}
          ],
          default: false
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    game_options = Keyword.get(opts, :game_options, %{})
    allow_renege? = Map.get(game_options, :allow_renege?, false)
    target_score = Map.get(game_options, :target_score, @target_score)
    min_team_bid = Map.get(game_options, :min_team_bid, @min_team_bid)

    {__MODULE__,
     sources: [:input, :decisions],
     game_opts: [
       seed: seed,
       allow_renege?: allow_renege?,
       target_score: target_score,
       min_team_bid: min_team_bid
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(%{just_finished_trick: trick}, delay_ms) when trick != nil,
    do: max(delay_ms, 1_400)

  def bot_pause_ms(_view, delay_ms), do: delay_ms

  @impl Cauldron.Parlor.Game
  def bot_answer(view, %{kind: :bid, options: options}) do
    hand = Map.get(view.zones, {:hand, view.seat}, %{items: []}).items

    if :peek in options do
      open_opts = open_bid_options_from_view(view)
      {:peek_and_bid, choose_bot_bid(hand, open_opts)}
    else
      choose_bot_bid(hand, options)
    end
  end

  def bot_answer(view, %{kind: :play_card, options: options, meta: meta}) do
    legal = Map.get(meta || %{}, :legal_cards, options)
    choose_bot_card(view, legal)
  end

  def bot_answer(view, %{kind: :play_card, options: options}) do
    choose_bot_card(view, options)
  end

  @impl Cauldron.Game
  def init(opts) do
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    min_team_bid = Keyword.get(opts, :min_team_bid, @min_team_bid)
    allow_renege? = Keyword.get(opts, :allow_renege?, false)
    target_score = Keyword.get(opts, :target_score, @target_score)

    deal_hand(%{
      scores: Keyword.get(opts, :scores, %{team_a: 0, team_b: 0}),
      bags: %{team_a: 0, team_b: 0},
      hand_history: [],
      min_team_bid: min_team_bid,
      allow_renege?: allow_renege?,
      target_score: target_score,
      hand_number: 1,
      lead_offset: 0,
      seq: 0,
      rng: rng
    })
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :bidding} = state, {:decide, {:seat, _n} = id, :peek}) do
    apply_anytime_peek(state, id)
  end

  def handle_event(%{phase: :bidding} = state, {:decide, id, %{value: :peek}}) do
    apply_anytime_peek(state, id)
  end

  def handle_event(%{phase: :bidding} = state, {:decide, id, %{value: {:peek_and_bid, bid}}}) do
    apply_peek_and_bid(state, id, bid)
  end

  def handle_event(%{phase: :bidding} = state, {:decide, id, {:peek_and_bid, bid}}) do
    apply_peek_and_bid(state, id, bid)
  end

  def handle_event(%{phase: :bidding} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, :peek, _decisions} ->
        apply_anytime_peek(state, id)

      {:ok, bid, decisions} ->
        apply_bid(state, id, bid, decisions)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(
        %{phase: phase, allow_renege?: true} = state,
        {:decide, caller, {:call_renege, accused, book_num}}
      )
      when phase in [:playing, :hand_over] and is_integer(book_num) do
    resolve_renege_call(state, caller, accused, book_num)
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, card, decisions} ->
        apply_play(state, id, card, decisions)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :hand_over} = state, {:decide, _id, :next_hand}) do
    next =
      deal_hand(%{
        scores: state.scores,
        bags: state.bags,
        hand_history: state.hand_history,
        min_team_bid: state.min_team_bid,
        allow_renege?: state.allow_renege?,
        target_score: state.target_score,
        hand_number: state.hand_number + 1,
        lead_offset: rem(state.lead_offset + 1, 4),
        seq: state.seq,
        rng: state.rng
      })

    {next, [{:public, {:next_hand, next.hand_number}}]}
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :spades,
      phase: state.phase,
      hand_number: state.hand_number,
      target_score: state.target_score,
      can_continue: state.phase == :hand_over and match_winner(state) == nil,
      winner: match_winner(state),
      turn: Turns.current(state.turns),
      bids: state.bids,
      blind_bids: MapSet.to_list(state.blind_bids),
      team_bids: team_bids(state.bids),
      team_tricks: effective_team_tricks(state),
      book_holders: state.book_holders,
      books: public_books(state.books),
      allow_renege?: state.allow_renege?,
      renege_result: state.renege_result,
      just_finished_trick: state.just_finished_trick,
      min_team_bid: state.min_team_bid,
      tricks_won: state.tricks_won,
      trick: state.trick,
      spades_broken?: state.spades_broken?,
      scores: state.scores,
      bags: state.bags,
      hand_history: state.hand_history,
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :spades,
      phase: state.phase,
      hand_number: state.hand_number,
      target_score: state.target_score,
      can_continue: state.phase == :hand_over and match_winner(state) == nil,
      winner: match_winner(state),
      seat: id,
      partner: Map.fetch!(@partners, id),
      team: team_of(id),
      peeked?: state.phase != :bidding or MapSet.member?(state.peeked, id),
      turn: Turns.current(state.turns),
      bids: state.bids,
      blind_bids: MapSet.to_list(state.blind_bids),
      team_bids: team_bids(state.bids),
      team_tricks: effective_team_tricks(state),
      book_holders: state.book_holders,
      books: public_books(state.books),
      allow_renege?: state.allow_renege?,
      renege_result: state.renege_result,
      just_finished_trick: state.just_finished_trick,
      min_team_bid: state.min_team_bid,
      tricks_won: state.tricks_won,
      trick: state.trick,
      spades_broken?: state.spades_broken?,
      scores: state.scores,
      bags: state.bags,
      hand_history: state.hand_history,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  defp deal_hand(base) do
    {cards, rng} = Deck.shuffle(Deck.standard(), base.rng)
    seq = base.seq + 1
    chunks = Enum.chunk_every(cards, 13)

    zones =
      @seats
      |> Enum.zip(chunks)
      |> Enum.reduce(Zones.new() |> Zones.put(:trick, :public, []), fn {seat, hand}, acc ->
        Zones.put(acc, {:hand, seat}, {:owner, seat}, sort_hand(hand))
      end)

    ordered_seats = rotate_seats(@seats, base.lead_offset)
    turns = Turns.new(ordered_seats)
    first = Turns.current(turns)

    state = %{
      phase: :bidding,
      hand_number: base.hand_number,
      lead_offset: base.lead_offset,
      allow_renege?: base.allow_renege?,
      target_score: base.target_score,
      book_holders: second_in_each_team(ordered_seats),
      books: [],
      current_trick_reneges: [],
      book_adjustments: %{team_a: 0, team_b: 0},
      renege_result: nil,
      just_finished_trick: nil,
      last_trick: nil,
      zones: zones,
      turns: turns,
      decisions: Decisions.new(),
      bids: %{},
      blind_bids: MapSet.new(),
      peeked: MapSet.new(),
      min_team_bid: base.min_team_bid,
      tricks_won: Map.new(@seats, &{&1, 0}),
      trick: [],
      spades_broken?: false,
      pre_hand_scores: base.scores,
      pre_hand_bags: base.bags,
      hand_history: base.hand_history,
      scores: base.scores,
      bags: base.bags,
      seq: seq,
      rng: rng
    }

    opts = bid_options(state, first)
    %{state | decisions: Decisions.ask(state.decisions, first, :bid, options: opts, since: seq)}
  end

  defp apply_anytime_peek(state, id) do
    peeked = MapSet.put(state.peeked, id)
    seq = state.seq + 1
    next_state = %{state | peeked: peeked, seq: seq}

    decisions =
      if Decisions.open?(state.decisions, id) do
        opts = bid_options(next_state, id)
        Decisions.ask(Decisions.cancel(state.decisions, id), id, :bid, options: opts, since: seq)
      else
        state.decisions
      end

    {%{next_state | decisions: decisions}, [{:private, id, :peeked}]}
  end

  defp apply_peek_and_bid(state, id, bid) do
    {peeked_state, _ev} = apply_anytime_peek(state, id)

    case Decisions.answer(peeked_state.decisions, id, bid) do
      {:ok, valid_bid, decisions} ->
        apply_bid(peeked_state, id, valid_bid, decisions)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  defp apply_bid(state, id, raw_bid, decisions) do
    {bid_val, blind?} = normalize_bid(raw_bid)
    bids = Map.put(state.bids, id, bid_val)
    blind_bids = if blind?, do: MapSet.put(state.blind_bids, id), else: state.blind_bids
    peeked = MapSet.put(state.peeked, id)
    seq = state.seq + 1
    turns = Turns.advance(state.turns)

    updated = %{
      state
      | bids: bids,
        blind_bids: blind_bids,
        peeked: peeked,
        turns: turns,
        seq: seq
    }

    if map_size(bids) == 4 do
      leader = Turns.current(turns)
      next_dec = ask_card_play(decisions, updated, leader, [], false, seq)

      {%{updated | phase: :playing, decisions: next_dec},
       [{:public, {:bid, id, raw_bid}}, {:public, {:phase, :playing}}]}
    else
      next = Turns.current(turns)
      opts = bid_options(updated, next)
      next_dec = Decisions.ask(decisions, next, :bid, options: opts, since: seq)

      {%{updated | decisions: next_dec}, [{:public, {:bid, id, raw_bid}}]}
    end
  end

  defp bid_options(state, seat) do
    if MapSet.member?(state.peeked, seat) do
      open_bid_options(state, seat)
    else
      [:peek, :blind_nil, :blind_6]
    end
  end

  defp open_bid_options(state, seat) do
    partner = Map.fetch!(@partners, seat)

    case Map.get(state.bids, partner) do
      nil ->
        Enum.to_list(0..13)

      0 ->
        Enum.to_list(0..13)

      partner_bid ->
        min_needed = max(1, state.min_team_bid - partner_bid)
        max_allowed = max(min_needed, 13 - partner_bid)
        [0 | Enum.to_list(min_needed..max_allowed)]
    end
  end

  defp normalize_bid(:blind_nil), do: {0, true}
  defp normalize_bid(:blind_6), do: {6, true}
  defp normalize_bid(n) when is_integer(n), do: {n, false}

  defp apply_play(state, id, card, decisions) do
    hand_before = Zones.items(state.zones, {:hand, id})
    legal_before = legal_cards(hand_before, state.trick, state.spades_broken?)
    renege_entry = detect_renege(id, card, state.trick, legal_before)

    reneges =
      if renege_entry,
        do: state.current_trick_reneges ++ [renege_entry],
        else: state.current_trick_reneges

    {:ok, zones} = Zones.move(state.zones, {:hand, id}, :trick, card)
    trick = state.trick ++ [{id, card}]
    broken? = state.spades_broken? or card.suit == :spades
    seq = state.seq + 1

    if length(trick) == 4 do
      finish_trick(
        %{
          state
          | zones: zones,
            trick: trick,
            spades_broken?: broken?,
            current_trick_reneges: reneges,
            seq: seq
        },
        decisions
      )
    else
      turns = Turns.advance(state.turns)
      next = Turns.current(turns)

      next_state = %{
        state
        | zones: zones,
          trick: trick,
          just_finished_trick: nil,
          spades_broken?: broken?,
          current_trick_reneges: reneges,
          turns: turns,
          seq: seq
      }

      next_dec = ask_card_play(decisions, next_state, next, trick, broken?, seq)

      {%{next_state | decisions: next_dec},
       [{:public, {:played, id, card}}, {:public, :card_snap}]}
    end
  end

  defp finish_trick(state, decisions) do
    {winner_seat, _card} = Tricks.winner(state.trick, trump: :spades)
    tricks_won = Map.update!(state.tricks_won, winner_seat, &(&1 + 1))
    last_trick = %{winner: winner_seat, plays: state.trick}
    win_team = team_of(winner_seat)
    team_idx = Enum.count(state.books, &(&1.team == win_team)) + 1

    book_entry = %{
      number: length(state.books) + 1,
      team: win_team,
      team_index: team_idx,
      winner: winner_seat,
      plays: state.trick,
      reneges: state.current_trick_reneges,
      resolved?: false
    }

    base_next = %{
      state
      | zones: Zones.put(state.zones, :trick, :public, []),
        tricks_won: tricks_won,
        books: state.books ++ [book_entry],
        current_trick_reneges: [],
        trick: [],
        just_finished_trick: %{book: book_entry.number, winner: winner_seat, plays: state.trick},
        last_trick: last_trick,
        turns: Turns.focus(state.turns, winner_seat)
    }

    if Zones.items(base_next.zones, {:hand, winner_seat}) == [] do
      scored = score_hand(base_next)
      next_phase = if match_winner(scored) != nil, do: :game_over, else: :hand_over

      {%{scored | phase: next_phase, decisions: decisions},
       [{:public, {:trick_won, winner_seat}}, {:public, {:hand_scored, scored.scores}}]}
    else
      next_dec =
        ask_card_play(decisions, base_next, winner_seat, [], state.spades_broken?, state.seq)

      {%{base_next | decisions: next_dec},
       [{:public, {:trick_won, winner_seat}}, {:public, :trick_sweep}]}
    end
  end

  defp ask_card_play(decisions, state, seat, trick, broken?, seq) do
    hand = Zones.items(state.zones, {:hand, seat})
    legal = legal_cards(hand, trick, broken?)
    options = if state.allow_renege?, do: hand, else: legal

    Decisions.ask(decisions, seat, :play_card,
      options: options,
      since: seq,
      meta: %{legal_cards: legal}
    )
  end

  defp detect_renege(seat, card, trick, legal_before) do
    if card in legal_before do
      nil
    else
      lead =
        case trick do
          [{_s, lead_card} | _] -> lead_card.suit
          [] -> :non_spades
        end

      %{seat: seat, lead_suit: lead, played: card}
    end
  end

  defp resolve_renege_call(state, caller, accused, book_num) do
    caller_team = caller_team(caller, accused)
    accused_team = team_of(accused)

    case Enum.find(state.books, &(&1.number == book_num)) do
      nil ->
        {state, [{:private, caller, {:rejected, :invalid_book}}]}

      book ->
        caught? =
          not book.resolved? and
            Enum.any?(book.reneges, &(&1.seat == accused))

        apply_renege_verdict(state, caller, accused, caller_team, accused_team, book, caught?)
    end
  end

  defp apply_renege_verdict(state, caller, accused, caller_team, accused_team, book, true) do
    books = mark_book_resolved(state.books, book.number)
    adjustments = transfer_books(state.book_adjustments, accused_team, caller_team)

    result = %{
      status: :caught,
      caller: caller,
      accused: accused,
      book: book.number,
      team_index: book.team_index,
      book_team: book.team,
      plays: book.plays,
      offending: Enum.find(book.reneges, &(&1.seat == accused)),
      penalty_books: @renege_penalty_books
    }

    next = %{state | books: books, book_adjustments: adjustments, renege_result: result}

    {maybe_rescore(next),
     [{:public, {:renege_caught, accused, book.number}}, {:public, :call_gong}]}
  end

  defp apply_renege_verdict(state, caller, accused, caller_team, accused_team, book, false) do
    adjustments = transfer_books(state.book_adjustments, caller_team, accused_team)

    result = %{
      status: :wrong_call,
      caller: caller,
      accused: accused,
      book: book.number,
      team_index: book.team_index,
      book_team: book.team,
      plays: book.plays,
      offending: nil,
      penalty_books: @renege_penalty_books
    }

    next = %{state | book_adjustments: adjustments, renege_result: result}

    {maybe_rescore(next),
     [{:public, {:renege_wrong, caller, book.number}}, {:public, :call_gong}]}
  end

  defp transfer_books(adjustments, from_team, to_team) when from_team != to_team do
    adjustments
    |> Map.update!(from_team, &(&1 - @renege_penalty_books))
    |> Map.update!(to_team, &(&1 + @renege_penalty_books))
  end

  defp transfer_books(adjustments, _same, _same_again), do: adjustments

  defp mark_book_resolved(books, book_num) do
    Enum.map(books, fn b -> if b.number == book_num, do: %{b | resolved?: true}, else: b end)
  end

  defp caller_team({:seat, _n} = seat, _accused), do: team_of(seat)
  defp caller_team(_table, accused), do: opposite_team(team_of(accused))

  defp opposite_team(:team_a), do: :team_b
  defp opposite_team(:team_b), do: :team_a

  defp maybe_rescore(%{phase: phase} = state) when phase in [:hand_over, :game_over] do
    scored = score_hand(state)
    next_phase = if match_winner(scored) != nil, do: :game_over, else: :hand_over
    %{scored | phase: next_phase}
  end

  defp maybe_rescore(state), do: state

  defp legal_cards(hand, [], false) do
    non_spades = Enum.reject(hand, &(&1.suit == :spades))
    if non_spades == [], do: hand, else: non_spades
  end

  defp legal_cards(hand, trick, _broken?), do: Tricks.legal_plays(hand, trick, trump: :spades)

  defp score_hand(state) do
    a =
      score_team(
        state,
        :team_a,
        {:seat, 1},
        {:seat, 3},
        state.pre_hand_scores.team_a,
        state.pre_hand_bags.team_a
      )

    b =
      score_team(
        state,
        :team_b,
        {:seat, 2},
        {:seat, 4},
        state.pre_hand_scores.team_b,
        state.pre_hand_bags.team_b
      )

    row = %{hand: state.hand_number, team_a: a, team_b: b}
    history = upsert_hand_row(state.hand_history, row)

    %{
      state
      | scores: %{team_a: a.total, team_b: b.total},
        bags: %{team_a: a.bags, team_b: b.bags},
        hand_history: history
    }
  end

  defp upsert_hand_row(history, %{hand: h} = row) do
    history
    |> Enum.reject(&(&1.hand == h))
    |> Kernel.++([row])
  end

  defp score_team(state, team, s1, s2, prev_score, prev_bags) do
    {nil_delta, team_bid, raw_won, blind_bonus?} =
      Enum.reduce([s1, s2], {0, 0, 0, false}, fn seat, {n_acc, b_acc, w_acc, blind?} ->
        bid = Map.fetch!(state.bids, seat)
        won = Map.fetch!(state.tricks_won, seat)
        is_blind? = MapSet.member?(state.blind_bids, seat)

        if bid == 0 do
          {n_acc + nil_points(won, is_blind?), b_acc, w_acc, blind?}
        else
          {n_acc, b_acc + bid, w_acc + won, blind? or is_blind?}
        end
      end)

    team_won = max(0, raw_won + Map.get(state.book_adjustments, team, 0))
    {contract_delta, added_bags} = contract_points(team_bid, team_won, blind_bonus?)
    total_bags = prev_bags + added_bags
    bag_penalty = if total_bags >= 10, do: -100, else: 0
    delta = nil_delta + contract_delta + bag_penalty

    %{
      bid: team_bid,
      won: team_won,
      delta: delta,
      total: prev_score + delta,
      bags: rem(total_bags, 10),
      bag_penalty?: bag_penalty < 0
    }
  end

  defp nil_points(0, true), do: 200
  defp nil_points(_won, true), do: -200
  defp nil_points(0, false), do: 100
  defp nil_points(_won, false), do: -100

  defp contract_points(0, _won, _blind?), do: {0, 0}

  defp contract_points(bid, won, true) when won >= bid, do: {bid * 20 + (won - bid), won - bid}
  defp contract_points(bid, _won, true), do: {-bid * 20, 0}

  defp contract_points(bid, won, false) when won >= bid, do: {bid * 10 + (won - bid), won - bid}
  defp contract_points(bid, _won, false), do: {-bid * 10, 0}

  defp team_of({:seat, n}) when n in [1, 3], do: :team_a
  defp team_of({:seat, _n}), do: :team_b

  defp team_bids(bids) do
    %{
      team_a: Map.get(bids, {:seat, 1}, 0) + Map.get(bids, {:seat, 3}, 0),
      team_b: Map.get(bids, {:seat, 2}, 0) + Map.get(bids, {:seat, 4}, 0)
    }
  end

  defp effective_team_tricks(state) do
    raw_a = Map.get(state.tricks_won, {:seat, 1}, 0) + Map.get(state.tricks_won, {:seat, 3}, 0)
    raw_b = Map.get(state.tricks_won, {:seat, 2}, 0) + Map.get(state.tricks_won, {:seat, 4}, 0)

    %{
      team_a: max(0, raw_a + Map.get(state.book_adjustments, :team_a, 0)),
      team_b: max(0, raw_b + Map.get(state.book_adjustments, :team_b, 0))
    }
  end

  defp public_books(books) do
    Enum.map(books, fn b ->
      %{
        number: b.number,
        team: b.team,
        team_index: b.team_index,
        winner: b.winner,
        resolved?: b.resolved?
      }
    end)
  end

  defp open_bid_options_from_view(view) do
    partner = Map.fetch!(@partners, view.seat)

    case Map.get(view.bids, partner) do
      nil ->
        Enum.to_list(0..13)

      0 ->
        Enum.to_list(0..13)

      partner_bid ->
        [0 | Enum.to_list(max(1, view.min_team_bid - partner_bid)..max(1, 13 - partner_bid))]
    end
  end

  defp choose_bot_bid(hand, options) do
    spades = Enum.filter(hand, &(&1.suit == :spades))
    high_spades = Enum.count(spades, &(&1.rank in [:ace, :king, :queen]))
    length_spades = max(0, length(spades) - 3)
    side_aces = Enum.count(hand, &(&1.suit != :spades and &1.rank == :ace))
    side_kings = Enum.count(hand, &(&1.suit != :spades and &1.rank == :king))
    est = high_spades + length_spades + side_aces + div(side_kings, 2)

    numeric = Enum.filter(options, &is_integer/1)
    Enum.min_by(numeric, &abs(&1 - est))
  end

  defp choose_bot_card(view, options) do
    my_bid = Map.get(view.bids, view.seat, 1)

    if my_bid == 0 do
      Enum.min_by(options, &card_power/1)
    else
      Enum.max_by(options, &card_power/1)
    end
  end

  defp card_power(%{suit: :spades, rank: r}), do: 100 + rank_value(r)
  defp card_power(%{rank: r}), do: rank_value(r)

  defp sort_hand(cards) do
    Enum.sort_by(cards, fn c -> {Map.get(@suit_order, c.suit, 9), -rank_value(c.rank)} end)
  end

  defp rank_value(:ace), do: 14
  defp rank_value(:king), do: 13
  defp rank_value(:queen), do: 12
  defp rank_value(:jack), do: 11
  defp rank_value(n) when is_integer(n), do: n

  defp rotate_seats(seats, 0), do: seats

  defp rotate_seats(seats, offset) do
    {head, tail} = Enum.split(seats, rem(offset, length(seats)))
    tail ++ head
  end

  defp second_in_each_team(ordered_seats) do
    %{
      team_a: ordered_seats |> Enum.filter(&(team_of(&1) == :team_a)) |> List.last(),
      team_b: ordered_seats |> Enum.filter(&(team_of(&1) == :team_b)) |> List.last()
    }
  end

  defp match_winner(%{scores: %{team_a: a, team_b: b}, target_score: target})
       when a >= target or b >= target do
    cond do
      a > b -> :team_a
      b > a -> :team_b
      true -> nil
    end
  end

  defp match_winner(_state), do: nil
end
