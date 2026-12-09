defmodule ParlorTabletop.Games.ChineseMahjong do
  @moduledoc """
  4-player Chinese Mahjong (Classical / MCR-inspired) built on `Cauldron.Parlor`.

  Uses the full 144-tile Chinese set including 8 Flower and Season bonus tiles
  (Plum, Orchid, Chrysanthemum, Bamboo, Spring, Summer, Autumn, Winter) that are
  automatically exposed upon draw with replacement draws from the rear of the wall.
  No Riichi or Furiten — scores via classic Chinese Fan combinations (Flowers, Dragons,
  Winds, All Pungs, Half/Full Flush, Seven Pairs, Self-Drawn).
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
  @starting_points 1_000

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :chinese_mahjong,
      name: "Chinese Mahjong (144 Tiles)",
      tagline: "Classical 144-tile Chinese Mahjong with 8 Flower & Season tiles and Fan scoring",
      seats: 4,
      genre: :tile,
      tags: [:tiles, :chinese, :mahjong, :flowers],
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
    {tiles, rng} = Deck.shuffle(Deck.mahjong() ++ Engine.flower_tiles(), rng)
    {h1, live} = Enum.split(tiles, 14)
    {h2, live} = Enum.split(live, 13)
    {h3, live} = Enum.split(live, 13)
    {h4, wall} = Enum.split(live, 13)

    zones =
      Zones.new()
      |> Zones.put(:wall, :hidden, wall)
      |> put_seat_zones({:seat, 1}, h1)
      |> put_seat_zones({:seat, 2}, h2)
      |> put_seat_zones({:seat, 3}, h3)
      |> put_seat_zones({:seat, 4}, h4)
      |> replace_initial_flowers()

    first = {:seat, 1}
    hand1 = Zones.items(zones, {:hand, first})
    opts1 = if Engine.winning_hand?(hand1), do: [:tsumo | hand1], else: hand1

    %{
      ruleset: :chinese,
      phase: :discard,
      round_wind: :east,
      round_number: 1,
      seat_winds: @seat_winds,
      scores: Map.new(@seats, &{&1, @starting_points}),
      zones: zones,
      turns: Turns.new(@seats),
      decisions: Decisions.ask(Decisions.new(), first, :discard, options: opts1, since: 1),
      claims: Queue.new(:priority),
      pending_discard: nil,
      winner: nil,
      win_details: nil,
      seq: 1,
      rng: rng
    }
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :discard} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, :tsumo, decisions} ->
        finish_win(state, id, :tsumo, nil, decisions)

      {:ok, tile, decisions} ->
        apply_discard(state, id, tile, decisions)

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
      ruleset: :chinese,
      phase: state.phase,
      round_wind: state.round_wind,
      round_number: state.round_number,
      seat_winds: state.seat_winds,
      scores: state.scores,
      turn: Turns.current(state.turns),
      winner: state.winner,
      win_details: state.win_details,
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :mahjong,
      ruleset: :chinese,
      phase: state.phase,
      round_wind: state.round_wind,
      round_number: state.round_number,
      seat: id,
      seat_wind: Map.get(state.seat_winds, id),
      seat_winds: state.seat_winds,
      scores: state.scores,
      turn: Turns.current(state.turns),
      winner: state.winner,
      win_details: state.win_details,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  defp put_seat_zones(zones, seat, hand) do
    zones
    |> Zones.put({:hand, seat}, {:owner, seat}, Engine.sort_tiles(hand))
    |> Zones.put({:river, seat}, :public, [])
    |> Zones.put({:melds, seat}, :public, [])
    |> Zones.put({:flowers, seat}, :public, [])
  end

  defp replace_initial_flowers(zones) do
    Enum.reduce(@seats, zones, &replace_seat_flowers(&2, &1))
  end

  defp replace_seat_flowers(zones, seat) do
    hand = Zones.items(zones, {:hand, seat})
    {flowers, keep} = Enum.split_with(hand, &Engine.bonus_tile?/1)

    if flowers == [] do
      zones
    else
      wall = Zones.items(zones, :wall)
      {replacements, rest_wall} = Enum.split(wall, length(flowers))

      zones
      |> Zones.put(:wall, :hidden, rest_wall)
      |> Zones.update({:flowers, seat}, &(&1 ++ flowers))
      |> Zones.put({:hand, seat}, {:owner, seat}, Engine.sort_tiles(keep ++ replacements))
      |> replace_seat_flowers(seat)
    end
  end

  defp apply_discard(state, id, tile, decisions) do
    {:ok, zones} = Zones.move(state.zones, {:hand, id}, {:river, id}, tile)
    seq = state.seq + 1
    claimants = collect_claimants(zones, id, tile)

    if claimants == [] do
      draw_next(
        %{state | zones: zones, seq: seq},
        decisions,
        [{:public, {:discarded, id, tile}}, {:public, :tile_clack}]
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
       }, [{:public, {:discarded, id, tile}}, {:public, :tile_clack}]}
    end
  end

  defp collect_claimants(zones, discarder, tile) do
    for seat <- @seats,
        seat != discarder,
        hand = Zones.items(zones, {:hand, seat}),
        opts = available_claims(hand, tile, seat, discarder),
        opts != [] do
      {seat, opts}
    end
  end

  defp available_claims(hand, discard, seat, discarder) do
    key = Engine.tile_key(discard)
    same_count = Enum.count(hand, &(Engine.tile_key(&1) == key))

    []
    |> then(&if(Engine.winning_hand?(hand ++ [discard]), do: [:ron | &1], else: &1))
    |> then(&if(same_count >= 2, do: [:pon | &1], else: &1))
    |> then(
      &if(next_seat(discarder) == seat and can_chi?(hand, discard), do: [:chi | &1], else: &1)
    )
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
    flowers = Zones.items(state.zones, {:flowers, winner})

    eval =
      Engine.score_chinese(%{
        hand: winning_hand,
        melds: melds,
        flowers: flowers,
        win_kind: win_kind,
        seat_wind: Map.fetch!(state.seat_winds, winner),
        round_wind: state.round_wind
      })

    scores = settle_points(state.scores, winner, win_kind, ron_info, eval.points)

    details = %{
      winner: winner,
      win_kind: win_kind,
      from: if(ron_info, do: elem(ron_info, 0), else: nil),
      winning_hand: winning_hand,
      melds: melds,
      flowers: flowers,
      yaku: Enum.map(eval.yaku, fn {label, fan} -> %{name: label, value: fan} end),
      fan: eval.fan,
      points: eval.points
    }

    {%{
       state
       | phase: :hand_over,
         winner: winner,
         win_details: details,
         scores: scores,
         pending_discard: nil,
         decisions: decisions
     }, [{:public, {win_kind, winner}}, {:public, :call_gong}]}
  end

  defp settle_points(scores, winner, :ron, {discarder, _tile}, points) do
    scores
    |> Map.update!(winner, &(&1 + points))
    |> Map.update!(discarder, &(&1 - points))
  end

  defp settle_points(scores, winner, :tsumo, _ron_info, points) do
    each = div(points, 3)

    Enum.reduce(@seats, scores, fn seat, acc ->
      if seat == winner,
        do: Map.update!(acc, seat, &(&1 + each * 3)),
        else: Map.update!(acc, seat, &(&1 - each))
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
    turns = Turns.advance(state.turns)
    seat = Turns.current(turns)
    draw_non_flower(%{state | turns: turns}, seat, decisions, events)
  end

  defp draw_non_flower(state, seat, decisions, events) do
    case Zones.items(state.zones, :wall) do
      [] ->
        {%{
           state
           | phase: :exhaustive_draw,
             win_details: %{winner: nil, win_kind: :exhaustive_draw, yaku: [], points: 0},
             decisions: decisions
         }, events ++ [{:public, :exhaustive_draw}]}

      [drawn | rest] ->
        zones = Zones.put(state.zones, :wall, :hidden, rest)
        handle_drawn_tile(%{state | zones: zones}, seat, drawn, decisions, events)
    end
  end

  defp handle_drawn_tile(state, seat, drawn, decisions, events) do
    if Engine.bonus_tile?(drawn) do
      zones = Zones.update(state.zones, {:flowers, seat}, &(&1 ++ [drawn]))

      draw_non_flower(
        %{state | zones: zones},
        seat,
        decisions,
        events ++ [{:public, {:flower, seat, drawn}}, {:public, :score_chime}]
      )
    else
      zones = Zones.update(state.zones, {:hand, seat}, &Engine.sort_tiles(&1 ++ [drawn]))
      hand = Zones.items(zones, {:hand, seat})
      options = if Engine.winning_hand?(hand), do: [:tsumo | hand], else: hand
      next_dec = Decisions.ask(decisions, seat, :discard, options: options, since: state.seq)

      {%{state | phase: :discard, zones: zones, decisions: next_dec},
       events ++ [{:private, seat, {:drew, drawn}}]}
    end
  end

  defp next_seat({:seat, n}), do: {:seat, rem(n, 4) + 1}

  defp can_chi?(hand, %{suit: suit, value: v}) when suit in [:man, :pin, :sou],
    do: Engine.find_chi_pair(hand, suit, v) != []

  defp can_chi?(_hand, _tile), do: false
end
