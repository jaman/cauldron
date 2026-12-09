defmodule Cauldron.Parlor.Tabletop.Tricks do
  @moduledoc """
  Pure trick-taking helpers shared across Spades, Hearts, French Tarot, and similar games.
  """

  @type card :: %{suit: atom(), rank: term()}
  @type play :: {seat :: term(), card()}

  @rank_order %{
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
    :knight => 12,
    :queen => 13,
    :king => 14,
    :ace => 15
  }

  @doc "Numeric strength of a standard or Tarot rank."
  @spec rank_value(term()) :: integer()
  def rank_value(rank) when is_integer(rank), do: rank
  def rank_value(rank), do: Map.fetch!(@rank_order, rank)

  @doc """
  Filters `hand` to the cards legal to play on `trick` (list of `{seat, card}` in play order).

  Options:
    * `:trump` — trump suit atom (e.g. `:spades` or `:trump`), or `nil`
    * `:must_trump?` — when `true`, players void in lead suit must play trump if held (French Tarot)
    * `:must_overtrump?` — when `true`, trump plays must beat the highest trump on the trick if possible
    * `:exempt_suits` — list of suits always legal to play (e.g. `[:excuse]` in French Tarot)
  """
  @spec legal_plays([card()], [play()], keyword()) :: [card()]
  def legal_plays(hand, [], _opts), do: hand

  def legal_plays(hand, trick, opts) do
    exempt_suits = Keyword.get(opts, :exempt_suits, [])
    trump = Keyword.get(opts, :trump)
    lead_suit = lead_suit(trick, exempt_suits)

    legal =
      case lead_suit do
        nil ->
          hand

        suit ->
          follow_or_trump(hand, trick, suit, trump, opts)
      end

    exempt = Enum.filter(hand, &(&1.suit in exempt_suits))
    Enum.uniq(legal ++ exempt)
  end

  @doc """
  Determines the winning `{seat, card}` of a completed `trick`.

  `exempt_suits` (such as `[:excuse]`) can never win a trick.
  """
  @spec winner([play()], keyword()) :: play()
  def winner(trick, opts \\ []) when is_list(trick) and trick != [] do
    trump = Keyword.get(opts, :trump)
    exempt_suits = Keyword.get(opts, :exempt_suits, [])
    lead = lead_suit(trick, exempt_suits)

    trick
    |> Enum.reject(fn {_seat, card} -> card.suit in exempt_suits end)
    |> Enum.max_by(fn {_seat, card} -> card_power(card, lead, trump) end)
  end

  defp lead_suit(trick, exempt_suits) do
    case Enum.find(trick, fn {_seat, card} -> card.suit not in exempt_suits end) do
      {_seat, card} -> card.suit
      nil -> nil
    end
  end

  defp follow_or_trump(hand, trick, lead_suit, trump, opts) do
    matching = Enum.filter(hand, &(&1.suit == lead_suit))
    overtrump? = Keyword.get(opts, :must_overtrump?, false)

    case matching do
      [] -> void_in_lead(hand, trick, trump, Keyword.get(opts, :must_trump?, false), overtrump?)
      cards -> follow_matching(cards, trick, lead_suit, trump, overtrump?)
    end
  end

  defp follow_matching(cards, trick, suit, trump, true) when suit == trump,
    do: overtrump_or_all(cards, trick, trump)

  defp follow_matching(cards, _trick, _suit, _trump, _overtrump?), do: cards

  defp void_in_lead(hand, trick, trump, true, overtrump?) when trump != nil do
    case Enum.filter(hand, &(&1.suit == trump)) do
      [] -> hand
      trumps when overtrump? -> overtrump_or_all(trumps, trick, trump)
      trumps -> trumps
    end
  end

  defp void_in_lead(hand, _trick, _trump, _must_trump?, _overtrump?), do: hand

  defp overtrump_or_all(trumps, trick, trump) do
    highest =
      trick
      |> Enum.filter(fn {_seat, card} -> card.suit == trump end)
      |> Enum.map(fn {_seat, card} -> rank_value(card.rank) end)
      |> Enum.max(fn -> -1 end)

    higher = Enum.filter(trumps, &(rank_value(&1.rank) > highest))
    if higher != [], do: higher, else: trumps
  end

  defp card_power(%{suit: suit, rank: rank}, _lead, trump) when suit == trump and trump != nil,
    do: {2, rank_value(rank)}

  defp card_power(%{suit: suit, rank: rank}, lead, _trump) when suit == lead,
    do: {1, rank_value(rank)}

  defp card_power(_card, _lead, _trump), do: {0, 0}
end
