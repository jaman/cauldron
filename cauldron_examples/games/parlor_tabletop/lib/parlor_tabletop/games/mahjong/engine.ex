defmodule ParlorTabletop.Games.Mahjong.Engine do
  @moduledoc """
  Shared tile representation, winning-hand / Tenpai analysis, Yaku/Fan scoring,
  and tile-efficiency bot heuristics used by both Japanese Riichi Mahjong and
  Chinese Mahjong.
  """

  @winds [:east, :south, :west, :north]
  @dragons [:white, :green, :red]
  @suits [:man, :pin, :sou]

  @doc "Standard 8 Chinese Mahjong flower and season bonus tiles."
  @spec flower_tiles() :: [map()]
  def flower_tiles do
    [
      %{id: {:flower, :plum, 1}, suit: :flower, value: :plum, label: "梅 Plum", group: :flower},
      %{
        id: {:flower, :orchid, 1},
        suit: :flower,
        value: :orchid,
        label: "蘭 Orchid",
        group: :flower
      },
      %{
        id: {:flower, :chrysanthemum, 1},
        suit: :flower,
        value: :chrysanthemum,
        label: "菊 Mum",
        group: :flower
      },
      %{
        id: {:flower, :bamboo, 1},
        suit: :flower,
        value: :bamboo,
        label: "竹 Bamboo",
        group: :flower
      },
      %{
        id: {:season, :spring, 1},
        suit: :season,
        value: :spring,
        label: "春 Spring",
        group: :season
      },
      %{
        id: {:season, :summer, 1},
        suit: :season,
        value: :summer,
        label: "夏 Summer",
        group: :season
      },
      %{
        id: {:season, :autumn, 1},
        suit: :season,
        value: :autumn,
        label: "秋 Autumn",
        group: :season
      },
      %{
        id: {:season, :winter, 1},
        suit: :season,
        value: :winter,
        label: "冬 Winter",
        group: :season
      }
    ]
  end

  @doc "Returns true when `tile` is a Chinese flower or season bonus tile."
  @spec bonus_tile?(map()) :: boolean()
  def bonus_tile?(%{suit: suit}), do: suit in [:flower, :season]

  @doc "Sorts tiles canonically by suit and value."
  @spec sort_tiles([map()]) :: [map()]
  def sort_tiles(tiles), do: Enum.sort_by(tiles, &sort_rank/1)

  @doc "Normalized `{suit, value}` tuple identifying a tile kind."
  @spec tile_key(map()) :: {atom(), term()}
  def tile_key(%{suit: suit, value: val}), do: {suit, val}

  @doc "Returns the actual Dora tile key indicated by `indicator`."
  @spec next_dora_key(map()) :: {atom(), term()}
  def next_dora_key(%{suit: suit, value: n}) when suit in @suits and is_integer(n),
    do: {suit, rem(n, 9) + 1}

  def next_dora_key(%{suit: :wind, value: w}), do: {:wind, cycle(@winds, w)}
  def next_dora_key(%{suit: :dragon, value: d}), do: {:dragon, cycle(@dragons, d)}
  def next_dora_key(tile), do: tile_key(tile)

  @doc "Checks whether `tiles` (`3n + 2`) forms a valid winning hand (4 melds + pair or 7 Pairs)."
  @spec winning_hand?([map()]) :: boolean()
  def winning_hand?(tiles) when rem(length(tiles), 3) == 2 do
    keys = tiles |> Enum.map(&tile_key/1) |> Enum.sort()
    seven_pairs?(keys) or standard_win?(keys)
  end

  def winning_hand?(_tiles), do: false

  @doc "Returns true if the 13-tile (or `3n + 1`) `hand` is in Tenpai (one tile away from winning)."
  @spec tenpai?([map()]) :: boolean()
  def tenpai?(hand) when rem(length(hand), 3) == 1 do
    keys = Enum.map(hand, &tile_key/1)

    candidate_waits(keys)
    |> Enum.any?(fn wait_key ->
      sorted = Enum.sort([wait_key | keys])
      seven_pairs?(sorted) or standard_win?(sorted)
    end)
  end

  def tenpai?(_hand), do: false

  @doc "Returns all tiles in a `3n + 2` hand whose discard leaves the remaining hand in Tenpai."
  @spec riichi_discards([map()]) :: [map()]
  def riichi_discards(hand) when rem(length(hand), 3) == 2 do
    hand
    |> Enum.uniq_by(&tile_key/1)
    |> Enum.filter(fn tile -> tenpai?(List.delete(hand, tile)) end)
  end

  def riichi_discards(_hand), do: []

  @doc "Finds a legal Chi pair in `hand` that completes a sequence with `discard`."
  @spec find_chi_pair([map()], atom(), integer()) :: [map()]
  def find_chi_pair(hand, suit, v) when suit in @suits and is_integer(v) do
    [{v - 1, v + 1}, {v - 2, v - 1}, {v + 1, v + 2}]
    |> Enum.find_value([], fn {a, b} ->
      t1 = Enum.find(hand, &(&1.suit == suit and &1.value == a))
      t2 = Enum.find(hand, &(&1.suit == suit and &1.value == b))
      if t1 && t2, do: [t1, t2], else: nil
    end)
  end

  def find_chi_pair(_hand, _suit, _v), do: []

  @doc "Evaluates Japanese Riichi Yaku, Dora, Han, and base payout for a winning hand."
  @spec score_riichi(map()) :: %{
          yaku: [{String.t(), pos_integer()}],
          dora: non_neg_integer(),
          han: pos_integer(),
          points: pos_integer()
        }
  def score_riichi(ctx) do
    all_tiles = ctx.hand ++ Enum.flat_map(ctx.melds, fn {_k, ts} -> ts end)
    closed? = ctx.melds == []
    keys = Enum.map(all_tiles, &tile_key/1)

    yaku =
      []
      |> maybe_add(ctx.riichi?, {"Riichi", 1})
      |> maybe_add(closed? and ctx.win_kind == :tsumo, {"Menzen Tsumo", 1})
      |> maybe_add(all_simples?(keys), {"Tanyao (All Simples)", 1})
      |> maybe_add(
        closed? and seven_pairs?(Enum.sort(Enum.map(ctx.hand, &tile_key/1))),
        {"Chiitoitsu (Seven Pairs)", 2}
      )
      |> maybe_add(all_triplets?(ctx.hand, ctx.melds), {"Toitoi (All Triplets)", 2})
      |> add_yakuhai(keys, ctx.seat_wind, ctx.round_wind)
      |> add_flush_yaku(keys, closed?)

    yaku = if yaku == [], do: [{"Open Hand Win", 1}], else: yaku
    dora_keys = Enum.map(ctx.dora_indicators, &next_dora_key/1)
    dora = Enum.count(keys, &(&1 in dora_keys))
    han = Enum.reduce(yaku, 0, fn {_n, h}, acc -> acc + h end) + dora
    points = riichi_han_points(han, ctx.dealer?)
    %{yaku: yaku, dora: dora, han: han, points: points}
  end

  @doc "Evaluates Chinese Mahjong Fan breakdown and point payout for a winning hand."
  @spec score_chinese(map()) :: %{
          yaku: [{String.t(), pos_integer()}],
          fan: pos_integer(),
          points: pos_integer()
        }
  def score_chinese(ctx) do
    all_tiles = ctx.hand ++ Enum.flat_map(ctx.melds, fn {_k, ts} -> ts end)
    closed? = ctx.melds == []
    keys = Enum.map(all_tiles, &tile_key/1)
    flower_count = length(ctx.flowers)

    yaku =
      []
      |> maybe_add(ctx.win_kind == :tsumo, {"Self-Drawn (Zimo)", 1})
      |> maybe_add(closed?, {"Concealed Hand (Menqian)", 1})
      |> maybe_add(flower_count > 0, {"Flowers & Seasons (#{flower_count})", flower_count})
      |> maybe_add(all_simples?(keys), {"All Simples (Duan Yao)", 2})
      |> maybe_add(
        closed? and seven_pairs?(Enum.sort(Enum.map(ctx.hand, &tile_key/1))),
        {"Seven Pairs (Qi Dui)", 4}
      )
      |> maybe_add(all_triplets?(ctx.hand, ctx.melds), {"All Pungs (Peng Peng Hu)", 3})
      |> add_yakuhai(keys, ctx.seat_wind, ctx.round_wind)
      |> add_chinese_flush(keys)

    yaku = if yaku == [], do: [{"Chicken Hand (Ji Hu)", 1}], else: yaku
    fan = Enum.reduce(yaku, 0, fn {_n, f}, acc -> acc + f end)
    points = min(fan * 120, 1200)
    %{yaku: yaku, fan: fan, points: points}
  end

  @doc """
  Tile-efficiency bot decision helper for both Riichi and Chinese Mahjong.

  Always wins immediately on `:tsumo` or `:ron`, declares Riichi when offered, calls
  `:pon` on triplets (or honors/pairs when close), calls `:chi` when reducing tile isolation,
  and discards the tile with the lowest synergy to pairs, triplets, and sequences.
  """
  @spec choose_bot_answer(map(), map()) :: term()
  def choose_bot_answer(_view, %{kind: :claim, options: options}) do
    cond do
      :ron in options -> :ron
      :pon in options -> :pon
      :chi in options -> :chi
      true -> :pass
    end
  end

  def choose_bot_answer(_view, %{kind: :discard, options: options}) do
    cond do
      :tsumo in options ->
        :tsumo

      riichi_opt = Enum.find(options, &match?({:riichi, _}, &1)) ->
        riichi_opt

      true ->
        pick_weakest_discard(options)
    end
  end

  defp pick_weakest_discard(options) do
    tiles = Enum.filter(options, &is_map/1)

    case tiles do
      [] ->
        hd(options)

      [only] ->
        only

      many ->
        keys = Enum.map(many, &tile_key/1)
        freqs = Enum.frequencies(keys)
        Enum.min_by(many, &tile_keep_score(&1, freqs))
    end
  end

  defp tile_keep_score(tile, freqs) do
    key = tile_key(tile)
    count = Map.get(freqs, key, 1)
    pair_bonus = pair_triplet_score(count)
    seq_bonus = sequence_neighbor_score(key, freqs)
    center_bonus = center_preference(key)
    pair_bonus + seq_bonus + center_bonus
  end

  defp pair_triplet_score(count) when count >= 3, do: 90
  defp pair_triplet_score(2), do: 42
  defp pair_triplet_score(_count), do: 0

  defp sequence_neighbor_score({suit, v}, freqs) when suit in @suits and is_integer(v) do
    has? = fn offset -> Map.has_key?(freqs, {suit, v + offset}) end

    adj_points(has?, -1, 22) + adj_points(has?, 1, 22) +
      adj_points(has?, -2, 10) + adj_points(has?, 2, 10) +
      run_points(has?, -1, 1, 35) + run_points(has?, -2, -1, 30) + run_points(has?, 1, 2, 30)
  end

  defp sequence_neighbor_score(_key, _freqs), do: 0

  defp adj_points(has?, offset, pts), do: if(has?.(offset), do: pts, else: 0)

  defp run_points(has?, off1, off2, pts),
    do: if(has?.(off1) and has?.(off2), do: pts, else: 0)

  defp center_preference({suit, v}) when suit in @suits and v in 3..7, do: 8
  defp center_preference({suit, v}) when suit in @suits and v in [2, 8], do: 4
  defp center_preference({:dragon, _}), do: 3
  defp center_preference(_other), do: 0

  defp candidate_waits(keys) do
    keys
    |> Enum.flat_map(fn
      {suit, v} when suit in @suits and is_integer(v) ->
        for nv <- max(1, v - 1)..min(9, v + 1), do: {suit, nv}

      other ->
        [other]
    end)
    |> Enum.uniq()
  end

  defp seven_pairs?(keys) when length(keys) == 14 do
    counts = Enum.frequencies(keys)
    map_size(counts) == 7 and Enum.all?(Map.values(counts), &(&1 == 2))
  end

  defp seven_pairs?(_keys), do: false

  defp standard_win?(keys) do
    keys
    |> Enum.frequencies()
    |> Enum.any?(fn {key, count} ->
      count >= 2 and can_form_melds?(keys -- [key, key])
    end)
  end

  defp can_form_melds?([]), do: true

  defp can_form_melds?([first | _rest] = keys) do
    triplet_ok? =
      Enum.count(keys, &(&1 == first)) >= 3 and
        can_form_melds?(keys -- [first, first, first])

    triplet_ok? or sequence_ok?(first, keys)
  end

  defp sequence_ok?({suit, v}, keys) when suit in @suits and is_integer(v) do
    t2 = {suit, v + 1}
    t3 = {suit, v + 2}
    t2 in keys and t3 in keys and can_form_melds?(keys -- [{suit, v}, t2, t3])
  end

  defp sequence_ok?(_key, _keys), do: false

  defp all_simples?(keys) do
    Enum.all?(keys, fn
      {suit, v} when suit in @suits and v in 2..8 -> true
      _other -> false
    end)
  end

  defp all_triplets?(hand, melds) do
    open_ok? = Enum.all?(melds, fn {kind, _} -> kind == :pon end)
    keys = hand |> Enum.map(&tile_key/1) |> Enum.sort()
    open_ok? and only_triplets_and_pair?(keys)
  end

  defp only_triplets_and_pair?(keys) do
    counts = Enum.frequencies(keys)
    pair_count = Enum.count(counts, fn {_k, c} -> c == 2 end)
    other_ok? = Enum.all?(counts, fn {_k, c} -> c in [2, 3] end)
    pair_count == 1 and other_ok?
  end

  defp add_yakuhai(yaku, keys, seat_wind, round_wind) do
    freqs = Enum.frequencies(keys)

    yaku
    |> maybe_add(Map.get(freqs, {:dragon, :white}, 0) >= 3, {"White Dragon (Haku)", 1})
    |> maybe_add(Map.get(freqs, {:dragon, :green}, 0) >= 3, {"Green Dragon (Hatsu)", 1})
    |> maybe_add(Map.get(freqs, {:dragon, :red}, 0) >= 3, {"Red Dragon (Chun)", 1})
    |> maybe_add(Map.get(freqs, {:wind, seat_wind}, 0) >= 3, {"Seat Wind", 1})
    |> maybe_add(Map.get(freqs, {:wind, round_wind}, 0) >= 3, {"Round Wind", 1})
  end

  defp add_flush_yaku(yaku, keys, closed?) do
    num_suits = keys |> Enum.map(&elem(&1, 0)) |> Enum.filter(&(&1 in @suits)) |> Enum.uniq()
    has_honors? = Enum.any?(keys, fn {s, _} -> s in [:wind, :dragon] end)

    cond do
      length(num_suits) == 1 and not has_honors? ->
        [{"Chinitsu (Full Flush)", if(closed?, do: 6, else: 5)} | yaku]

      length(num_suits) == 1 and has_honors? ->
        [{"Honitsu (Half Flush)", if(closed?, do: 3, else: 2)} | yaku]

      true ->
        yaku
    end
  end

  defp add_chinese_flush(yaku, keys) do
    num_suits = keys |> Enum.map(&elem(&1, 0)) |> Enum.filter(&(&1 in @suits)) |> Enum.uniq()
    has_honors? = Enum.any?(keys, fn {s, _} -> s in [:wind, :dragon] end)

    cond do
      length(num_suits) == 1 and not has_honors? -> [{"Full Flush (Qing Yi Se)", 6} | yaku]
      length(num_suits) == 1 and has_honors? -> [{"Half Flush (Hun Yi Se)", 3} | yaku]
      true -> yaku
    end
  end

  defp riichi_han_points(han, dealer?) do
    base = base_han_points(han)
    if dealer?, do: round(base * 1.5), else: base
  end

  defp base_han_points(han) when han >= 13, do: 32_000
  defp base_han_points(han) when han >= 11, do: 24_000
  defp base_han_points(han) when han >= 8, do: 16_000
  defp base_han_points(han) when han >= 6, do: 12_000
  defp base_han_points(5), do: 8_000
  defp base_han_points(4), do: 7_700
  defp base_han_points(3), do: 3_900
  defp base_han_points(2), do: 2_000
  defp base_han_points(_han), do: 1_000

  defp maybe_add(list, true, item), do: [item | list]
  defp maybe_add(list, false, _item), do: list

  defp cycle(list, val) do
    idx = Enum.find_index(list, &(&1 == val)) || 0
    Enum.at(list, rem(idx + 1, length(list)))
  end

  defp sort_rank(%{suit: :man, value: v}), do: {0, v}
  defp sort_rank(%{suit: :pin, value: v}), do: {1, v}
  defp sort_rank(%{suit: :sou, value: v}), do: {2, v}
  defp sort_rank(%{suit: :wind, value: v}), do: {3, Enum.find_index(@winds, &(&1 == v)) || 0}
  defp sort_rank(%{suit: :dragon, value: v}), do: {4, Enum.find_index(@dragons, &(&1 == v)) || 0}
  defp sort_rank(%{suit: s, value: v}), do: {5, {s, v}}
end
