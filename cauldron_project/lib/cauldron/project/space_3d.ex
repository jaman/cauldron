if Code.ensure_loaded?(Cauldron3D.WalkGrid) and Code.ensure_loaded?(Cauldron3D.Scene.Block) do
  defmodule Cauldron.Project.Space3D do
    @moduledoc """
    A scene's 3D level (`Cauldron.Scene3D`), built once and kept: its blocks made into
    meshes and placed, its props, its terrain's cells in a `Cauldron.OpenWorld.Map`, and
    the walk grid things move on and stand on (`Cauldron3D.WalkGrid`), walled by the
    blocks between knee and head height, by the models' and the terrain things' `solid`
    discs, by ground steeper than the terrain's `steepest` and by water deeper than a
    knee. A thing at the scene's `{x, y}` stands at `{x, height(level, {x, y}), y}` and
    walks with a person's radius, `0.3` tiles, within the floor or the scene's size.

        level = Cauldron.Project.Space3D.level(Emberwick.Square)
        Cauldron.Project.Space3D.height(level, {24.0, 20.6})
        {moved, blocked} = Cauldron.Project.Space3D.move(world, keeper, {0.1, 0.0})

    A game with 3D scenes depends on `cauldron_3d_scene`, `cauldron_3d` and
    `cauldron_3d_formats`.
    """

    alias Cauldron.OpenWorld.{Cell, Store}
    alias Cauldron.OpenWorld.Map, as: Ground
    alias Cauldron.Project.World
    alias Cauldron3D.Scene.{Block, Mesh, Transform}
    alias Cauldron3D.{Skeleton, WalkGrid}

    @radius 0.3
    @cell 0.1
    @wade 0.4

    @type color :: {float(), float(), float()}
    @type placed :: %{block: Block.t(), transform: Transform.t(), colors: [color()]}
    @type prop :: %{mesh: Mesh.t(), colors: [color()], solid: number() | nil}
    @type level :: %{
            declared: map(),
            size: {number(), number()},
            blocks: [placed()],
            props: %{atom() => prop()},
            ground: Ground.t() | nil,
            grid: WalkGrid.t()
          }

    @doc "The level of `scene`'s `scene_3d`, built once and kept."
    @spec level(module()) :: level()
    def level(scene) do
      case :persistent_term.get({__MODULE__, scene}, nil) do
        nil -> build(scene)
        level -> level
      end
    end

    @doc "Drops the kept level of `scene`, so its next use builds it again."
    @spec forget(module()) :: :ok
    def forget(scene) do
      :persistent_term.erase({__MODULE__, scene})
      :ok
    end

    @doc """
    How high a thing stands at the scene's `point`: on the ground or on a block it can step
    onto, or on the terrain's ground outside where things walk.
    """
    @spec height(level(), {number(), number()}) :: float()
    def height(level, {x, y}) do
      point = {x * 1.0, y * 1.0}
      WalkGrid.height(level.grid, point) || ground_height(level.ground, point)
    end

    @doc "`thing` moved by `{dx, dy}` tiles as far as the walk grid lets it, and what stopped it."
    @spec move(World.t(), map(), {number(), number()}) :: {map(), %{x: term(), y: term()}}
    def move(%World{} = world, thing, {dx, dy}) do
      grid = level(world.scene).grid
      {x, y} = thing.at
      wanted = {x + dx, y + dy}
      reached = WalkGrid.slide(grid, {x * 1.0, y * 1.0}, wanted, @radius)
      {rx, ry} = reached

      {%{thing | at: reached},
       %{
         x: if(rx != elem(wanted, 0), do: {:wall, nil}),
         y: if(ry != elem(wanted, 1), do: {:wall, nil})
       }}
    end

    @doc "A color, `\"#rrggbb\"` or `{r, g, b}` bytes, as each channel from 0 to 1."
    @spec color(String.t() | {byte(), byte(), byte()}) :: color()
    def color({r, g, b}) when is_integer(r) and is_integer(g) and is_integer(b),
      do: {r / 255, g / 255, b / 255}

    def color("#" <> <<r::binary-size(2), g::binary-size(2), b::binary-size(2)>>),
      do: {channel(r), channel(g), channel(b)}

    @doc "The rotation of `angle` radians about the vertical, as a quaternion `{x, y, z, w}`."
    @spec turned(number()) :: {float(), float(), float(), float()}
    def turned(angle), do: {0.0, :math.sin(angle / 2), 0.0, :math.cos(angle / 2)}

    defp channel(hex), do: String.to_integer(hex, 16) / 255

    defp build(scene) do
      declared = scene.__cauldron__(:scene_3d).__cauldron__(:level)
      {width, depth} = size = walk_size(declared, scene)
      blocks = Enum.map(declared.blocks, &placed/1)
      props = Map.new(declared.props, fn {name, prop} -> {name, prop(prop)} end)
      ground = ground(declared.terrain)

      sources =
        for %{block: block, transform: transform} <- blocks do
          mesh = Block.mesh(block)

          {positions(mesh.vertices), mesh.indices,
           Skeleton.transform(transform.position, transform.rotation)}
        end

      grid =
        WalkGrid.build(
          {{0.0, 0.0}, {width * 1.0, depth * 1.0}},
          sources,
          [cell: @cell, discs: model_discs(declared) ++ thing_discs(declared, props, ground)] ++
            ground_options(declared.terrain, ground)
        )

      level = %{
        declared: declared,
        size: size,
        blocks: blocks,
        props: props,
        ground: ground,
        grid: grid
      }

      :persistent_term.put({__MODULE__, scene}, level)
      level
    end

    defp walk_size(%{floor: %{size: size}}, _scene), do: size

    defp walk_size(%{floor: nil}, scene) do
      case scene.__cauldron__(:size) do
        {_width, _depth} = size ->
          size

        nil ->
          raise ArgumentError,
                "#{inspect(scene)} has a terrain and no size: give the scene a size {width, depth}"
      end
    end

    defp ground(nil), do: nil

    defp ground(terrain) do
      {columns, rows} = terrain.cells
      empty = Ground.new(cell_size: terrain.cell_size, samples: terrain.samples)

      for column <- columns, row <- rows, reduce: empty do
        ground -> with_cell(ground, terrain.store, {column, row})
      end
    end

    defp with_cell(ground, store, address) do
      case Store.fetch(store, address) do
        {:ok, %Cell{} = cell} ->
          Ground.put(ground, cell)

        :none ->
          ground

        {:error, reason} ->
          raise ArgumentError,
                "the terrain's store #{inspect(store)} failed on cell #{inspect(address)}: #{inspect(reason)}"
      end
    end

    defp ground_options(nil, nil), do: []

    defp ground_options(terrain, ground) do
      [
        ground: &Ground.height(ground, &1),
        water: &Ground.water(ground, &1),
        steepest: terrain.steepest,
        wade: @wade
      ]
    end

    defp ground_height(nil, _point), do: 0.0
    defp ground_height(ground, point), do: Ground.height(ground, point) || 0.0

    defp model_discs(declared) do
      for %{solid: radius, at: {x, _y, z}} <- declared.models,
          radius != nil,
          do: {{x * 1.0, z * 1.0}, radius * 1.0}
    end

    defp thing_discs(_declared, _props, nil), do: []

    defp thing_discs(declared, props, ground) do
      kinds = Map.new(declared.terrain.things)

      for {_address, cell} <- ground.cells,
          thing <- cell.things,
          radius = solid(thing, Map.get(kinds, thing.kind), props),
          radius > 0,
          do: {thing.position, radius * thing.scale}
    end

    defp solid(%{radius: radius}, _prop, _props) when radius > 0, do: radius

    defp solid(_thing, prop, props) do
      case Map.get(props, prop) do
        %{solid: radius} when is_number(radius) -> radius
        _not_solid -> 0.0
      end
    end

    defp prop(%{blocks: blocks, solid: solid}) do
      placed = Enum.map(blocks, &placed/1)

      %{
        mesh:
          placed
          |> Enum.map(&Mesh.placed(Block.mesh(&1.block), &1.transform))
          |> Mesh.joined(),
        colors: Enum.flat_map(placed, & &1.colors),
        solid: solid
      }
    end

    defp placed(declared) do
      block = block(declared)
      faces = Block.faces(block)
      base = color(declared.color)

      %{
        block: block,
        transform: %Transform{position: float3(declared.at), rotation: turned(declared.turn)},
        colors: Enum.map(faces, &face_color(declared.faces, &1, base))
      }
    end

    defp face_color(faces, face, base) do
      case Keyword.get(faces, face) do
        nil -> base
        hex -> color(hex)
      end
    end

    defp block(%{kind: :box, size: size}), do: Block.box(size)
    defp block(%{kind: :wedge, size: size}), do: Block.wedge(size)
    defp block(%{kind: :stairs, size: size, steps: steps}), do: Block.stairs(size, steps)

    defp block(%{kind: :cylinder, size: {radius, height}, sides: sides}),
      do: Block.cylinder(radius, height, sides)

    defp block(%{kind: :arch, size: size, thickness: thickness, sides: sides}),
      do: Block.arch(size, thickness, sides)

    defp float3({x, y, z}), do: {x * 1.0, y * 1.0, z * 1.0}

    defp positions(vertices) do
      for <<position::binary-size(12), _rest::binary-size(36) <- vertices>>,
        into: <<>>,
        do: position
    end
  end
end
