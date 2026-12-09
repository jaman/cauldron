defmodule Lamplight.Legend do
  @moduledoc """
  The square as a grid of cells, read from `priv/lamplight.txt`.

      .  stone lane     ,  grass     :  the yard's dirt     "  moss
      H  a house wall, two stories   W  a garden wall, one story
      L  a lamp on its post

  `install/0` reads the file and keeps the square for `cell/1`. `size/0` is its extent in
  tiles, `walkable?/1` whether a mover may stand at a world point, `lamps/0` the tiles
  with a lamp post and `region/1` which part of the square a tile is in.
  """

  @type position :: {integer(), integer()}

  @floors %{"." => :stone, "," => :grass, ":" => :dirt, "\"" => :moss}
  @standing %{"H" => [:wall, :wall], "W" => [:wall], "L" => [:pillar]}
  @regions %{dirt: :yard, moss: :moss}
  @key {__MODULE__, :square}

  @doc "Build the square from the map file and keep it for `cell/1`; returns its size."
  @spec install() :: {pos_integer(), pos_integer()}
  def install do
    square = build(File.read!(Path.join(:code.priv_dir(:lamplight), "lamplight.txt")))
    :persistent_term.put(@key, square)
    square.size
  end

  @doc "The square's size in tiles."
  @spec size() :: {pos_integer(), pos_integer()}
  def size, do: square().size

  @doc "What is at a tile, as `Cauldron2D.Surface` takes a cell; `:void` beyond the square."
  @spec cell(position()) :: Cauldron2D.Surface.cell()
  def cell(position), do: Map.get(square().cells, position, :void)

  @doc "Whether a mover may stand at a world point."
  @spec walkable?({number(), number()}) :: boolean()
  def walkable?({x, y}), do: MapSet.member?(square().walkable, {floor(x), floor(y)})

  @doc "The tiles a mover may stand on."
  @spec open() :: [position()]
  def open, do: square().open

  @doc "The tiles a lamp stands on."
  @spec lamps() :: [position()]
  def lamps, do: square().lamps

  @doc "The part of the square a tile is in: `:yard`, `:moss` or `:open`."
  @spec region(position()) :: :yard | :moss | :open
  def region(position), do: Map.get(square().regions, position, :open)

  @doc "The square the map text describes; `install/0` keeps one for the game."
  @spec build(String.t()) :: %{
          size: {pos_integer(), pos_integer()},
          cells: map(),
          walkable: MapSet.t(),
          open: [position()],
          lamps: [position()],
          regions: map()
        }
  def build(text) do
    rows = text |> String.split("\n", trim: true) |> Enum.map(&String.graphemes/1)
    width = rows |> hd() |> length()

    chars =
      for {row, y} <- Enum.with_index(rows),
          {char, x} <- Enum.with_index(row),
          into: %{},
          do: {{x, y}, char}

    open = for {position, char} <- chars, Map.has_key?(@floors, char), do: position
    lamps = for {position, "L"} <- chars, do: position

    floors =
      for {position, char} <- chars,
          region = Map.get(@regions, Map.get(@floors, char)),
          into: %{},
          do: {position, region}

    %{
      size: {width, length(rows)},
      cells: Map.new(chars, fn {position, char} -> {position, cell_for(char)} end),
      walkable: MapSet.new(open),
      open: open,
      lamps: lamps,
      regions: Map.merge(floors, Map.new(lamps, &{&1, surrounded_by(floors, &1)}))
    }
  end

  defp surrounded_by(floors, {x, y}) do
    [{x + 1, y}, {x - 1, y}, {x, y + 1}, {x, y - 1}]
    |> Enum.map(&Map.get(floors, &1, :open))
    |> Enum.frequencies()
    |> Enum.max_by(&elem(&1, 1))
    |> elem(0)
  end

  defp square, do: :persistent_term.get(@key)

  defp cell_for(char) when is_map_key(@floors, char), do: {Map.fetch!(@floors, char), [], nil}
  defp cell_for(char), do: {:stone, Map.fetch!(@standing, char), nil}
end
