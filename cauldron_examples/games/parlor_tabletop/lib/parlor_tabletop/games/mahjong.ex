defmodule ParlorTabletop.Games.Mahjong do
  @moduledoc """
  4-player Japanese Riichi Mahjong built on `Cauldron.Parlor`.

  Implements the 136-tile wall + 14-tile dead wall with Dora indicator, 25,000-point
  starting stacks, East/South/West/North seat winds, closed-hand Tenpai Riichi declarations
  (with 1,000-point tenbou sticks and sideways discard markers), Yaku + Dora Han scoring,
  Tenpai/Noten exhaustive-draw payouts, and `Ron > Pon > Chi` priority claim windows.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Queue, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}
  alias ParlorTabletop.Games.Mahjong.Engine

  @seats [{:seat, 1}, {:seat, 2}, {:seat, 3}, {:seat, 4}]
  @seat_winds %{
    {:seat, 1} => :east,
    {:seat, 2} => :south,
    {:seat, 3} => :west,
    {:seat, 4} => :north
  }
  @claim_priority %{ron: 30, pon: 20, chi: 10}
  @starting_points 25_000
  @riichi_bet 1_000

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :mahjong,
      name: "Riichi Mahjong (Japanese)",
      tagline: "136 ivory tiles, Dora, Riichi tenbou bets, Yaku scoring, and Ron/Pon/Chi claims",
      seats: 4,
      genre: :tile,
      tags: [:tiles, :japanese, :riichi, :mahjong],
      theme: :emerald_felt
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    {__MODULE__, sources: [:input, :decisions], game_opts: [seed: seed]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_answer(view, decision), do: Engine.choose_bot_answer(view, decision)

  @impl Cauldron.Game
  def init(opts) do
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    {tiles, rng} = Deck.shuffle(Deck.mahjong(), rng)
    {dead_wall, live} = Enum.split(tiles, 14)
    {h1, live} = Enum.split(live, 14)
    {h2, live} = Enum.split(live, 13)
    {h3, live} = Enum.split(live, 13)
    {h4, wall} = Enum.split(live, 13)

    zones =
      Zones.new()
      |> Zones.put(:wall, :hidden, wall)
      |> Zones.put(:dead_wall, :hidden, dead_wall)
      |> Zones.put(:dora_indicators, :public, Enum.take(dead_wall, 1))
      |> put_seat_zones({:seat, 1}, h1)
      |> put_seat_zones({:seat, 2}, h2)
      |> put_seat_zones({:seat, 3}, h3)
      |> put_seat_zones({:seat, 4}, h4)

    state = %{
      ruleset: :riichi,
      phase: :discard,
      round_wind: :east,
      round_number: 1,
      honba: 0,
      seat_winds: @seat_winds,
      scores: Map.new(@seats, &{&1, @starting_points}),
      riichi_sticks: 0,
      riichi_tile_index: %{},
      zones: zones,
      turns: Turns.new(@seats),
      decisions: Decisions.new(),
      claims: Queue.new(:priority),
      pending_discard: nil,
      riichi: MapSet.new(),
      winner: nil,
      win_details: nil,
      seq: 1,
      rng: rng
    }

    first = {:seat, 1}
    opts1 = discard_options(state, first, List.last(h1))

    %{
      state
      | decisions: Decisions.ask(state.decisions, first, :discard, options: opts1, since: 1)
    }
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :discard} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, {:riichi, tile}, decisions} ->
        apply_riichi_discard(state, id, tile, decisions)

      {:ok, :tsumo, decisions} ->
        finish_win(state, id, :tsumo, nil, decisions)

      {:ok, tile, decisions} ->
        apply_discard(state, id, tile, decisions, [])

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :claim_window} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, :pass, decisions} ->
        finish_claim_if_ready(%{state | decisions: decisions})

      {:ok, claim_kind, decisions} ->
        prio = Map.fetch!(@claim_priority, claim_kind)
        claims = Queue.push(state.claims, {id, claim_kind}, prio)
        finish_claim_if_ready(%{state | claims: claims, decisions: decisions})

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :mahjong,
      ruleset: :riichi,
      phase: state.phase,
      round_wind: state.round_wind,
      round_number: state.round_number,
      honba: state.honba,
      seat_winds: state.seat_winds,
      scores: state.scores,
      riichi_sticks: state.riichi_sticks,
      riichi_tile_index: state.riichi_tile_index,
      turn: Turns.current(state.turns),
      riichi: MapSet.to_list(state.riichi),
      winner: state.winner,
      win_details: state.win_details,
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :mahjong,
      ruleset: :riichi,
      phase: state.phase,
      round_wind: state.round_wind,
      round_number: state.round_number,
      seat: id,
      seat_wind: Map.get(state.seat_winds, id),
      seat_winds: state.seat_winds,
      scores: state.scores,
      riichi_sticks: state.riichi_sticks,
      turn: Turns.current(state.turns),
      riichi: MapSet.to_list(state.riichi),
      winner: state.winner,
      win_details: state.win_details,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  @doc "Checks whether `tiles` forms a standard winning hand or Seven Pairs."
  @spec winning_hand?([map()]) :: boolean()
  def winning_hand?(tiles), do: Engine.winning_hand?(tiles)

  @doc "Returns legal out-of-turn claims (`:ron`, `:pon`, `:chi`) for `seat` on `discard`."
  @spec available_claims([map()], map(), term(), term()) :: [:ron | :pon | :chi]
  def available_claims(hand, discard, seat, discarder) do
    available_claims(hand, discard, seat, discarder, false)
  end

  defp available_claims(hand, discard, seat, discarder, in_riichi?) do
    key = Engine.tile_key(discard)
    same_count = Enum.count(hand, &(Engine.tile_key(&1) == key))

    []
    |> then(&if(Engine.winning_hand?(hand ++ [discard]), do: [:ron | &1], else: &1))
    |> then(&if(not in_riichi? and same_count >= 2, do: [:pon | &1], else: &1))
    |> then(
      &if(
        not in_riichi? and next_seat(discarder) == seat and can_chi?(hand, discard),
        do: [:chi | &1],
        else: &1
      )
    )
  end

  defp put_seat_zones(zones, seat, hand) do
    zones
    |> Zones.put({:hand, seat}, {:owner, seat}, Engine.sort_tiles(hand))
    |> Zones.put({:river, seat}, :public, [])
    |> Zones.put({:melds, seat}, :public, [])
  end

  defp apply_riichi_discard(state, id, tile, decisions) do
    river_len = length(Zones.items(state.zones, {:river, id}))

    updated = %{
      state
      | riichi: MapSet.put(state.riichi, id),
        riichi_sticks: state.riichi_sticks + 1,
        riichi_tile_index: Map.put(state.riichi_tile_index, id, river_len),
        scores: Map.update!(state.scores, id, &(&1 - @riichi_bet))
    }

    apply_discard(updated, id, tile, decisions, [{:public, {:riichi, id}}, {:public, :call_gong}])
  end

  defp apply_discard(state, id, tile, decisions, extra_events) do
    {:ok, zones} = Zones.move(state.zones, {:hand, id}, {:river, id}, tile)
    seq = state.seq + 1
    claimants = collect_claimants(state, zones, id, tile)

    if claimants == [] do
      draw_next(
        %{state | zones: zones, seq: seq},
        decisions,
        extra_events ++ [{:public, {:discarded, id, tile}}, {:public, :tile_clack}]
      )
    else
      claim_decisions =
        Enum.reduce(claimants, decisions, fn {seat, opts}, acc ->
          Decisions.ask(acc, seat, :claim, options: opts ++ [:pass], since: seq)
        end)

      {%{
         state
         | phase: :claim_window,
           zones: zones,
           decisions: claim_decisions,
           claims: Queue.new(:priority),
           pending_discard: {id, tile},
           seq: seq
       }, extra_events ++ [{:public, {:discarded, id, tile}}, {:public, :tile_clack}]}
    end
  end

  defp collect_claimants(state, zones, discarder, tile) do
    for seat <- @seats,
        seat != discarder,
        hand = Zones.items(zones, {:hand, seat}),
        in_riichi? = MapSet.member?(state.riichi, seat),
        opts = available_claims(hand, tile, seat, discarder, in_riichi?),
        opts != [] do
      {seat, opts}
    end
  end

  defp finish_claim_if_ready(%{decisions: decisions} = state) do
    if Decisions.any_open?(decisions) do
      {state, []}
    else
      resolve_claim_queue(state)
    end
  end

  defp resolve_claim_queue(state) do
    case Queue.pop(state.claims) do
      :empty ->
        draw_next(%{state | phase: :discard, pending_discard: nil}, state.decisions, [])

      {:ok, {winner, :ron}, _rest} ->
        {discarder, tile} = state.pending_discard
        finish_win(state, winner, :ron, {discarder, tile}, Decisions.new())

      {:ok, {claimer, kind}, _rest} ->
        apply_meld_claim(state, claimer, kind)
    end
  end

  defp finish_win(state, winner, win_kind, ron_info, decisions) do
    hand = Zones.items(state.zones, {:hand, winner})
    winning_hand = if ron_info, do: Engine.sort_tiles(hand ++ [elem(ron_info, 1)]), else: hand
    melds = Zones.items(state.zones, {:melds, winner})
    dora_indicators = Zones.items(state.zones, :dora_indicators)

    eval =
      Engine.score_riichi(%{
        hand: winning_hand,
        melds: melds,
        riichi?: MapSet.member?(state.riichi, winner),
        win_kind: win_kind,
        seat_wind: Map.fetch!(state.seat_winds, winner),
        round_wind: state.round_wind,
        dealer?: Map.fetch!(state.seat_winds, winner) == :east,
        dora_indicators: dora_indicators
      })

    pot = state.riichi_sticks * @riichi_bet
    scores = settle_win_points(state.scores, winner, win_kind, ron_info, eval.points, pot)

    details = %{
      winner: winner,
      win_kind: win_kind,
      from: if(ron_info, do: elem(ron_info, 0), else: nil),
      winning_hand: winning_hand,
      melds: melds,
      yaku: Enum.map(eval.yaku, fn {label, han} -> %{name: label, value: han} end),
      dora: eval.dora,
      han: eval.han,
      points: eval.points + pot
    }

    next = %{
      state
      | phase: :hand_over,
        winner: winner,
        win_details: details,
        scores: scores,
        riichi_sticks: 0,
        pending_discard: nil,
        decisions: decisions
    }

    {next, [{:public, {win_kind, winner}}, {:public, :call_gong}]}
  end

  defp settle_win_points(scores, winner, :ron, {discarder, _tile}, points, pot) do
    scores
    |> Map.update!(winner, &(&1 + points + pot))
    |> Map.update!(discarder, &(&1 - points))
  end

  defp settle_win_points(scores, winner, :tsumo, _ron_info, points, pot) do
    each = div(points, 3)

    Enum.reduce(@seats, scores, fn seat, acc ->
      if seat == winner do
        Map.update!(acc, seat, &(&1 + each * 3 + pot))
      else
        Map.update!(acc, seat, &(&1 - each))
      end
    end)
  end

  defp apply_meld_claim(state, claimer, kind) do
    {discarder, tile} = state.pending_discard
    zones = Zones.update(state.zones, {:river, discarder}, &List.delete(&1, tile))
    {meld_tiles, zones} = extract_meld(zones, claimer, tile, kind)
    zones = Zones.update(zones, {:melds, claimer}, &(&1 ++ [{kind, meld_tiles}]))
    seq = state.seq + 1
    turns = Turns.focus(state.turns, claimer)
    hand = Zones.items(zones, {:hand, claimer})
    decisions = Decisions.ask(Decisions.new(), claimer, :discard, options: hand, since: seq)

    {%{
       state
       | phase: :discard,
         zones: zones,
         turns: turns,
         decisions: decisions,
         claims: Queue.new(:priority),
         pending_discard: nil,
         seq: seq
     }, [{:public, {:claimed, claimer, kind, meld_tiles}}, {:public, :call_gong}]}
  end

  defp extract_meld(zones, claimer, tile, :pon) do
    hand = Zones.items(zones, {:hand, claimer})
    key = Engine.tile_key(tile)
    matches = hand |> Enum.filter(&(Engine.tile_key(&1) == key)) |> Enum.take(2)
    {matches ++ [tile], Zones.update(zones, {:hand, claimer}, &(&1 -- matches))}
  end

  defp extract_meld(zones, claimer, %{suit: suit, value: v} = tile, :chi) do
    hand = Zones.items(zones, {:hand, claimer})
    pair = Engine.find_chi_pair(hand, suit, v)
    {pair ++ [tile], Zones.update(zones, {:hand, claimer}, &(&1 -- pair))}
  end

  defp draw_next(state, decisions, events) do
    case Zones.items(state.zones, :wall) do
      [] ->
        finish_exhaustive_draw(state, decisions, events)

      [drawn | rest] ->
        turns = Turns.advance(state.turns)
        seat = Turns.current(turns)

        zones =
          state.zones
          |> Zones.put(:wall, :hidden, rest)
          |> Zones.update({:hand, seat}, &Engine.sort_tiles(&1 ++ [drawn]))

        next = %{state | phase: :discard, zones: zones, turns: turns}
        options = discard_options(next, seat, drawn)
        next_dec = Decisions.ask(decisions, seat, :discard, options: options, since: state.seq)

        {%{next | decisions: next_dec}, events ++ [{:private, seat, {:drew, drawn}}]}
    end
  end

  defp discard_options(state, seat, drawn) do
    hand = Zones.items(state.zones, {:hand, seat})
    melds = Zones.items(state.zones, {:melds, seat})
    in_riichi? = MapSet.member?(state.riichi, seat)
    wall_len = length(Zones.items(state.zones, :wall))

    base = if in_riichi? and drawn != nil, do: [drawn], else: hand
    base = if Engine.winning_hand?(hand), do: [:tsumo | base], else: base

    if can_declare_riichi?(in_riichi?, melds, Map.fetch!(state.scores, seat), wall_len) do
      riichi_opts = Enum.map(Engine.riichi_discards(hand), &{:riichi, &1})
      riichi_opts ++ base
    else
      base
    end
  end

  defp can_declare_riichi?(false, [], score, wall_len)
       when score >= @riichi_bet and wall_len >= 4,
       do: true

  defp can_declare_riichi?(_in_riichi?, _melds, _score, _wall_len), do: false

  defp finish_exhaustive_draw(state, decisions, events) do
    tenpai_seats = Enum.filter(@seats, &Engine.tenpai?(Zones.items(state.zones, {:hand, &1})))
    scores = settle_noten_payments(state.scores, tenpai_seats)

    details = %{
      winner: nil,
      win_kind: :exhaustive_draw,
      tenpai_seats: tenpai_seats,
      yaku: [],
      points: 0
    }

    {%{
       state
       | phase: :exhaustive_draw,
         scores: scores,
         win_details: details,
         decisions: decisions
     }, events ++ [{:public, :exhaustive_draw}]}
  end

  defp settle_noten_payments(scores, tenpai) when length(tenpai) in [1, 2, 3] do
    noten = @seats -- tenpai
    gain = div(3_000, length(tenpai))
    loss = div(3_000, length(noten))

    Enum.reduce(@seats, scores, fn seat, acc ->
      if seat in tenpai,
        do: Map.update!(acc, seat, &(&1 + gain)),
        else: Map.update!(acc, seat, &(&1 - loss))
    end)
  end

  defp settle_noten_payments(scores, _tenpai), do: scores

  defp next_seat({:seat, n}), do: {:seat, rem(n, 4) + 1}

  defp can_chi?(hand, %{suit: suit, value: v}) when suit in [:man, :pin, :sou],
    do: Engine.find_chi_pair(hand, suit, v) != []

  defp can_chi?(_hand, _tile), do: false
end
