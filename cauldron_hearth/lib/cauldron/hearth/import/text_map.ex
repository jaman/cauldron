defmodule Cauldron.Hearth.Import.TextMap do
  @moduledoc """
  A text map (`Cauldron2D.Map`: a bare grid, or XPilot's header format) read as a level
  whose cells are tiles of an existing tile set, by a legend from each character to a
  tile name. A character the legend leaves out is no tile; each kept character stays the
  character the scene's map uses for its tile.

      {:ok, chars} = Cauldron.Hearth.Import.TextMap.chars("maps/village.txt")
      legend = Cauldron.Hearth.Import.TextMap.by_glyph(chars, Emberwick.Tiles)
      {:ok, level} = Cauldron.Hearth.Import.TextMap.read("maps/village.txt", Emberwick.Tiles, legend)
  """

  alias Cauldron.Hearth.Import.Level

  @doc "The characters the map at `path` uses, spaces left out."
  @spec chars(Path.t()) :: {:ok, [String.t()]} | {:error, String.t()}
  def chars(path) do
    with {:ok, map} <- parsed(path) do
      {:ok,
       map
       |> positions()
       |> Enum.map(&elem(&1, 1))
       |> Enum.uniq()
       |> Enum.sort()}
    end
  end

  @doc """
  A legend for `chars`: each character whose tile in `tiles` shows it as its glyph (the
  tile first on the sheet when several do), or is named by it.
  """
  @spec by_glyph([String.t()], module()) :: %{String.t() => atom()}
  def by_glyph(chars, tiles) do
    declared = tiles.__cauldron__(:tiles)

    by_glyph =
      for {name, tile} <- Enum.sort_by(declared, &sheet_place/1),
          glyph = Map.get(tile, :glyph),
          glyph != nil,
          reduce: %{} do
        found -> Map.put_new(found, String.first(glyph), name)
      end

    for char <- chars,
        name = Map.get(by_glyph, char) || named(declared, char),
        name != nil,
        into: %{},
        do: {char, name}
  end

  @doc "The map at `path` as a level of `tiles`, each character given a tile by `legend`."
  @spec read(Path.t(), module(), %{String.t() => atom()}) ::
          {:ok, Level.t()} | {:error, String.t()}
  def read(path, tiles, legend) do
    with {:ok, map} <- parsed(path) do
      cells =
        for {at, char} <- positions(map),
            tile = Map.get(legend, char),
            tile != nil,
            into: %{},
            do: {at, tile}

      chars = for {char, tile} <- legend, into: %{}, do: {tile, char}

      if cells == %{} do
        {:error, "no character of the map has a tile in the legend"}
      else
        {:ok,
         %Level{
           name: Path.basename(path),
           size: {map.width, map.height},
           tiles: tiles,
           layers: [%{name: "ground", cells: cells, chars: chars}]
         }}
      end
    end
  end

  defp sheet_place({name, %{frames: [{column, row} | _rest]}}), do: {row, column, name}
  defp sheet_place({name, _tile}), do: {0, 0, name}

  defp parsed(path) do
    case Cauldron2D.Map.parse_file(path) do
      {:ok, map} -> {:ok, map}
      {:error, reason} when is_atom(reason) -> {:error, "#{path}: #{reason}"}
      {:error, reason} -> {:error, "#{path}: #{inspect(reason)}"}
    end
  end

  defp positions(map) do
    for y <- 0..(map.height - 1)//1,
        x <- 0..(map.width - 1)//1,
        char = Cauldron2D.Map.at(map, {x, y}),
        char != " ",
        do: {{x, y}, char}
  end

  defp named(declared, char) do
    Enum.find_value(declared, fn {name, _tile} -> if Atom.to_string(name) == char, do: name end)
  end
end
