defmodule Cauldron.Hearth.Import.Ldtk do
  @moduledoc """
  A level of an [LDtk](https://ldtk.io) project (`Cauldron2D.Map.Ldtk`) read as an
  import level: its Tiles and AutoLayer layers as tile layers (a cell holding several
  tiles stacked as several layers), its IntGrid layers as regions named by their values'
  identifiers, and its entities as things with their fields.

      {:ok, names} = Cauldron.Hearth.Import.Ldtk.levels("maps/world.ldtk")
      {:ok, level} = Cauldron.Hearth.Import.Ldtk.read("maps/world.ldtk", "Level_0")
  """

  alias Cauldron.Hearth.Import.Level
  alias Cauldron2D.Map.Ldtk

  @doc "The names of the project's levels, in order."
  @spec levels(Path.t()) :: {:ok, [String.t()]} | {:error, String.t()}
  def levels(path) do
    with {:ok, project} <- project(path), do: {:ok, Enum.map(project.levels, & &1.name)}
  end

  @doc "Level `name` of the project at `path`."
  @spec read(Path.t(), String.t()) :: {:ok, Level.t()} | {:error, String.t()}
  def read(path, name) do
    with {:ok, project} <- project(path),
         {:ok, level} <- found(Ldtk.level(project, name), name) do
      grid = project.grid_size
      dir = Path.dirname(path)
      bottom_first = Enum.reverse(level.layers)

      {:ok,
       %Level{
         name: level.name,
         size: {div(level.width, grid), div(level.height, grid)},
         sheets: sheets(project.tilesets, dir),
         layers: Enum.flat_map(bottom_first, &tile_layers(&1, grid)),
         regions: for(layer <- bottom_first, layer.kind == :int_grid, do: region(layer, grid)),
         things:
           for(
             layer <- bottom_first,
             layer.kind == :entities,
             entity <- layer.entities,
             do: thing(entity, layer, grid)
           )
       }}
    end
  end

  defp project(path) do
    case Ldtk.read(path) do
      {:ok, project} -> {:ok, project}
      {:error, reason} -> {:error, "#{Path.basename(path)}: #{inspect(reason)}"}
    end
  end

  defp found(nil, name), do: {:error, "no level named #{name}"}
  defp found(level, _name), do: {:ok, level}

  defp sheets(tilesets, dir) do
    for {uid, tileset} <- tilesets, tileset.path != nil, into: %{} do
      {uid,
       %{
         name: tileset.name,
         image: Path.join(dir, tileset.path),
         tile_size: tileset.grid_size,
         columns: tileset.columns,
         margin: tileset.padding,
         spacing: tileset.spacing,
         solid: MapSet.new()
       }}
    end
  end

  defp tile_layers(%{tiles: tiles, tileset: tileset} = layer, grid) when tiles != [] do
    tiles
    |> Enum.group_by(& &1.at)
    |> Enum.flat_map(fn {at, stack} ->
      stack |> Enum.with_index() |> Enum.map(fn {tile, depth} -> {depth, at, tile} end)
    end)
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.map(fn {depth, placed} ->
      cells =
        for {_depth, at, tile} <- placed,
            into: %{},
            do: {cell(at, layer.grid_size, grid), {tileset, tile.tile, tile.flips}}

      %{name: if(depth == 0, do: layer.name, else: "#{layer.name}_#{depth + 1}"), cells: cells}
    end)
  end

  defp tile_layers(_layer, _grid), do: []

  defp region(layer, grid) do
    cells =
      for {at, value} <- layer.values,
          into: %{},
          do: {cell(at, layer.grid_size, grid), Map.get(layer.names, value) || "value_#{value}"}

    %{name: layer.name, cells: cells}
  end

  defp thing(entity, layer, grid) do
    scale = layer.grid_size / grid

    %{
      name: entity.name,
      at: {entity.x * scale, entity.y * scale},
      fields: entity.fields,
      box: nil
    }
  end

  defp cell({x, y}, size, size), do: {x, y}
  defp cell({x, y}, size, grid), do: {div(x * size, grid), div(y * size, grid)}
end
