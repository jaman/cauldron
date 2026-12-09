defmodule Cauldron.Parlor.Tabletop.Deck do
  @moduledoc """
  Deterministic constructors and shuffle/draw helpers over `Cauldron.Rng` for standard cards,
  French Tarot (78 cards), Japanese Hanafuda (48 flower cards), Mahjong (136 tiles),
  Double-Six Dominoes (28 bones), and English letter tiles.
  """

  alias Cauldron.Rng

  @standard_suits [:spades, :hearts, :diamonds, :clubs]
  @standard_ranks [2, 3, 4, 5, 6, 7, 8, 9, 10, :jack, :queen, :king, :ace]

  @tarot_suits [:spades, :hearts, :diamonds, :clubs]
  @tarot_ranks [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, :jack, :knight, :queen, :king]

  @hanafuda_cards [
    {1, :pine, :bright, "Pine with Crane"},
    {1, :pine, :ribbon_poetry, "Pine Poetry Ribbon"},
    {1, :pine, :chaff, "Pine Chaff 1"},
    {1, :pine, :chaff, "Pine Chaff 2"},
    {2, :plum, :animal, "Plum with Bush Warbler"},
    {2, :plum, :ribbon_poetry, "Plum Poetry Ribbon"},
    {2, :plum, :chaff, "Plum Chaff 1"},
    {2, :plum, :chaff, "Plum Chaff 2"},
    {3, :cherry, :bright, "Cherry with Curtain"},
    {3, :cherry, :ribbon_poetry, "Cherry Poetry Ribbon"},
    {3, :cherry, :chaff, "Cherry Chaff 1"},
    {3, :cherry, :chaff, "Cherry Chaff 2"},
    {4, :wisteria, :animal, "Wisteria with Cuckoo"},
    {4, :wisteria, :ribbon_red, "Wisteria Red Ribbon"},
    {4, :wisteria, :chaff, "Wisteria Chaff 1"},
    {4, :wisteria, :chaff, "Wisteria Chaff 2"},
    {5, :iris, :animal, "Iris with Eight-Plank Bridge"},
    {5, :iris, :ribbon_red, "Iris Red Ribbon"},
    {5, :iris, :chaff, "Iris Chaff 1"},
    {5, :iris, :chaff, "Iris Chaff 2"},
    {6, :peony, :animal, "Peony with Butterflies"},
    {6, :peony, :ribbon_blue, "Peony Blue Ribbon"},
    {6, :peony, :chaff, "Peony Chaff 1"},
    {6, :peony, :chaff, "Peony Chaff 2"},
    {7, :clover, :animal, "Bush Clover with Boar"},
    {7, :clover, :ribbon_red, "Clover Red Ribbon"},
    {7, :clover, :chaff, "Clover Chaff 1"},
    {7, :clover, :chaff, "Clover Chaff 2"},
    {8, :pampas, :bright, "Pampas with Full Moon"},
    {8, :pampas, :animal, "Pampas with Geese"},
    {8, :pampas, :chaff, "Pampas Chaff 1"},
    {8, :pampas, :chaff, "Pampas Chaff 2"},
    {9, :chrysanthemum, :animal_cup, "Chrysanthemum with Sake Cup"},
    {9, :chrysanthemum, :ribbon_blue, "Chrysanthemum Blue Ribbon"},
    {9, :chrysanthemum, :chaff, "Chrysanthemum Chaff 1"},
    {9, :chrysanthemum, :chaff, "Chrysanthemum Chaff 2"},
    {10, :maple, :animal, "Maple with Deer"},
    {10, :maple, :ribbon_blue, "Maple Blue Ribbon"},
    {10, :maple, :chaff, "Maple Chaff 1"},
    {10, :maple, :chaff, "Maple Chaff 2"},
    {11, :willow, :bright_rain, "Willow with Ono no Michikaze"},
    {11, :willow, :animal, "Willow with Swallow"},
    {11, :willow, :ribbon_red, "Willow Red Ribbon"},
    {11, :willow, :chaff, "Willow Lightning Chaff"},
    {12, :paulownia, :bright, "Paulownia with Phoenix"},
    {12, :paulownia, :chaff, "Paulownia Chaff 1"},
    {12, :paulownia, :chaff, "Paulownia Chaff 2"},
    {12, :paulownia, :chaff, "Paulownia Chaff 3"}
  ]

  @letter_distribution [
    {?A, 9, 1},
    {?B, 2, 3},
    {?C, 2, 3},
    {?D, 4, 2},
    {?E, 12, 1},
    {?F, 2, 4},
    {?G, 3, 2},
    {?H, 2, 4},
    {?I, 9, 1},
    {?J, 1, 8},
    {?K, 1, 5},
    {?L, 4, 1},
    {?M, 2, 3},
    {?N, 6, 1},
    {?O, 8, 1},
    {?P, 2, 3},
    {?Q, 1, 10},
    {?R, 6, 1},
    {?S, 4, 1},
    {?T, 6, 1},
    {?U, 4, 1},
    {?V, 2, 4},
    {?W, 2, 4},
    {?X, 1, 8},
    {?Y, 2, 4},
    {?Z, 1, 10},
    {:blank, 2, 0}
  ]

  @doc "Standard 52-card deck, optionally including `jokers: n` (default `0`)."
  @spec standard(keyword()) :: [map()]
  def standard(opts \\ []) do
    cards =
      for suit <- @standard_suits, rank <- @standard_ranks do
        %{suit: suit, rank: rank}
      end

    jokers =
      case Keyword.get(opts, :jokers, 0) do
        n when is_integer(n) and n > 0 ->
          for i <- 1..n, do: %{suit: :joker, rank: i}

        _none ->
          []
      end

    cards ++ jokers
  end

  @doc "Traditional 78-card French Tarot deck (4 suits × 14, 21 trumps, and the Excuse)."
  @spec french_tarot() :: [map()]
  def french_tarot do
    suited =
      for suit <- @tarot_suits, rank <- @tarot_ranks do
        %{suit: suit, rank: rank}
      end

    trumps = for num <- 1..21, do: %{suit: :trump, rank: num}
    suited ++ trumps ++ [%{suit: :excuse, rank: 0}]
  end

  @doc "Traditional 48-card Japanese Hanafuda flower deck."
  @spec hanafuda() :: [map()]
  def hanafuda do
    @hanafuda_cards
    |> Enum.with_index(1)
    |> Enum.map(fn {{month, flower, kind, label}, id} ->
      %{id: id, month: month, flower: flower, kind: kind, label: label}
    end)
  end

  @doc "Standard 136-tile Mahjong set (manzu, pinzu, souzu, 4 winds, 3 dragons × 4 copies)."
  @spec mahjong() :: [map()]
  def mahjong do
    suited =
      for suit <- [:man, :pin, :sou], value <- 1..9, copy <- 1..4 do
        %{id: {suit, value, copy}, suit: suit, value: value}
      end

    winds =
      for wind <- [:east, :south, :west, :north], copy <- 1..4 do
        %{id: {:wind, wind, copy}, suit: :wind, value: wind}
      end

    dragons =
      for dragon <- [:white, :green, :red], copy <- 1..4 do
        %{id: {:dragon, dragon, copy}, suit: :dragon, value: dragon}
      end

    suited ++ winds ++ dragons
  end

  @doc "Standard Double-Six domino set (28 tiles from `0-0` through `6-6`)."
  @spec dominoes() :: [map()]
  def dominoes do
    for a <- 0..6, b <- a..6 do
      %{id: "#{a}-#{b}", left: a, right: b, pips: a + b, double?: a == b}
    end
  end

  @doc "100-tile English letter bag with per-tile point values for word-tile games."
  @spec letter_tiles() :: [map()]
  def letter_tiles do
    @letter_distribution
    |> Enum.flat_map(fn {letter, count, points} ->
      label = if letter == :blank, do: :blank, else: <<letter>>
      for copy <- 1..count, do: %{id: {label, copy}, letter: label, points: points}
    end)
  end

  @doc "Deterministic Fisher-Yates shuffle backed by `Cauldron.Rng`."
  @spec shuffle([term()], Rng.t()) :: {[term()], Rng.t()}
  def shuffle([], rng), do: {[], rng}

  def shuffle(list, rng) when is_list(list) do
    arr = :array.from_list(list)
    len = length(list)

    {shuffled_arr, next_rng} =
      Enum.reduce((len - 1)..1//-1, {arr, rng}, fn i, {a, r} ->
        {roll, r2} = Rng.roll(r, i + 1)
        j = roll - 1
        vi = :array.get(i, a)
        vj = :array.get(j, a)
        a = :array.set(i, vj, a)
        a = :array.set(j, vi, a)
        {a, r2}
      end)

    {:array.to_list(shuffled_arr), next_rng}
  end
end
