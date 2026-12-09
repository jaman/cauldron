if match?({:module, _}, Code.ensure_compiled(Cauldron.Project.Space3D)) and
     Code.ensure_loaded?(Cauldron3D.Scene.OpenWorld) do
  defmodule Cauldron.Project.Client.Scene3D.Terrain do
    @moduledoc """
    A 3D level's terrain (`Cauldron.Scene3D`'s `terrain`) put in a
    `Cauldron3D.Scene.Target` a few cells a frame, nearest the viewers first: each cell's
    ground colored by its ground kinds, its water, and one mesh for each kind of its
    things and for each cover, with the props' colors on their vertices, so a cell is a
    handful of instances for every renderer.

        terrain = Cauldron.Project.Client.Scene3D.Terrain.new(target, level)
        {changes, terrain} = Cauldron.Project.Client.Scene3D.Terrain.frame(terrain, target, level, [{24.0, 20.0}])

    `new/2` is `nil` for a level with a floor, and `frame/4` then sends nothing. Instance
    ids start at `500_000`, sixteen for each cell.
    """

    alias Cauldron.OpenWorld.{Cell, Window}
    alias Cauldron.OpenWorld.Map, as: Ground
    alias Cauldron.Project.Space3D
    alias Cauldron3D.Scene.{Instance, Material, Mesh, OpenWorld, Target, Transform}

    @first 500_000
    @per_cell 16
    @cells_a_frame 4
    @skirt 0.5
    @cover_size {0.8, 1.3}

    @type t :: %{
            pending: [Cell.address()],
            slots: %{Cell.address() => non_neg_integer()},
            painted: %{atom() => Mesh.t()},
            plain: Cauldron3D.Scene.Handle.t(),
            water: Cauldron3D.Scene.Handle.t() | nil
          }

    @doc "The terrain of `level` with no cell sent yet, or `nil` for a level with a floor."
    @spec new(Target.t(), Space3D.level()) :: t() | nil
    def new(_target, %{ground: nil}), do: nil

    def new(target, level) do
      addresses = level.ground.cells |> Map.keys() |> Enum.sort()

      %{
        pending: addresses,
        slots: addresses |> Enum.with_index() |> Map.new(),
        painted: Map.new(level.props, fn {name, prop} -> {name, painted(prop)} end),
        plain: Target.material(target, %Material{}),
        water: water_material(target, level.declared.terrain.water)
      }
    end

    @doc "The changes sending the next few cells nearest `eyes`."
    @spec frame(t() | nil, Target.t(), Space3D.level(), [{number(), number()}]) ::
            {list(), t() | nil}
    def frame(nil, _target, _level, _eyes), do: {[], nil}
    def frame(%{pending: []} = terrain, _target, _level, _eyes), do: {[], terrain}

    def frame(terrain, target, level, eyes) do
      {now, later} =
        terrain.pending
        |> Enum.sort_by(&nearest(level.ground, &1, eyes))
        |> Enum.split(@cells_a_frame)

      changes = Enum.flat_map(now, &cell(terrain, target, level, &1))
      {changes, %{terrain | pending: later}}
    end

    defp cell(terrain, target, level, address) do
      first = @first + Map.fetch!(terrain.slots, address) * @per_cell
      origin = OpenWorld.origin(level.ground, address)
      shown = level.declared.terrain

      placed =
        [
          ground(level.ground, address, shown.colors),
          water(level.ground, address, shown.water)
        ] ++
          things(terrain, level.ground, address, origin, shown.things) ++
          cover(terrain, level.ground, address, shown.cover)

      for {{look, mesh}, offset} <- Enum.with_index(placed), mesh != nil do
        {:instance, first + offset,
         %Instance{
           mesh: Target.mesh(target, mesh),
           materials: [material(terrain, look)],
           transform: origin,
           shadows: look != :water
         }}
      end
    end

    defp material(terrain, :water), do: terrain.water
    defp material(terrain, _look), do: terrain.plain

    defp ground(map, address, colors) do
      case OpenWorld.ground(map, address, step: 1, skirt: @skirt) do
        nil -> {:ground, nil}
        mesh -> {:ground, %{mesh | colors: ground_colors(mesh, colors)}}
      end
    end

    defp water(_map, _address, nil), do: {:water, nil}
    defp water(map, address, _color), do: {:water, OpenWorld.water(map, address)}

    defp ground_colors(%Mesh{colors: nil} = mesh, [first | _others]),
      do: :binary.copy(rgba(Space3D.color(first)), Mesh.vertex_count(mesh))

    defp ground_colors(%Mesh{colors: kinds}, colors) do
      shades = colors |> Enum.map(&Space3D.color/1) |> pad_to_four()

      for <<a, b, c, d <- kinds>>, into: <<>> do
        rgba(mixed(shades, [a, b, c, d]))
      end
    end

    defp pad_to_four(shades), do: Enum.take(shades ++ List.duplicate(List.last(shades), 4), 4)

    defp mixed([first | _rest] = shades, amounts) do
      case Enum.sum(amounts) do
        0 ->
          first

        total ->
          shades
          |> Enum.zip(amounts)
          |> Enum.reduce({0.0, 0.0, 0.0}, fn {{r, g, b}, amount}, {mr, mg, mb} ->
            share = amount / total
            {mr + r * share, mg + g * share, mb + b * share}
          end)
      end
    end

    defp things(terrain, map, address, origin, kinds) do
      standing = map |> Ground.cell(address) |> Map.fetch!(:things) |> Enum.group_by(& &1.kind)

      for {kind, prop} <- kinds do
        meshes =
          for thing <- Map.get(standing, kind, []),
              do: Mesh.placed(Map.fetch!(terrain.painted, prop), stood(map, thing, origin))

        {prop, joined(meshes)}
      end
    end

    defp stood(map, thing, %Transform{position: {ox, _oy, oz}}) do
      {x, y} = thing.position
      height = (Ground.height(map, thing.position) || 0.0) + thing.height

      %Transform{
        position: {x - ox, height, y - oz},
        rotation: Space3D.turned(thing.turn),
        scale: {thing.scale, thing.scale, thing.scale}
      }
    end

    defp cover(terrain, map, address, covers) do
      for {options, seed} <- Enum.with_index(covers) do
        prop = Keyword.fetch!(options, :prop)

        scatter =
          OpenWorld.cover(map, address,
            kind: Keyword.get(options, :kind, 0),
            per: Keyword.fetch!(options, :per),
            size: @cover_size,
            seed: seed
          )

        meshes =
          for <<x::little-float-32, y::little-float-32, z::little-float-32,
                scale::little-float-32, qx::little-float-32, qy::little-float-32,
                qz::little-float-32, qw::little-float-32 <- scatter.placements>> do
            Mesh.placed(Map.fetch!(terrain.painted, prop), %Transform{
              position: {x, y, z},
              rotation: {qx, qy, qz, qw},
              scale: {scale, scale, scale}
            })
          end

        {prop, joined(meshes)}
      end
    end

    defp joined([]), do: nil
    defp joined(meshes), do: %{Mesh.joined(meshes) | parts: []}

    defp painted(%{mesh: mesh, colors: colors}) do
      colored =
        mesh.parts
        |> Enum.zip(colors)
        |> Enum.reduce(%{}, fn {{first, count}, color}, colored ->
          for <<index::little-32 <- binary_part(mesh.indices, first * 4, count * 4)>>,
            reduce: colored,
            do: (colored -> Map.put(colored, index, color))
        end)

      colors =
        for vertex <- 0..(Mesh.vertex_count(mesh) - 1)//1,
            into: <<>>,
            do: rgba(Map.get(colored, vertex, {1.0, 1.0, 1.0}))

      %{mesh | colors: colors, parts: []}
    end

    defp water_material(_target, nil), do: nil

    defp water_material(target, color) do
      {r, g, b} = Space3D.color(color)

      Target.material(target, %Material{
        base_color: {r, g, b, 0.75},
        alpha_mode: :blend,
        roughness: 0.2
      })
    end

    defp rgba({r, g, b}), do: <<round(r * 255), round(g * 255), round(b * 255), 255>>

    defp nearest(map, address, eyes),
      do: eyes |> Enum.map(&Window.distance(map, address, &1)) |> Enum.min(fn -> 0.0 end)
  end
end
