defmodule Cauldron.Hearth.Import.GameMaker do
  @moduledoc """
  A room of a GameMaker game's data file (`Cauldron2D.GameMaker.Data`) read as an import
  level: GameMaker Studio 2 tile layers, and the tiles GameMaker Studio 1 rooms and asset
  layers place one by one, as tile layers, deepest first; instances as things named by
  their object, a leading `obj_` or `o_` left out.

      {:ok, rooms} = Cauldron.Hearth.Import.GameMaker.levels("game/data.win")
      {:ok, level} = Cauldron.Hearth.Import.GameMaker.read("game/data.win", "rm_town")

  The grid is the room's tileset tiles' size, or the most common width of its placed
  tiles. A placed tile larger than the grid covers every cell under it, each cut its part;
  a placed tile off the grid lands in the cells its top left falls in. Tiles must be
  square. Background layers and scaled placed tiles are not carried over; the level's
  `report` says how many there were.
  """

  alias Cauldron.Hearth.Import.Level
  alias Cauldron2D.GameMaker.{Data, Pictures}
  alias Cauldron2D.GameMaker.Room.Tile

  @doc "The names of the game's rooms, in order."
  @spec levels(Path.t()) :: {:ok, [String.t()]} | {:error, String.t()}
  def levels(path) do
    with {:ok, data} <- data(path), do: {:ok, Enum.map(data.rooms, & &1.name)}
  end

  @doc "Room `name` of the data file at `path`."
  @spec read(Path.t(), String.t()) :: {:ok, Level.t()} | {:error, String.t()}
  def read(path, name) do
    with {:ok, data} <- data(path),
         {:ok, room} <- room(data, name),
         {:ok, pictures} <- pictures(data) do
      level(data, pictures, room)
    end
  end

  @doc "`room` of `data` as a level, its tiles cut from `pictures`."
  @spec level(Data.t(), Pictures.t(), Cauldron2D.GameMaker.Room.t()) ::
          {:ok, Level.t()} | {:error, String.t()}
  def level(%Data{} = data, pictures, room) do
    grid_layers = for layer <- room.layers, match?({:tiles, _map}, layer.content), do: layer
    placed = placed_tiles(room)

    with {:ok, grid} <- grid(data, grid_layers, placed) do
      {width, height} = room.size
      {tileset_layers, tileset_sheets} = tileset_layers(data, pictures, grid_layers, grid)
      {placed_layers, placed_sheets, unplaced} = placed_layers(data, pictures, placed, grid)

      {:ok,
       %Level{
         name: room.name,
         size: {div(width + grid - 1, grid), div(height + grid - 1, grid)},
         sheets: Map.merge(tileset_sheets, placed_sheets),
         layers:
           (tileset_layers ++ placed_layers)
           |> Enum.sort_by(& &1.depth, :desc)
           |> Enum.map(&Map.delete(&1, :depth)),
         things: Enum.map(room.instances, &thing(data, &1, grid)),
         report: report(room, unplaced)
       }}
    end
  end

  defp data(path) do
    case Data.read(path) do
      {:ok, data} -> {:ok, data}
      {:error, reason} -> {:error, "#{Path.basename(path)}: #{inspect(reason)}"}
    end
  end

  defp room(data, name) do
    case Enum.find(data.rooms, &(&1.name == name)) do
      nil -> {:error, "no room named #{name}"}
      room -> {:ok, room}
    end
  end

  defp pictures(data) do
    case Pictures.new(data) do
      {:ok, pictures} -> {:ok, pictures}
      {:error, reason} -> {:error, "the texture pages: #{inspect(reason)}"}
    end
  end

  defp placed_tiles(room) do
    layered =
      for layer <- room.layers,
          {:assets, %{tiles: tiles}} <- [layer.content],
          tile <- tiles,
          do: {layer.depth, :sprite, tile}

    Enum.map(room.tiles, &{&1.depth || 0, :background, &1}) ++ layered
  end

  defp grid(data, [first | _rest], _placed) do
    {:tiles, %{tileset: tileset}} = first.content
    %{tiles: %{size: {width, height}}} = Enum.at(data.backgrounds, tileset)

    if width == height,
      do: {:ok, width},
      else: {:error, "the room's tiles are #{width} by #{height}; a scene's tiles are square"}
  end

  defp grid(_data, [], []), do: {:ok, 32}

  defp grid(_data, [], placed) do
    {width, _count} =
      placed
      |> Enum.map(fn {_depth, _kind, %Tile{source: {_x, _y, width, height}}} ->
        min(width, height)
      end)
      |> Enum.frequencies()
      |> Enum.max_by(fn {width, count} -> {count, width} end)

    {:ok, width}
  end

  defp tileset_layers(data, pictures, layers, grid) do
    Enum.map_reduce(layers, %{}, fn layer, sheets ->
      {:tiles, %{tileset: tileset, cells: rows}} = layer.content
      background = Enum.at(data.backgrounds, tileset)
      id = {:tileset, tileset}

      cells =
        for {row, y} <- rows |> Tuple.to_list() |> Enum.with_index(),
            {{tile, flags}, x} <- row |> Tuple.to_list() |> Enum.with_index(),
            into: %{},
            do: {{x, y}, {id, tile, flips(flags)}}

      used = cells |> Map.values() |> Enum.map(&elem(&1, 1)) |> MapSet.new()
      known = sheets |> Map.get(id, %{pictures: %{}}) |> Map.fetch!(:pictures)

      cut =
        for index <- used, not Map.has_key?(known, index), into: known do
          {index, rgba(Pictures.tile(pictures, background, index), grid)}
        end

      sheet = %{name: background.name, tile_size: grid, pictures: cut, solid: MapSet.new()}
      {%{name: layer.name, depth: layer.depth, cells: cells}, Map.put(sheets, id, sheet)}
    end)
  end

  defp placed_layers(data, pictures, placed, grid) do
    {kept, unplaced} =
      Enum.split_with(placed, fn {_depth, _kind, tile} -> tile.scale == {1.0, 1.0} end)

    {parts, sheets} =
      Enum.flat_map_reduce(kept, %{}, fn {depth, kind, tile}, sheets ->
        split(data, pictures, depth, kind, tile, grid, sheets)
      end)

    layers =
      parts
      |> Enum.group_by(fn {depth, _at, _cell} -> depth end)
      |> Enum.map(fn {depth, parts} ->
        %{
          name: "tiles at depth #{if depth < 0, do: "minus #{-depth}", else: depth}",
          depth: depth,
          cells: Map.new(parts, fn {_depth, at, cell} -> {at, cell} end)
        }
      end)

    {layers, sheets, length(unplaced)}
  end

  defp split(data, pictures, depth, kind, tile, grid, sheets) do
    {sx, sy, width, height} = tile.source
    {px, py} = tile.position
    id = {kind, tile.picture}

    sheet =
      Map.get(sheets, id, %{
        name: picture_name(data, kind, tile.picture),
        tile_size: grid,
        pictures: %{},
        index: %{},
        solid: MapSet.new()
      })

    {parts, sheet} =
      for oy <- 0..(height - 1)//grid, ox <- 0..(width - 1)//grid, reduce: {[], sheet} do
        {parts, sheet} ->
          rectangle = {sx + ox, sy + oy, min(grid, width - ox), min(grid, height - oy)}
          {index, sheet} = indexed(data, pictures, kind, tile.picture, rectangle, grid, sheet)
          at = {div(px + ox, grid), div(py + oy, grid)}
          {[{depth, at, {id, index, []}} | parts], sheet}
      end

    {Enum.reverse(parts), Map.put(sheets, id, sheet)}
  end

  defp indexed(data, pictures, kind, picture, rectangle, grid, sheet) do
    case Map.fetch(sheet.index, rectangle) do
      {:ok, index} ->
        {index, sheet}

      :error ->
        index = map_size(sheet.index)
        pixels = rgba(cut(data, pictures, kind, picture, rectangle), grid)

        {index,
         %{
           sheet
           | index: Map.put(sheet.index, rectangle, index),
             pictures: Map.put(sheet.pictures, index, pixels)
         }}
    end
  end

  defp cut(data, pictures, :background, picture, rectangle),
    do: Pictures.tile(pictures, Enum.at(data.backgrounds, picture), rectangle)

  defp cut(data, pictures, :sprite, picture, rectangle),
    do: Pictures.sprite_part(pictures, Enum.at(data.sprites, picture), rectangle)

  defp picture_name(data, :background, picture),
    do: Enum.at(data.backgrounds, picture).name <> " part"

  defp picture_name(data, :sprite, picture), do: Enum.at(data.sprites, picture).name <> " part"

  defp rgba(raster, grid) do
    pixels = FrenchCurve.Raster.to_rgba_binary(raster)
    {width, height} = {raster.width, raster.height}

    for y <- 0..(grid - 1), x <- 0..(grid - 1), into: <<>> do
      if x < width and y < height,
        do: binary_part(pixels, (y * width + x) * 4, 4),
        else: <<0, 0, 0, 0>>
    end
  end

  defp flips(flags) do
    base = if :rotate in flags, do: [:diagonal, :horizontal], else: []
    base = if :mirror in flags, do: toggle(base, :horizontal), else: base
    if :flip in flags, do: toggle(base, :vertical), else: base
  end

  defp toggle(flips, flip),
    do: if(flip in flips, do: List.delete(flips, flip), else: [flip | flips])

  defp thing(data, instance, grid) do
    {x, y} = instance.position
    name = Enum.at(data.objects, instance.object).name

    %{
      name: String.replace(name, ~r/\A(obj|o)_/i, ""),
      at: {x / grid, y / grid},
      fields: %{},
      box: nil
    }
  end

  defp report(room, unplaced) do
    backgrounds =
      Enum.count(room.layers, &match?({:background, _map}, &1.content)) + length(room.backdrops)

    [
      if(backgrounds > 0, do: "#{backgrounds} background layers were not carried over"),
      if(unplaced > 0, do: "#{unplaced} scaled placed tiles were not carried over")
    ]
    |> Enum.reject(&is_nil/1)
  end
end
