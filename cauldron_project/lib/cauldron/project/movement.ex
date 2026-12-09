defmodule Cauldron.Project.Movement do
  @moduledoc """
  Moving a thing as far as the world lets it: its solid shapes against other things'
  solid shapes on layers that meet its own, and against the scene's tiles, through
  `Cauldron2D.Shape.Move`. What abilities that move things call.

      {moved, blocked} = Cauldron.Project.Movement.move(world, keeper, {0.13, 0.0})

  A thing with no solid shape moves freely. Distances are in tiles. In a sector-map
  scene the sector engine moves it (`Cauldron.Project.Sectors.move/3`), and in a 3D scene
  its level's walk grid does (`Cauldron.Project.Space3D.move/3`).
  """

  alias Cauldron.Project.{Assets, Scenes, Sectors, Shapes, Space3D, World}
  alias Cauldron2D.Shape.Move

  @type blocked :: %{x: Move.hit() | nil, y: Move.hit() | nil}

  @doc "`thing` moved by `{dx, dy}` tiles as far as it can go, and what stopped each axis."
  @spec move(World.t(), map(), {number(), number()}) :: {map(), blocked()}
  def move(world, thing, delta), do: moved(world.scene.__cauldron__(:space), world, thing, delta)

  defp moved(:sectors, world, thing, delta), do: Sectors.move(world, thing, delta)

  if Code.ensure_loaded?(Cauldron3D.WalkGrid) and Code.ensure_loaded?(Cauldron3D.Scene.Block) do
    defp moved(:three_d, world, thing, delta), do: Space3D.move(world, thing, delta)
  end

  defp moved(:plane, world, thing, delta), do: move_on_plane(world, thing, delta)

  defp move_on_plane(world, thing, {dx, dy}) do
    case Shapes.solids(world, thing) do
      [] ->
        {%{thing | at: add(thing.at, {dx, dy})}, %{x: nil, y: nil}}

      solids ->
        tile = Assets.tile(world.project)
        layers = solids |> Enum.flat_map(& &1.layers) |> Enum.uniq()
        obstacles = obstacles(world, thing, layers, tile)

        result =
          Move.move(Enum.map(solids, & &1.shape), {dx * tile, dy * tile}, obstacles,
            step: tile / 8
          )

        {gone_x, gone_y} = result.by
        {%{thing | at: add(thing.at, {gone_x / tile, gone_y / tile})}, result.blocked}
    end
  end

  @doc "Whether `thing` stands on something: a move one pixel down would be stopped."
  @spec grounded?(World.t(), map()) :: boolean()
  def grounded?(world, thing) do
    {_moved, blocked} = move(world, thing, {0.0, 1 / Assets.tile(world.project)})
    blocked.y != nil
  end

  defp obstacles(world, thing, layers, tile) do
    solids =
      for other <- World.things(world),
          other.id != thing.id,
          other.parent != thing.id,
          thing.parent != other.id,
          placed <- Shapes.solids(world, other),
          Shapes.meet?(world, layers, placed.layers),
          do: {other.id, placed.shape, placed.one_way}

    scene = world.scene
    %{solids: solids, tiles: {tile, &Scenes.tile_rule(scene, &1)}}
  end

  defp add({x, y}, {dx, dy}), do: {x + dx, y + dy}
end
