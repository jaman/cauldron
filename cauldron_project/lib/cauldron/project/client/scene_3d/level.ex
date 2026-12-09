if match?({:module, _}, Code.ensure_compiled(Cauldron.Project.Client.Scene3D.Terrain)) do
  defmodule Cauldron.Project.Client.Scene3D.Level do
    @moduledoc """
    A 3D level (`Cauldron.Project.Space3D`) put in a `Cauldron3D.Scene.Target`: `upload/3`
    sends the sky, the floor, each block with a color a face, the models and the lights
    once; `frame/4` sends the terrain's cells nearest the viewers a few at a time
    (`Cauldron.Project.Client.Scene3D.Terrain`).

        {changes, state} = Cauldron.Project.Client.Scene3D.Level.upload(target, level, project)
        {more, state} = Cauldron.Project.Client.Scene3D.Level.frame(state, target, level, [{24.0, 20.0}])

    Instance ids: the floor `1`, then the blocks and the models; the terrain's from
    `500_000`. Light ids from `1`.
    """

    alias Cauldron.Project.Client.Scene3D.Terrain
    alias Cauldron.Project.Space3D
    alias Cauldron3D.Formats.Gltf, as: GltfFile

    alias Cauldron3D.Scene.{
      Block,
      Environment,
      Gltf,
      Instance,
      Light,
      Material,
      Target,
      Transform
    }

    @type t :: %{materials: map(), terrain: Terrain.t() | nil}

    @doc "The changes that put `level` of `project` in `target`, and what `frame/4` keeps."
    @spec upload(Target.t(), Space3D.level(), module()) :: {list(), t()}
    def upload(target, level, project) do
      {floor_changes, materials} = floor(target, level, %{})
      {block_changes, materials, next} = blocks(target, level, materials, 2)
      {model_changes, _next} = models(target, level, project, next)

      changes =
        [environment(level.declared.sky)] ++
          floor_changes ++ block_changes ++ model_changes ++ lights(level)

      {changes, %{materials: materials, terrain: Terrain.new(target, level)}}
    end

    @doc "The terrain's next few cells nearest `eyes`."
    @spec frame(t(), Target.t(), Space3D.level(), [{number(), number()}]) :: {list(), t()}
    def frame(state, target, level, eyes) do
      {changes, terrain} = Terrain.frame(state.terrain, target, level, eyes)
      {changes, %{state | terrain: terrain}}
    end

    defp floor(_target, %{declared: %{floor: nil}}, materials), do: {[], materials}

    defp floor(target, level, materials) do
      {width, depth} = level.declared.floor.size
      block = Block.box({width * 1.0, 0.1, depth * 1.0})
      mesh = Target.mesh(target, Block.mesh(block))

      {material, materials} =
        material(target, materials, Space3D.color(level.declared.floor.color))

      instance = %Instance{
        mesh: mesh,
        materials: List.duplicate(material, length(Block.faces(block))),
        transform: %Transform{position: {width / 2, -0.1, depth / 2}}
      }

      {[{:instance, 1, instance}], materials}
    end

    defp blocks(target, level, materials, first) do
      {changes, {materials, next}} =
        Enum.map_reduce(level.blocks, {materials, first}, fn placed, {materials, id} ->
          mesh = Target.mesh(target, Block.mesh(placed.block))
          {face_materials, materials} = colors(target, materials, placed.colors)
          instance = %Instance{mesh: mesh, materials: face_materials, transform: placed.transform}
          {{:instance, id, instance}, {materials, id + 1}}
        end)

      {changes, materials, next}
    end

    defp models(target, level, project, first) do
      Enum.flat_map_reduce(level.declared.models, first, fn model, id ->
        place = %Transform{
          position: float3(model.at),
          rotation: Space3D.turned(model.turn),
          scale: scale(model.scale)
        }

        with {:ok, document} <- GltfFile.read(priv_path(project, model.file)),
             {:ok, placed} <- Gltf.upload(target, document, first_id: id, place: place) do
          {placed.instances, placed.next_id}
        else
          {:error, reason} ->
            raise ArgumentError,
                  "the 3D level's model #{model.file} did not load: #{inspect(reason)}"
        end
      end)
    end

    defp lights(level) do
      level.declared.lights
      |> Enum.with_index(1)
      |> Enum.map(fn {light, id} ->
        {:light, id,
         %Light{
           kind: :point,
           position: float3(light.at),
           color: Space3D.color(light.color),
           range: light.reach * 1.0,
           intensity: light.intensity * 1.0
         }}
      end)
    end

    defp environment(sky) do
      horizon = sky_color(sky, :horizon, {0.75, 0.85, 0.95})

      %Environment{
        sky_top: sky_color(sky, :top, {0.25, 0.45, 0.85}),
        sky_horizon: horizon,
        sky_ground: sky_color(sky, :ground, {0.25, 0.22, 0.2}),
        ambient: sky_color(sky, :ambient, {0.4, 0.45, 0.5}),
        ambient_intensity: Keyword.get(sky, :ambient_intensity, 0.3),
        fog_color: sky_color(sky, :fog_color, horizon),
        fog_density: Keyword.get(sky, :fog, 0.0)
      }
    end

    defp sky_color(sky, key, default) do
      case Keyword.get(sky, key) do
        nil -> default
        hex -> Space3D.color(hex)
      end
    end

    defp colors(target, materials, colors),
      do: Enum.map_reduce(colors, materials, &material(target, &2, &1))

    defp material(target, materials, color) do
      case Map.fetch(materials, color) do
        {:ok, handle} ->
          {handle, materials}

        :error ->
          handle = Target.material(target, %Material{base_color: opaque(color)})
          {handle, Map.put(materials, color, handle)}
      end
    end

    defp opaque({r, g, b}), do: {r, g, b, 1.0}

    defp priv_path(project, "priv/" <> under),
      do: Path.join(:code.priv_dir(project.__cauldron__(:project).app), under)

    defp float3({x, y, z}), do: {x * 1.0, y * 1.0, z * 1.0}

    defp scale(scale) when is_number(scale), do: {scale * 1.0, scale * 1.0, scale * 1.0}
    defp scale({x, y, z}), do: float3({x, y, z})
  end
end
