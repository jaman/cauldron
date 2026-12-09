defmodule Cauldron.Hearth.Import.Tiled do
  @moduledoc """
  A [Tiled](https://www.mapeditor.org) map (`Cauldron2D.Map.Tiled`) read as an import
  level: its tile layers as tile layers, a tile whose properties set `solid`, `collides`,
  `collision` or `blocked` true as solid, and its objects as things — a rectangle or
  ellipse at its middle with its box, a tile object at the middle of its bottom edge, a
  point where it is. An object is named by its class (`type`), or its name without one.

      {:ok, level} = Cauldron.Hearth.Import.Tiled.read("maps/forest.tmj")

  Tiles must be square.
  """

  alias Cauldron.Hearth.Import.Level
  alias Cauldron2D.Map.Tiled

  @solid ~w(solid collides collision blocked)

  @doc "The map at `path`."
  @spec read(Path.t()) :: {:ok, Level.t()} | {:error, String.t()}
  def read(path) do
    with {:ok, map} <- map(path),
         :ok <- square(map.tile_width, map.tile_height) do
      dir = Path.dirname(path)
      sheets = sheets(map, dir)

      {:ok,
       %Level{
         name: Path.basename(path),
         size: {map.width, map.height},
         sheets: sheets,
         layers: for(layer <- map.layers, layer.kind == :tiles, do: tile_layer(layer, sheets)),
         things:
           for(
             layer <- map.layers,
             layer.kind == :objects,
             object <- layer.objects,
             do: thing(object)
           )
       }}
    end
  end

  defp map(path) do
    case Tiled.read(path) do
      {:ok, map} -> {:ok, map}
      {:error, reason} -> {:error, "#{Path.basename(path)}: #{inspect(reason)}"}
    end
  end

  defp square(size, size), do: :ok

  defp square(width, height),
    do: {:error, "the map's tiles are #{width} by #{height}; a scene's tiles are square"}

  defp sheets(map, dir) do
    for tileset <- map.tilesets, tileset.image != nil, into: %{} do
      {tileset.first_gid,
       %{
         name: tileset.name || Path.rootname(Path.basename(tileset.image)),
         image: Path.join(dir, tileset.image),
         tile_size: tileset.tile_width || map.tile_width,
         columns: tileset.columns,
         margin: tileset.margin,
         spacing: tileset.spacing,
         first_gid: tileset.first_gid,
         solid: solid(tileset.tiles)
       }}
    end
  end

  defp solid(tiles) do
    for {id, properties} <- tiles,
        Enum.any?(@solid, &(Map.get(properties, &1) == true)),
        into: MapSet.new(),
        do: id
  end

  defp tile_layer(layer, sheets) do
    firsts = sheets |> Map.keys() |> Enum.sort(:desc)

    cells =
      for {at, gid} <- layer.tiles,
          first = Enum.find(firsts, &(&1 <= gid)),
          first != nil,
          into: %{},
          do: {at, {first, gid - first, Map.get(layer.flips, at, [])}}

    %{name: layer.name, cells: cells}
  end

  defp thing(object) do
    name = present(object.type) || present(object.name) || "object"
    {x, y, width, height} = {object.x, object.y, object.width || 0, object.height || 0}

    cond do
      Map.get(object, :gid) != nil ->
        %{name: name, at: {x + width / 2, y}, fields: object.properties, box: nil}

      width > 0 and height > 0 ->
        %{
          name: name,
          at: {x + width / 2, y + height / 2},
          fields: object.properties,
          box: {x, y, x + width, y + height}
        }

      true ->
        %{name: name, at: {x, y}, fields: object.properties, box: nil}
    end
  end

  defp present(nil), do: nil
  defp present(""), do: nil
  defp present(text), do: text
end
