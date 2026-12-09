defmodule ParlorTabletop.Games.FrenchTarot do
  @moduledoc """
  3-, 4-, and 5-player French Tarot (78-card official FFT deck) built on `Cauldron.Parlor`.

  Implements:
    * Authentic 78-card deck (56 suited cards with Valet/Cavalier/Dame/Roi, 21 Trumps, Excuse)
    * 3-player (24 cards + 6 Chien), 4-player (18 cards + 6 Chien), and 5-player
      (15 cards + 3 Chien + *Appel au Roi* secret partner calling)
    * Bidding (`:pass`, optional `:prise` ×1, `:garde` ×2, `:garde_sans` ×4, `:garde_contre` ×6)
    * Private *écart* discard by Taker, mandatory trump/overtrump, Excuse exemption,
      *Petit au Bout* (+10 × multiplier on last trick), Oudler thresholds (`56/51/41/36`),
      and multi-hand cumulative scoring (`:next_hand`).
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Tricks, Zones}

  @bid_rank %{pass: 0, prise: 1, garde: 2, garde_sans: 3, garde_contre: 4}
  @bid_multiplier %{prise: 1, garde: 2, garde_sans: 4, garde_contre: 6}
  @suits [:spades, :hearts, :diamonds, :clubs]
  @suit_order %{excuse: 0, trump: 1, spades: 2, hearts: 3, clubs: 4, diamonds: 5}

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :french_tarot,
      name: "French Tarot (3–5 Players)",
      tagline: "78-card deck, trumps, Oudlers, Chien, and 5-player Appel au Roi partner calling",
      seats: 3..5,
      genre: :trump,
      tags: [:cards, :tricks, :tarot],
      theme: :midnight_velvet,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"},
            %{value: 5, label: "5 Players"}
          ],
          default: 4
        },
        %{
          key: :allow_prise?,
          label: "Prise (×1) Bid",
          choices: [
            %{value: true, label: "Allowed"},
            %{value: false, label: "Off (Garde Min)"}
          ],
          default: true
        },
        %{
          key: :petit_au_bout?,
          label: "Petit au Bout (+10×)",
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
    allow_prise? = Map.get(game_options, :allow_prise?, true)
    petit_au_bout? = Map.get(game_options, :petit_au_bout?, true)

    {__MODULE__,
     sources: [:input, :decisions],
     game_opts: [
       seed: seed,
       seat_count: count,
       active_seats: active_seats,
       allow_prise?: allow_prise?,
       petit_au_bout?: petit_au_bout?
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(%{just_finished_trick: trick}, delay_ms) when trick != nil,
    do: max(delay_ms, 1_400)

  def bot_pause_ms(%{revealed_chien: [_card | _rest]}, delay_ms), do: max(delay_ms, 1_400)
  def bot_pause_ms(_view, delay_ms), do: delay_ms

  @impl Cauldron.Parlor.Game
  def bot_answer(_view, %{kind: :bid, options: options}) do
    cond do
      :prise in options -> :prise
      :garde in options -> :garde
      true -> :pass
    end
  end

  def bot_answer(_view, %{kind: :call_king, options: [first | _]}), do: first

  def bot_answer(view, %{kind: :discard_ecart}) do
    need = view.ecart_size || 6

    view.zones[{:hand, view.seat}].items
    |> Enum.filter(&discardable_ecart?/1)
    |> Enum.take(need)
  end

  def bot_answer(_view, %{kind: :play_card, options: [first | _]}), do: first

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 4)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})
    allow_prise? = Keyword.get(opts, :allow_prise?, true)
    petit_au_bout? = Keyword.get(opts, :petit_au_bout?, true)
    rng = Rng.new(Keyword.get(opts, :seed, 1))

    deal_hand(%{
      seats: seats,
      scores: Map.new(seats, &{&1, 0}),
      allow_prise?: allow_prise?,
      petit_au_bout?: petit_au_bout?,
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
  def handle_event(%{phase: :bidding} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, bid, decisions} -> apply_bid(state, id, bid, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :call_king} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, called_card, decisions} -> apply_call_king(state, id, called_card, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :ecart} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, discards, decisions} -> apply_ecart(state, id, discards, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, card, decisions} -> apply_play(state, id, card, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: phase} = state, {:decide, _id, :next_hand})
      when phase in [:hand_over, :redeal] do
    next =
      deal_hand(%{
        seats: state.seats,
        scores: state.scores,
        allow_prise?: state.allow_prise?,
        petit_au_bout?: state.petit_au_bout?,
        hand_number: state.hand_number + 1,
        lead_offset: rem(state.lead_offset + 1, length(state.seats)),
        seq: state.seq,
        rng: state.rng
      })

    {next, [{:public, {:next_hand, next.hand_number}}]}
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :french_tarot,
      phase: state.phase,
      hand_number: state.hand_number,
      can_continue: state.phase in [:hand_over, :redeal],
      seat_count: length(state.seats),
      ecart_size: state.ecart_size,
      turn: Turns.current(state.turns),
      taker: state.taker,
      called_card: state.called_card,
      partner: if(state.partner_revealed?, do: state.partner, else: nil),
      contract: state.contract,
      petit_au_bout: state.petit_au_bout,
      bids: state.bids,
      revealed_chien: state.revealed_chien,
      tricks_won: state.tricks_won,
      taker_tricks: state.taker_tricks,
      defense_tricks: state.defense_tricks,
      trick: state.trick,
      just_finished_trick: state.just_finished_trick,
      scores: state.scores,
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :french_tarot,
      phase: state.phase,
      hand_number: state.hand_number,
      can_continue: state.phase in [:hand_over, :redeal],
      seat_count: length(state.seats),
      ecart_size: state.ecart_size,
      seat: id,
      turn: Turns.current(state.turns),
      taker: state.taker,
      called_card: state.called_card,
      partner: if(state.partner_revealed? or id == state.partner, do: state.partner, else: nil),
      contract: state.contract,
      petit_au_bout: state.petit_au_bout,
      revealed_chien: state.revealed_chien,
      tricks_won: state.tricks_won,
      taker_tricks: state.taker_tricks,
      defense_tricks: state.defense_tricks,
      trick: state.trick,
      just_finished_trick: state.just_finished_trick,
      scores: state.scores,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  @doc "Card point value in half-points (`9` = 4.5 for Oudlers/Kings, `7` = 3.5 Queens, etc.)."
  @spec half_points(map()) :: pos_integer()
  def half_points(%{suit: :excuse}), do: 9
  def half_points(%{suit: :trump, rank: 1}), do: 9
  def half_points(%{suit: :trump, rank: 21}), do: 9
  def half_points(%{rank: :king}), do: 9
  def half_points(%{rank: :queen}), do: 7
  def half_points(%{rank: :knight}), do: 5
  def half_points(%{rank: :jack}), do: 3
  def half_points(_card), do: 1

  @doc "Whether `card` is one of the 3 Oudlers (Petit, 21, Excuse)."
  @spec oudler?(map()) :: boolean()
  def oudler?(%{suit: :excuse}), do: true
  def oudler?(%{suit: :trump, rank: r}) when r in [1, 21], do: true
  def oudler?(_card), do: false

  @doc "Contract threshold in points given `oudler_count` (`0..3`)."
  @spec target_points(0..3) :: pos_integer()
  def target_points(0), do: 56
  def target_points(1), do: 51
  def target_points(2), do: 41
  def target_points(3), do: 36

  defp deal_hand(base) do
    {cards, rng} = Deck.shuffle(Deck.french_tarot(), base.rng)
    {chien_size, hand_size} = deal_sizes(length(base.seats))
    {chien, rest} = Enum.split(cards, chien_size)
    chunks = Enum.chunk_every(rest, hand_size)
    seq = base.seq + 1

    zones =
      base.seats
      |> Enum.zip(chunks)
      |> Enum.reduce(
        Zones.new()
        |> Zones.put(:chien, :hidden, chien)
        |> Zones.put(:trick, :public, []),
        fn {seat, hand}, acc ->
          Zones.put(acc, {:hand, seat}, {:owner, seat}, sort_hand(hand))
        end
      )

    ordered = rotate_seats(base.seats, base.lead_offset)
    turns = Turns.new(ordered)
    first = Turns.current(turns)
    initial_bids = legal_bids(:pass, base.allow_prise?)

    %{
      phase: :bidding,
      seats: base.seats,
      ordered_seats: ordered,
      hand_number: base.hand_number,
      lead_offset: base.lead_offset,
      allow_prise?: base.allow_prise?,
      petit_au_bout?: base.petit_au_bout?,
      ecart_size: chien_size,
      zones: zones,
      turns: turns,
      decisions: Decisions.ask(Decisions.new(), first, :bid, options: initial_bids, since: seq),
      bids: %{},
      highest_bid: {nil, :pass},
      taker: nil,
      called_card: nil,
      partner: nil,
      partner_revealed?: false,
      contract: nil,
      petit_au_bout: nil,
      revealed_chien: nil,
      tricks_won: Map.new(base.seats, &{&1, 0}),
      taker_tricks: 0,
      defense_tricks: 0,
      trick_number: 0,
      trick: [],
      just_finished_trick: nil,
      taker_pile: [],
      defense_pile: [],
      scores: base.scores,
      seq: seq,
      rng: rng
    }
  end

  defp deal_sizes(3), do: {6, 24}
  defp deal_sizes(5), do: {3, 15}
  defp deal_sizes(_four), do: {6, 18}

  defp apply_bid(state, id, bid, decisions) do
    bids = Map.put(state.bids, id, bid)
    highest = update_highest(state.highest_bid, id, bid)
    seq = state.seq + 1
    turns = Turns.advance(state.turns)

    if map_size(bids) == length(state.seats) do
      finish_bidding(
        %{state | bids: bids, highest_bid: highest, turns: turns, seq: seq},
        decisions
      )
    else
      next = Turns.current(turns)
      legal = legal_bids(elem(highest, 1), state.allow_prise?)
      next_dec = Decisions.ask(decisions, next, :bid, options: legal, since: seq)

      {%{state | bids: bids, highest_bid: highest, turns: turns, decisions: next_dec, seq: seq},
       [{:public, {:bid, id, bid}}]}
    end
  end

  defp update_highest({_seat, best} = current, seat, bid) do
    if Map.fetch!(@bid_rank, bid) > Map.fetch!(@bid_rank, best), do: {seat, bid}, else: current
  end

  defp legal_bids(best, allow_prise?) do
    best_rank = Map.fetch!(@bid_rank, best)

    higher =
      for {name, rank} <- @bid_rank,
          rank > best_rank,
          allow_prise? or name != :prise do
        name
      end

    [:pass | Enum.sort_by(higher, &Map.fetch!(@bid_rank, &1))]
  end

  defp finish_bidding(%{highest_bid: {nil, :pass}} = state, decisions) do
    {%{state | phase: :redeal, decisions: decisions}, [{:public, :all_passed}]}
  end

  defp finish_bidding(%{highest_bid: {taker, contract}, seats: seats} = state, decisions)
       when length(seats) == 5 do
    hand = Zones.items(state.zones, {:hand, taker})
    callable = callable_partner_cards(hand)
    next_dec = Decisions.ask(decisions, taker, :call_king, options: callable, since: state.seq)

    {%{
       state
       | phase: :call_king,
         taker: taker,
         contract: contract,
         decisions: next_dec
     }, [{:public, {:contract_set, taker, contract}}]}
  end

  defp finish_bidding(%{highest_bid: {taker, contract}} = state, decisions) do
    enter_chien_or_play(%{state | taker: taker, contract: contract}, decisions)
  end

  defp apply_call_king(state, taker, called_card, decisions) do
    partner = find_card_holder(state, called_card)
    revealed? = partner == taker
    seq = state.seq + 1

    updated = %{
      state
      | called_card: called_card,
        partner: partner,
        partner_revealed?: revealed?,
        seq: seq
    }

    {next, events} = enter_chien_or_play(updated, decisions)
    {next, [{:public, {:called_king, taker, called_card}} | events]}
  end

  defp enter_chien_or_play(%{taker: taker, contract: contract} = state, decisions)
       when contract in [:prise, :garde] do
    chien = Zones.items(state.zones, :chien)

    zones =
      state.zones
      |> Zones.put(:chien, :public, [])
      |> Zones.update({:hand, taker}, &sort_hand(&1 ++ chien))

    hand = Zones.items(zones, {:hand, taker})
    need = state.ecart_size

    next_dec =
      Decisions.ask(decisions, taker, :discard_ecart,
        options: fn chosen -> valid_ecart?(chosen, hand, need) end,
        since: state.seq
      )

    {%{state | phase: :ecart, revealed_chien: chien, zones: zones, decisions: next_dec},
     [{:public, {:chien_revealed, chien}}, {:private, taker, {:chien_taken, chien}}]}
  end

  defp enter_chien_or_play(%{contract: contract} = state, decisions) do
    chien = Zones.items(state.zones, :chien)
    zones = Zones.put(state.zones, :chien, :hidden, [])
    taker_pile = if contract == :garde_sans, do: chien, else: []
    defense_pile = if contract == :garde_contre, do: chien, else: []
    leader = hd(state.ordered_seats)
    turns = Turns.focus(state.turns, leader)
    legal = Zones.items(zones, {:hand, leader})
    next_dec = Decisions.ask(decisions, leader, :play_card, options: legal, since: state.seq)

    {%{
       state
       | phase: :playing,
         zones: zones,
         taker_pile: taker_pile,
         defense_pile: defense_pile,
         turns: turns,
         decisions: next_dec
     }, [{:public, {:contract_set, state.taker, contract}}]}
  end

  defp apply_ecart(state, taker, discards, decisions) do
    zones = Zones.update(state.zones, {:hand, taker}, &(&1 -- discards))
    leader = hd(state.ordered_seats)
    turns = Turns.focus(state.turns, leader)
    seq = state.seq + 1
    legal = Zones.items(zones, {:hand, leader})
    next_dec = Decisions.ask(decisions, leader, :play_card, options: legal, since: seq)

    {%{
       state
       | phase: :playing,
         zones: zones,
         taker_pile: state.taker_pile ++ discards,
         turns: turns,
         decisions: next_dec,
         seq: seq
     }, [{:public, :ecart_set}, {:private, taker, {:ecart_kept, discards}}]}
  end

  defp apply_play(state, id, card, decisions) do
    {:ok, zones} = Zones.move(state.zones, {:hand, id}, :trick, card)
    trick = state.trick ++ [{id, card}]
    revealed? = state.partner_revealed? or card == state.called_card
    seq = state.seq + 1

    if length(trick) == length(state.seats) do
      finish_trick(
        %{
          state
          | zones: zones,
            trick: trick,
            revealed_chien: nil,
            partner_revealed?: revealed?,
            seq: seq
        },
        decisions
      )
    else
      turns = Turns.advance(state.turns)
      next = Turns.current(turns)
      legal = legal_tarot_plays(Zones.items(zones, {:hand, next}), trick)
      next_dec = Decisions.ask(decisions, next, :play_card, options: legal, since: seq)

      {%{
         state
         | zones: zones,
           trick: trick,
           revealed_chien: nil,
           just_finished_trick: nil,
           partner_revealed?: revealed?,
           turns: turns,
           decisions: next_dec,
           seq: seq
       }, [{:public, {:played, id, card}}, {:public, :card_snap}]}
    end
  end

  defp finish_trick(state, decisions) do
    {winner, _card} = Tricks.winner(state.trick, trump: :trump, exempt_suits: [:excuse])
    attack_seats = attack_team(state.taker, state.partner)
    {taker_add, def_add} = partition_trick(state.trick, winner, attack_seats)
    taker_pile = state.taker_pile ++ taker_add
    defense_pile = state.defense_pile ++ def_add
    trick_num = state.trick_number + 1
    tricks_won = Map.update!(state.tricks_won, winner, &(&1 + 1))
    attack_won? = winner in attack_seats
    taker_tricks = state.taker_tricks + if(attack_won?, do: 1, else: 0)
    defense_tricks = state.defense_tricks + if(attack_won?, do: 0, else: 1)
    finished = %{book: trick_num, plays: state.trick, winner: winner}
    zones = Zones.put(state.zones, :trick, :public, [])
    turns = Turns.focus(state.turns, winner)
    remaining = Zones.items(zones, {:hand, winner})

    if remaining == [] do
      petit_bonus =
        if state.petit_au_bout?,
          do: petit_au_bout_side(state.trick, winner, attack_seats),
          else: nil

      deltas = score_hand(state, taker_pile, petit_bonus)
      scores = Map.merge(state.scores, deltas, fn _k, prev, delta -> prev + delta end)

      {%{
         state
         | phase: :hand_over,
           zones: zones,
           trick: [],
           trick_number: trick_num,
           tricks_won: tricks_won,
           taker_tricks: taker_tricks,
           defense_tricks: defense_tricks,
           just_finished_trick: finished,
           taker_pile: taker_pile,
           defense_pile: defense_pile,
           petit_au_bout: petit_bonus,
           scores: scores,
           decisions: decisions
       }, [{:public, {:trick_won, winner}}, {:public, {:hand_scored, scores}}]}
    else
      next_dec =
        Decisions.ask(decisions, winner, :play_card, options: remaining, since: state.seq)

      {%{
         state
         | zones: zones,
           trick: [],
           trick_number: trick_num,
           tricks_won: tricks_won,
           taker_tricks: taker_tricks,
           defense_tricks: defense_tricks,
           just_finished_trick: finished,
           taker_pile: taker_pile,
           defense_pile: defense_pile,
           turns: turns,
           decisions: next_dec
       }, [{:public, {:trick_won, winner}}, {:public, :trick_sweep}]}
    end
  end

  defp partition_trick(trick, winner, attack_seats) do
    Enum.reduce(trick, {[], []}, fn {seat, card}, {t_acc, d_acc} ->
      owner = if card.suit == :excuse, do: seat, else: winner
      if owner in attack_seats, do: {[card | t_acc], d_acc}, else: {t_acc, [card | d_acc]}
    end)
  end

  defp attack_team(taker, nil), do: [taker]
  defp attack_team(taker, taker), do: [taker]
  defp attack_team(taker, partner), do: [taker, partner]

  defp petit_au_bout_side(trick, winner, attack_seats) do
    has_petit? = Enum.any?(trick, fn {_s, c} -> c == %{suit: :trump, rank: 1} end)

    cond do
      not has_petit? -> nil
      winner in attack_seats -> :attack
      true -> :defense
    end
  end

  defp callable_partner_cards(hand) do
    kings = Enum.map(@suits, &%{suit: &1, rank: :king})

    if Enum.all?(kings, &(&1 in hand)) do
      Enum.map(@suits, &%{suit: &1, rank: :queen})
    else
      kings
    end
  end

  defp find_card_holder(state, card) do
    Enum.find(state.seats, fn seat -> card in Zones.items(state.zones, {:hand, seat}) end)
  end

  defp legal_tarot_plays(hand, trick) do
    Tricks.legal_plays(hand, trick,
      trump: :trump,
      must_trump?: true,
      must_overtrump?: true,
      exempt_suits: [:excuse]
    )
  end

  defp valid_ecart?(chosen, hand, need) when is_list(chosen) do
    length(chosen) == need and
      length(Enum.uniq(chosen)) == need and
      Enum.all?(chosen, &(&1 in hand and discardable_ecart?(&1)))
  end

  defp valid_ecart?(_chosen, _hand, _need), do: false

  defp discardable_ecart?(%{suit: :excuse}), do: false
  defp discardable_ecart?(%{suit: :trump}), do: false
  defp discardable_ecart?(%{rank: :king}), do: false
  defp discardable_ecart?(_card), do: true

  defp score_hand(state, taker_pile, petit_bonus) do
    oudlers = Enum.count(taker_pile, &oudler?/1)
    points = div(Enum.reduce(taker_pile, 0, &(half_points(&1) + &2)), 2)
    diff = points - target_points(oudlers)
    mult = Map.fetch!(@bid_multiplier, state.contract)
    base = (25 + abs(diff)) * mult
    signed = if diff >= 0, do: base, else: -base
    petit_delta = petit_bonus_points(petit_bonus, mult)
    unit = signed + petit_delta
    distribute_scores(state.seats, state.taker, state.partner, unit)
  end

  defp petit_bonus_points(:attack, mult), do: 10 * mult
  defp petit_bonus_points(:defense, mult), do: -10 * mult
  defp petit_bonus_points(nil, _mult), do: 0

  defp distribute_scores(seats, taker, partner, unit)
       when length(seats) == 5 and partner != nil and partner != taker do
    Map.new(seats, fn
      ^taker -> {taker, unit * 2}
      ^partner -> {partner, unit}
      other -> {other, -unit}
    end)
  end

  defp distribute_scores(seats, taker, _partner, unit) do
    defenders = length(seats) - 1

    Map.new(seats, fn seat ->
      if seat == taker, do: {seat, unit * defenders}, else: {seat, -unit}
    end)
  end

  defp rotate_seats(seats, 0), do: seats

  defp rotate_seats(seats, offset) do
    {head, tail} = Enum.split(seats, rem(offset, length(seats)))
    tail ++ head
  end

  defp sort_hand(cards) do
    Enum.sort_by(cards, fn c ->
      {Map.get(@suit_order, c.suit, 9), -Tricks.rank_value(c.rank)}
    end)
  end
end
