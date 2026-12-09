defmodule ParlorTabletop.Games.Poker.HandRank do
  @moduledoc """
  Exact 5-to-7 card Texas Hold'em poker hand evaluator.

  Compares every 5-card subset of the given cards and returns the highest-ranking
  five-card hand with full kicker tiebreakers, human-readable category label, and the
  exact five cards that form the winning hand.
  """

  @rank_values %{
    2 => 2,
    3 => 3,
    4 => 4,
    5 => 5,
    6 => 6,
    7 => 7,
    8 => 8,
    9 => 9,
    10 => 10,
    :jack => 11,
    :queen => 12,
    :king => 13,
    :ace => 14
  }

  @rank_names %{
    2 => "2",
    3 => "3",
    4 => "4",
    5 => "5",
    6 => "6",
    7 => "7",
    8 => "8",
    9 => "9",
    10 => "10",
    11 => "J",
    12 => "Q",
    13 => "K",
    14 => "A"
  }

  @type card :: %{suit: atom(), rank: integer() | atom()}
  @type evaluation :: %{
          category: 0..8,
          score: {0..8, [pos_integer()]},
          label: String.t(),
          best_five: [card()]
        }

  @doc "Numeric rank value from 2 to 14 (Ace high)."
  @spec rank_value(integer() | atom()) :: pos_integer()
  def rank_value(rank), do: Map.fetch!(@rank_values, rank)

  @doc "Evaluates the strongest 5-card poker hand from 5 to 7 cards."
  @spec evaluate([card()]) :: evaluation()
  def evaluate(cards) when is_list(cards) and length(cards) >= 5 do
    cards
    |> combinations(5)
    |> Enum.map(&evaluate_five/1)
    |> Enum.max_by(& &1.score)
  end

  @doc "Compares two evaluations (`:gt`, `:eq`, or `:lt`)."
  @spec compare(evaluation(), evaluation()) :: :gt | :eq | :lt
  def compare(%{score: a}, %{score: b}) when a > b, do: :gt
  def compare(%{score: a}, %{score: b}) when a < b, do: :lt
  def compare(_a, _b), do: :eq

  @doc "Returns a concise label for a player's current cards (2 pre-flop cards or 5–7 cards)."
  @spec describe([card()]) :: String.t()
  def describe(cards) when length(cards) >= 5, do: evaluate(cards).label

  def describe([c1, c2]) do
    [hi, lo] = Enum.sort([rank_value(c1.rank), rank_value(c2.rank)], :desc)
    suited? = c1.suit == c2.suit
    describe_hole(hi, lo, suited?)
  end

  def describe(_cards), do: ""

  @doc "Quick pre-flop strength estimate in `0..100` for AI decision making."
  @spec preflop_strength([card()]) :: 0..100
  def preflop_strength([c1, c2]) do
    [hi, lo] = Enum.sort([rank_value(c1.rank), rank_value(c2.rank)], :desc)
    suited? = c1.suit == c2.suit
    gap = hi - lo
    base = preflop_base(hi, lo, gap)
    suit_bonus = if suited?, do: 7, else: 0
    min(100, max(5, base + suit_bonus))
  end

  def preflop_strength(_cards), do: 25

  defp preflop_base(rank, rank, 0), do: min(98, 44 + rank * 4)
  defp preflop_base(14, lo, _gap), do: 42 + lo * 3
  defp preflop_base(13, lo, _gap), do: 34 + lo * 3
  defp preflop_base(hi, lo, 1), do: 22 + hi + lo
  defp preflop_base(hi, lo, 2), do: 17 + hi + lo
  defp preflop_base(hi, lo, _gap), do: 8 + hi + div(lo, 2)

  defp describe_hole(rank, rank, _suited?), do: "Pocket #{plural_rank(rank)}"

  defp describe_hole(hi, lo, true),
    do: "#{Map.fetch!(@rank_names, hi)}-#{Map.fetch!(@rank_names, lo)} Suited"

  defp describe_hole(hi, lo, false),
    do: "#{Map.fetch!(@rank_names, hi)}-#{Map.fetch!(@rank_names, lo)} Offsuit"

  defp plural_rank(6), do: "6s"
  defp plural_rank(rank), do: "#{Map.fetch!(@rank_names, rank)}s"

  defp evaluate_five(five) do
    values = five |> Enum.map(&rank_value(&1.rank)) |> Enum.sort(:desc)
    flush? = five |> Enum.map(& &1.suit) |> Enum.uniq() |> length() == 1
    straight_high = straight_high_card(values)

    groups =
      values
      |> Enum.frequencies()
      |> Enum.sort_by(fn {val, count} -> {count, val} end, :desc)

    {category, tiebreakers, label} = classify(flush?, straight_high, values, groups)

    %{
      category: category,
      score: {category, tiebreakers},
      label: label,
      best_five: Enum.sort_by(five, &rank_value(&1.rank), :desc)
    }
  end

  defp classify(true, 14, _values, _groups), do: {8, [14], "Royal Flush"}

  defp classify(true, high, _values, _groups) when is_integer(high),
    do: {8, [high], "Straight Flush"}

  defp classify(_flush?, _straight, _values, [{quad, 4}, {kicker, 1}]),
    do: {7, [quad, kicker], "Four of a Kind (#{plural_rank(quad)})"}

  defp classify(_flush?, _straight, _values, [{trips, 3}, {pair, 2}]),
    do: {6, [trips, pair], "Full House (#{plural_rank(trips)} full of #{plural_rank(pair)})"}

  defp classify(true, nil, values, _groups),
    do: {5, values, "Flush (#{rank_name(hd(values))} high)"}

  defp classify(false, high, _values, _groups) when is_integer(high),
    do: {4, [high], "Straight (#{rank_name(high)} high)"}

  defp classify(false, nil, _values, [{trips, 3}, {k1, 1}, {k2, 1}]),
    do: {3, [trips, k1, k2], "Three of a Kind (#{plural_rank(trips)})"}

  defp classify(false, nil, _values, [{hi, 2}, {lo, 2}, {kicker, 1}]),
    do: {2, [hi, lo, kicker], "Two Pair (#{plural_rank(hi)} & #{plural_rank(lo)})"}

  defp classify(false, nil, _values, [{pair, 2}, {k1, 1}, {k2, 1}, {k3, 1}]),
    do: {1, [pair, k1, k2, k3], "Pair of #{plural_rank(pair)}"}

  defp classify(false, nil, values, _groups),
    do: {0, values, "High Card (#{rank_name(hd(values))})"}

  defp rank_name(val), do: Map.fetch!(@rank_names, val)

  defp straight_high_card([14, 5, 4, 3, 2]), do: 5

  defp straight_high_card([a, b, c, d, e])
       when a == b + 1 and b == c + 1 and c == d + 1 and d == e + 1,
       do: a

  defp straight_high_card(_values), do: nil

  defp combinations(_list, 0), do: [[]]
  defp combinations([], _k), do: []

  defp combinations([head | tail], k) do
    with_head = Enum.map(combinations(tail, k - 1), &[head | &1])
    with_head ++ combinations(tail, k)
  end
end
