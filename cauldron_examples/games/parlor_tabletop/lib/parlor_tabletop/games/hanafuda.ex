defmodule ParlorTabletop.Games.Hanafuda do
  @moduledoc """
  Traditional Japanese Hanafuda (*Koi-Koi*) built on `Cauldron.Parlor`.

  48 flower cards across 12 months. Each seat holds a private 8-card hand while the TV
  displays the shared central field, 3D deck, and categorized captured trays. Forming or
  upgrading any traditional *Yaku* triggers *"Koi-Koi!"* (push your luck) vs. *"Shobu!"*
  (bank points) across multi-round matches.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}

  @seats [{:seat, 1}, {:seat, 2}]

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :hanafuda,
      name: "Hanafuda — Koi-Koi",
      tagline: "48 illustrated Japanese flower cards with push-your-luck Yaku scoring",
      seats: 2,
      genre: :card,
      tags: [:cards, :japanese, :traditional],
      theme: :kyoto_cedar,
      options: [
        %{
          key: :max_rounds,
          label: "Match Length",
          choices: [
            %{value: 3, label: "3 Rounds"},
            %{value: 6, label: "6 Rounds"},
            %{value: 12, label: "12 Rounds"}
          ],
          default: 6
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    game_options = Keyword.get(opts, :game_options, %{})
    max_rounds = Map.get(game_options, :max_rounds, 6)
    {__MODULE__, sources: [:input, :decisions], game_opts: [seed: seed, max_rounds: max_rounds]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_answer(_view, %{kind: :koi_koi}), do: :shobu

  def bot_answer(view, %{kind: :play_card, options: options}) do
    field_months =
      view.zones
      |> Map.get(:field, %{items: []})
      |> Map.get(:items, [])
      |> MapSet.new(& &1.month)

    matching = Enum.filter(options, &MapSet.member?(field_months, &1.month))
    Enum.max_by(if(matching == [], do: options, else: matching), &card_priority/1)
  end

  @impl Cauldron.Game
  def init(opts) do
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    max_rounds = Keyword.get(opts, :max_rounds, 6)

    deal_round(%{
      scores: Map.new(@seats, &{&1, 0}),
      hand_number: 1,
      max_rounds: max_rounds,
      leader: {:seat, 1},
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
      {:ok, card, decisions} -> play_turn(state, id, card, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :koi_koi} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, choice, decisions} -> resolve_koi_koi(state, id, choice, decisions)
      {:error, reason} -> {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  def handle_event(%{phase: :hand_over} = state, {:decide, _id, :next_hand})
      when state.hand_number < state.max_rounds do
    next_leader = state.winner || other_seat(state.leader)

    next =
      deal_round(%{
        scores: state.scores,
        hand_number: state.hand_number + 1,
        max_rounds: state.max_rounds,
        leader: next_leader,
        seq: state.seq,
        rng: state.rng
      })

    {next, [{:public, {:next_hand, next.hand_number}}]}
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :hanafuda,
      phase: state.phase,
      hand_number: state.hand_number,
      max_rounds: state.max_rounds,
      can_continue: state.phase == :hand_over and state.hand_number < state.max_rounds,
      turn: Turns.current(state.turns),
      winner: state.winner,
      match_winner: match_winner(state),
      scores: state.scores,
      koi_called?: state.koi_called?,
      pending_yaku: state.pending_yaku,
      round_result: state.round_result,
      yaku_progress: build_yaku_progress(state.zones),
      last_action: state.last_action,
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :hanafuda,
      phase: state.phase,
      hand_number: state.hand_number,
      max_rounds: state.max_rounds,
      can_continue: state.phase == :hand_over and state.hand_number < state.max_rounds,
      seat: id,
      turn: Turns.current(state.turns),
      winner: state.winner,
      match_winner: match_winner(state),
      scores: state.scores,
      koi_called?: state.koi_called?,
      pending_yaku: state.pending_yaku,
      round_result: state.round_result,
      yaku_progress: build_yaku_progress(state.zones),
      last_action: state.last_action,
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  @doc "Detects all completed traditional Koi-Koi *Yaku* in `captured`, returning `{total_points, [yaku_names]}`."
  @spec evaluate_yaku([map()]) :: {non_neg_integer(), [atom()]}
  def evaluate_yaku(captured) do
    yaku =
      brights_yaku(captured) ++
        inoshikacho_yaku(captured) ++
        viewing_yaku(captured) ++
        ribbon_set_yaku(captured) ++
        count_yaku(captured)

    total = Enum.reduce(yaku, 0, fn {_name, pts}, acc -> acc + pts end)
    {total, Enum.map(yaku, &elem(&1, 0))}
  end

  defp deal_round(base) do
    {cards, rng} = Deck.shuffle(Deck.hanafuda(), base.rng)
    {h1, rest} = Enum.split(cards, 8)
    {h2, rest} = Enum.split(rest, 8)
    {field, deck} = Enum.split(rest, 8)
    seq = base.seq + 1

    zones =
      Zones.new()
      |> Zones.put(:deck, :hidden, deck)
      |> Zones.put(:field, :public, field)
      |> Zones.put({:hand, {:seat, 1}}, {:owner, {:seat, 1}}, sort_hana(h1))
      |> Zones.put({:hand, {:seat, 2}}, {:owner, {:seat, 2}}, sort_hana(h2))
      |> Zones.put({:captured, {:seat, 1}}, :public, [])
      |> Zones.put({:captured, {:seat, 2}}, :public, [])

    turns = Turns.focus(Turns.new(@seats), base.leader)
    first = Turns.current(turns)
    first_hand = Zones.items(zones, {:hand, first})
    decisions = Decisions.ask(Decisions.new(), first, :play_card, options: first_hand, since: seq)

    %{
      phase: :playing,
      hand_number: base.hand_number,
      max_rounds: base.max_rounds,
      leader: base.leader,
      zones: zones,
      turns: turns,
      decisions: decisions,
      yaku_points: Map.new(@seats, &{&1, 0}),
      koi_called?: Map.new(@seats, &{&1, false}),
      pending_yaku: nil,
      round_result: nil,
      last_action: nil,
      winner: nil,
      scores: base.scores,
      seq: seq,
      rng: rng
    }
  end

  defp play_turn(state, id, card, decisions) do
    zones = Zones.update(state.zones, {:hand, id}, &List.delete(&1, card))
    {zones, hand_match} = match_to_field(zones, id, card)
    {zones, flipped, flip_match} = flip_deck_card(zones, id)
    seq = state.seq + 1

    last_action = %{
      seat: id,
      played: card,
      matched_hand: hand_match,
      flipped: flipped,
      matched_flip: flip_match
    }

    state = %{state | zones: zones, last_action: last_action, seq: seq}
    captured = Zones.items(zones, {:captured, id})
    {pts, yaku_names} = evaluate_yaku(captured)
    prev_pts = Map.fetch!(state.yaku_points, id)

    cond do
      pts > prev_pts and Zones.items(zones, {:hand, id}) != [] ->
        next_dec = Decisions.ask(decisions, id, :koi_koi, options: [:koi_koi, :shobu], since: seq)
        yaku_points = Map.put(state.yaku_points, id, pts)
        pending = %{seat: id, names: yaku_names, points: effective_points(state, id, pts)}

        {%{
           state
           | phase: :koi_koi,
             decisions: next_dec,
             yaku_points: yaku_points,
             pending_yaku: pending
         }, [{:public, {:yaku_formed, id, yaku_names, pts}}, {:public, :call_gong}]}

      pts > prev_pts ->
        finish_round(state, id, pts, yaku_names, decisions)

      true ->
        advance_turn(state, decisions)
    end
  end

  defp resolve_koi_koi(state, id, :shobu, decisions) do
    {pts, names} = state.zones |> Zones.items({:captured, id}) |> evaluate_yaku()
    finish_round(%{state | pending_yaku: nil}, id, pts, names, decisions)
  end

  defp resolve_koi_koi(state, id, :koi_koi, decisions) do
    koi = Map.put(state.koi_called?, id, true)

    {next, events} =
      advance_turn(%{state | phase: :playing, koi_called?: koi, pending_yaku: nil}, decisions)

    {next, [{:public, {:koi_koi_called, id}}, {:public, :call_gong} | events]}
  end

  defp finish_round(state, winner, raw_pts, yaku_names, decisions) do
    final_pts = effective_points(state, winner, raw_pts)
    scores = Map.update!(state.scores, winner, &(&1 + final_pts))
    phase = if state.hand_number >= state.max_rounds, do: :game_over, else: :hand_over
    result = %{kind: :yaku, winner: winner, points: final_pts, yaku: yaku_names}

    {%{
       state
       | phase: phase,
         winner: winner,
         scores: scores,
         pending_yaku: nil,
         round_result: result,
         decisions: decisions
     }, [{:public, {:shobu, winner, final_pts}}, {:public, {:score_chime, min(final_pts, 11)}}]}
  end

  defp effective_points(state, winner, raw_pts) do
    doubled = if raw_pts >= 7, do: raw_pts * 2, else: raw_pts
    opponent = other_seat(winner)
    if Map.fetch!(state.koi_called?, opponent), do: doubled * 2, else: doubled
  end

  defp advance_turn(state, decisions) do
    turns = Turns.advance(state.turns)
    next = Turns.current(turns)
    hand = Zones.items(state.zones, {:hand, next})

    if hand == [] do
      phase = if state.hand_number >= state.max_rounds, do: :game_over, else: :hand_over
      result = %{kind: :draw, winner: nil, points: 0, yaku: []}

      {%{state | phase: phase, turns: turns, round_result: result, decisions: decisions},
       [{:public, :draw_round}]}
    else
      next_dec = Decisions.ask(decisions, next, :play_card, options: hand, since: state.seq)

      {%{state | phase: :playing, turns: turns, decisions: next_dec}, [{:public, :card_snap}]}
    end
  end

  defp match_to_field(zones, seat, card) do
    field = Zones.items(zones, :field)

    case Enum.find(field, &(&1.month == card.month)) do
      nil ->
        {Zones.update(zones, :field, &(&1 ++ [card])), nil}

      matched ->
        updated =
          zones
          |> Zones.update(:field, &List.delete(&1, matched))
          |> Zones.update({:captured, seat}, &(&1 ++ [card, matched]))

        {updated, matched}
    end
  end

  defp flip_deck_card(zones, seat) do
    case Zones.items(zones, :deck) do
      [] ->
        {zones, nil, nil}

      [top | rest] ->
        {updated, matched} =
          zones
          |> Zones.put(:deck, :hidden, rest)
          |> match_to_field(seat, top)

        {updated, top, matched}
    end
  end

  defp build_yaku_progress(zones) do
    Map.new(@seats, fn seat ->
      cards = Zones.items(zones, {:captured, seat})
      {pts, names} = evaluate_yaku(cards)

      {seat,
       %{
         brights: Enum.count(cards, &(&1.kind in [:bright, :bright_rain])),
         animals: Enum.count(cards, &(&1.kind in [:animal, :animal_cup])),
         ribbons: Enum.count(cards, &(&1.kind in [:ribbon_poetry, :ribbon_red, :ribbon_blue])),
         chaff: Enum.count(cards, &(&1.kind == :chaff)),
         points: pts,
         yaku: names
       }}
    end)
  end

  defp match_winner(%{phase: :game_over, scores: scores}) do
    s1 = Map.get(scores, {:seat, 1}, 0)
    s2 = Map.get(scores, {:seat, 2}, 0)

    cond do
      s1 > s2 -> {:seat, 1}
      s2 > s1 -> {:seat, 2}
      true -> nil
    end
  end

  defp match_winner(_state), do: nil

  defp card_priority(%{kind: :bright}), do: 5
  defp card_priority(%{kind: :bright_rain}), do: 4
  defp card_priority(%{kind: :animal_cup}), do: 4
  defp card_priority(%{kind: :animal}), do: 3
  defp card_priority(%{kind: k}) when k in [:ribbon_poetry, :ribbon_blue, :ribbon_red], do: 2
  defp card_priority(_card), do: 1

  defp sort_hana(cards), do: Enum.sort_by(cards, &{&1.month, -card_priority(&1)})

  defp other_seat({:seat, 1}), do: {:seat, 2}
  defp other_seat({:seat, 2}), do: {:seat, 1}

  defp brights_yaku(cards) do
    brights = Enum.filter(cards, &(&1.kind in [:bright, :bright_rain]))
    has_rain? = Enum.any?(brights, &(&1.kind == :bright_rain))

    case {length(brights), has_rain?} do
      {5, _} -> [{:gokou, 10}]
      {4, false} -> [{:shikou, 8}]
      {4, true} -> [{:ame_shikou, 7}]
      {3, false} -> [{:sankou, 5}]
      _other -> []
    end
  end

  defp inoshikacho_yaku(cards) do
    months =
      MapSet.new(for %{flower: f, kind: :animal} <- cards, f in [:clover, :maple, :peony], do: f)

    if MapSet.size(months) == 3, do: [{:ino_shika_cho, 5}], else: []
  end

  defp viewing_yaku(cards) do
    has_cup? = Enum.any?(cards, &(&1.kind == :animal_cup))
    has_curtain? = Enum.any?(cards, &(&1.flower == :cherry and &1.kind == :bright))
    has_moon? = Enum.any?(cards, &(&1.flower == :pampas and &1.kind == :bright))

    []
    |> then(&if(has_cup? and has_curtain?, do: [{:hanami_zake, 5} | &1], else: &1))
    |> then(&if(has_cup? and has_moon?, do: [{:tsukimi_zake, 5} | &1], else: &1))
  end

  defp ribbon_set_yaku(cards) do
    poetry = Enum.count(cards, &(&1.kind == :ribbon_poetry))
    blue = Enum.count(cards, &(&1.kind == :ribbon_blue))

    []
    |> then(&if(poetry == 3, do: [{:akatan, 5} | &1], else: &1))
    |> then(&if(blue == 3, do: [{:aotan, 5} | &1], else: &1))
  end

  defp count_yaku(cards) do
    animals = Enum.count(cards, &(&1.kind in [:animal, :animal_cup]))
    ribbons = Enum.count(cards, &(&1.kind in [:ribbon_poetry, :ribbon_red, :ribbon_blue]))
    chaff = Enum.count(cards, &(&1.kind == :chaff))

    []
    |> then(&if(animals >= 5, do: [{:tane, animals - 4} | &1], else: &1))
    |> then(&if(ribbons >= 5, do: [{:tanzaku, ribbons - 4} | &1], else: &1))
    |> then(&if(chaff >= 10, do: [{:kasu, chaff - 9} | &1], else: &1))
  end
end
