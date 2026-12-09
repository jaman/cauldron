defmodule Cauldron.Hearth.Import.Sheet do
  @moduledoc """
  The tiles an imported level uses, cut from its sheets, flipped as its cells place them,
  scaled to the game's tile size and packed into one new sheet, sixteen tiles a row.

      {:ok, packed} = Cauldron.Hearth.Import.Sheet.pack(level, 32)
      File.write!("priv/art/cave_tiles.png", packed.png)
      packed.tiles
      #=> [%{cell: {"dungeon", 12, []}, name: :dungeon_12, at: {0, 0}, solid?: false, color: "#4a3b2c"}, ...]

  A tile is named by its sheet's name and its index, with `_h`, `_v` and `_d` for its
  flips, and a count after a name two tiles would share. A sheet's image path is read
  relative to `base`; a sheet with `pictures` (each tile's RGBA by its index, `tile_size`
  square) gives its tiles already cut. A tile past the edge of its sheet's picture is
  transparent. Scaling takes the nearest pixel.
  """

  alias Cauldron.Hearth.Import.Level

  @columns 16

  @type tile :: %{
          cell: Level.cell(),
          name: atom(),
          at: {non_neg_integer(), non_neg_integer()},
          solid?: boolean(),
          color: String.t()
        }

  @doc """
  The new sheet for every distinct cell in `level`'s layers, at `tile` pixels a tile:
  `%{png, tiles}`, or `{:error, message}` for a picture that cannot be read or tiles that
  are not square.
  """
  @spec pack(Level.t(), pos_integer(), Path.t()) ::
          {:ok, %{png: binary(), tiles: [tile()]}} | {:error, String.t()}
  def pack(%Level{} = level, tile, base \\ ".") do
    cells =
      level.layers
      |> Enum.flat_map(&Map.values(&1.cells))
      |> Enum.uniq()
      |> Enum.sort()

    with {:ok, pictures} <- pictures(level.sheets, cells, base) do
      tiles =
        cells
        |> Enum.with_index()
        |> Enum.map(fn {{sheet_id, index, flips} = cell, place} ->
          sheet = Map.fetch!(level.sheets, sheet_id)

          pixels =
            sheet |> tile_pixels(pictures, sheet_id, index) |> flipped(flips, sheet.tile_size)

          scaled = scale(pixels, sheet.tile_size, tile)

          %{
            cell: cell,
            name: name(sheet.name, index, flips),
            at: {rem(place, @columns), div(place, @columns)},
            solid?: MapSet.member?(sheet.solid, index),
            color: color(scaled),
            pixels: scaled
          }
        end)

      tiles = unique_names(tiles)
      {:ok, %{png: png(tiles, tile), tiles: Enum.map(tiles, &Map.delete(&1, :pixels))}}
    end
  end

  defp unique_names(tiles) do
    {named, _seen} =
      Enum.map_reduce(tiles, %{}, fn tile, seen ->
        count = Map.get(seen, tile.name, 0) + 1
        name = if count == 1, do: tile.name, else: :"#{tile.name}_#{count}"
        {%{tile | name: name}, Map.put(seen, tile.name, count)}
      end)

    named
  end

  defp tile_pixels(%{pictures: cut}, _pictures, _sheet_id, index), do: Map.fetch!(cut, index)

  defp tile_pixels(sheet, pictures, sheet_id, index),
    do: cut(sheet, Map.fetch!(pictures, sheet_id), index)

  defp pictures(sheets, cells, base) do
    cells
    |> Enum.map(&elem(&1, 0))
    |> Enum.uniq()
    |> Enum.reject(&Map.has_key?(Map.fetch!(sheets, &1), :pictures))
    |> Enum.reduce_while({:ok, %{}}, fn id, {:ok, read} ->
      sheet = Map.fetch!(sheets, id)

      case picture(sheet.image, base) do
        {:ok, picture} -> {:cont, {:ok, Map.put(read, id, picture)}}
        {:error, reason} -> {:halt, {:error, "the picture of #{sheet.name}: #{reason}"}}
      end
    end)
  end

  defp picture({width, height, rgba}, _base), do: {:ok, {width, height, rgba}}

  defp picture(path, base) when is_binary(path) do
    with {:ok, bytes} <- File.read(Path.expand(path, base)) |> reason(),
         {:ok, raster} <- bytes |> Linocut.Png.decode() |> reason() do
      {:ok, {raster.width, raster.height, FrenchCurve.Raster.to_rgba_binary(raster)}}
    end
  end

  defp reason({:ok, value}), do: {:ok, value}

  defp reason({:error, reason}) when is_atom(reason),
    do: {:error, :file.format_error(reason) |> to_string()}

  defp reason({:error, reason}), do: {:error, inspect(reason)}

  defp cut(sheet, {width, height, rgba}, index) do
    size = sheet.tile_size
    step = size + sheet.spacing
    columns = sheet.columns || max(div(width - 2 * sheet.margin + sheet.spacing, step), 1)
    left = sheet.margin + rem(index, columns) * step
    top = sheet.margin + div(index, columns) * step

    for y <- top..(top + size - 1), into: <<>> do
      row(rgba, width, height, left, y, size)
    end
  end

  defp row(rgba, width, height, left, y, size) do
    for x <- left..(left + size - 1), into: <<>> do
      if x >= 0 and x < width and y >= 0 and y < height,
        do: binary_part(rgba, (y * width + x) * 4, 4),
        else: <<0, 0, 0, 0>>
    end
  end

  defp flipped(pixels, flips, size) do
    rows = for y <- 0..(size - 1), do: binary_part(pixels, y * size * 4, size * 4)
    rows = if :diagonal in flips, do: transposed(rows, size), else: rows
    rows = if :horizontal in flips, do: Enum.map(rows, &reversed/1), else: rows
    rows = if :vertical in flips, do: Enum.reverse(rows), else: rows
    IO.iodata_to_binary(rows)
  end

  defp reversed(row),
    do:
      for(<<pixel::binary-size(4) <- row>>, do: pixel) |> Enum.reverse() |> IO.iodata_to_binary()

  defp transposed(rows, size) do
    pixels = Enum.map(rows, fn row -> for <<pixel::binary-size(4) <- row>>, do: pixel end)
    grid = pixels |> Enum.map(&List.to_tuple/1) |> List.to_tuple()

    for x <- 0..(size - 1) do
      for y <- 0..(size - 1), into: <<>>, do: grid |> elem(y) |> elem(x)
    end
  end

  defp scale(pixels, from, from), do: pixels

  defp scale(pixels, from, to) do
    for y <- 0..(to - 1), x <- 0..(to - 1), into: <<>> do
      binary_part(pixels, (div(y * from, to) * from + div(x * from, to)) * 4, 4)
    end
  end

  @doc "The tile size every tile set of `project` uses: its art's tile, or 32 without art."
  @spec tile_size(module()) :: pos_integer()
  def tile_size(project) do
    case project.__cauldron__(:project).art do
      nil -> 32
      art -> art.__cauldron__(:tile)
    end
  end

  @doc "The mean color of `pixels`' mostly opaque pixels (RGBA), as `\"#rrggbb\"`."
  @spec color(binary()) :: String.t()
  def color(pixels) do
    seen = for <<r, g, b, a <- pixels>>, a >= 128, do: {r, g, b}

    case seen do
      [] ->
        "#000000"

      seen ->
        count = length(seen)

        {r, g, b} =
          Enum.reduce(seen, {0, 0, 0}, fn {r, g, b}, {sr, sg, sb} -> {sr + r, sg + g, sb + b} end)

        "#" <> Enum.map_join([r, g, b], &hex(div(&1, count)))
    end
  end

  defp hex(value),
    do: value |> Integer.to_string(16) |> String.pad_leading(2, "0") |> String.downcase()

  defp png([], tile),
    do: FrenchCurve.Png.encode(tile, tile, :binary.copy(<<0, 0, 0, 0>>, tile * tile))

  defp png(tiles, tile) do
    rows = div(length(tiles) + @columns - 1, @columns)
    columns = min(length(tiles), @columns)
    blank = :binary.copy(<<0, 0, 0, 0>>, tile * tile)

    rgba =
      tiles
      |> Enum.map(& &1.pixels)
      |> Enum.concat(List.duplicate(blank, rows * columns - length(tiles)))
      |> Enum.chunk_every(columns)
      |> Enum.map(fn row_tiles ->
        for y <- 0..(tile - 1),
            tile_pixels <- row_tiles,
            do: binary_part(tile_pixels, y * tile * 4, tile * 4)
      end)
      |> IO.iodata_to_binary()

    FrenchCurve.Png.encode(columns * tile, rows * tile, rgba)
  end

  defp name(sheet, index, flips) do
    suffix =
      [horizontal: "h", vertical: "v", diagonal: "d"]
      |> Enum.filter(fn {flip, _letter} -> flip in flips end)
      |> Enum.map_join(fn {_flip, letter} -> letter end)

    [snake(sheet), Integer.to_string(index), suffix]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("_")
    |> String.to_atom()
  end

  @doc "`text` as a snake-case name: lower case, runs of other characters as `_`, never starting with a digit."
  @spec snake(String.t()) :: String.t()
  def snake(text) do
    text
    |> Macro.underscore()
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
    |> case do
      "" -> "tile"
      <<digit, _rest::binary>> = name when digit in ?0..?9 -> "t_" <> name
      name -> name
    end
  end
end
