if match?({:module, _}, Code.ensure_compiled(Cauldron.Project.Client.Scene3D.Level)) and
     match?({:module, _}, Code.ensure_compiled(Cauldron.Project.Client.Scene3D.Figures)) and
     Code.ensure_loaded?(Cauldron3D.Scene.Billboards) do
  defmodule Cauldron.Project.Client.Scene3D do
    @moduledoc """
    A 3D view of a scene as the scene a client draws: a `:gpu` (`Cauldron2D.Client.Game`)
    that puts the scene's level in once (`Cauldron.Project.Client.Scene3D.Level`), then
    each frame draws the terrain cells coming into reach, every thing of a kind with a
    model as that model (`Cauldron.Project.Client.Scene3D.Figures`) and every other thing
    as its art's picture, upright where it stands and turned to the camera (all but the
    player's own thing when the camera is at its eye), lights each thing whose kind gives
    light, and puts the camera behind the player's own thing, or at its eye for a thing
    that walks by the player's eye, turned by the look's heading and pitch. A terminal with
    no graphics card draws the same changes on the CPU.

        scene = Cauldron.Project.Client.Scene3D.build(view, look)
        {changes, cache} = scene.gpu.(target, nil, {1280, 720}, 1.0)

    The camera's aspect is left to the picture when its pixels are square, and set from
    the size and the pixel aspect otherwise (`Cauldron3D.Scene.Camera`).
    """

    alias Cauldron.Project.{Assets, Space3D}
    alias Cauldron.Project.Client.Scene3D.{Figures, Level}
    alias Cauldron2D.Atlas
    alias Cauldron3D.Scene.{Billboards, Camera, Instance, Light, Material, Quat, Target, Texture}

    @boards 1_000_000
    @first_thing_light 1_000_000
    @eye 1.6
    @behind 5.5
    @above 2.6
    @lamp 1.5
    @size {960, 540}

    @doc "The 3D scene for `view`."
    @spec build(map(), map()) :: map()
    def build(view, look) do
      %{
        focus: view.focus,
        bounds: :unbounded,
        cell: fn _position -> :void end,
        movers: [],
        screen: view.screen,
        native: @size,
        gpu_size: @size,
        gpu: gpu(view, look)
      }
    end

    @doc "The `:gpu` closure for `view` seen with `look`: `fn target, cache, size, pixel_aspect -> {changes, cache} end`."
    @spec gpu(map(), map()) :: (Target.t(),
                                map()
                                | nil,
                                {pos_integer(), pos_integer()},
                                number() ->
                                  {list(), map()})
    def gpu(view, look) do
      fn target, cache, size, pixel_aspect ->
        level = Space3D.level(view.scene)
        {level_changes, cache} = uploaded(target, cache, view, level)
        {cell_changes, cache} = cells(target, cache, view, level)
        {figure_changes, cache, others} = figures(target, cache, view, level)
        {board_changes, cache} = boards(target, cache, view, look, level, others)
        {light_changes, cache} = thing_lights(cache, view, level)
        camera = camera(view, look, level, shown_aspect(size, pixel_aspect))

        {level_changes ++
           cell_changes ++ figure_changes ++ board_changes ++ light_changes ++ [camera], cache}
      end
    end

    defp uploaded(target, nil, view, level) do
      {changes, state} = Level.upload(target, level, view.project)

      {changes,
       %{
         level: state,
         figures: Figures.new(),
         pictures: %{},
         board_mesh: nil,
         thing_lights: 0
       }}
    end

    defp uploaded(_target, cache, _view, _level), do: {[], cache}

    defp cells(target, cache, view, level) do
      {changes, state} = Level.frame(cache.level, target, level, [view.focus])
      {changes, %{cache | level: state}}
    end

    defp figures(target, cache, view, level) do
      {changes, figures, others} = Figures.frame(cache.figures, target, view, level, seen(view))
      {changes, %{cache | figures: figures}, others}
    end

    defp boards(target, cache, view, look, level, things) do
      atlas = Atlas.fetch(Assets.install(view.project))
      tile = atlas.tile

      {boards, pictures} =
        Enum.map_reduce(things, cache.pictures, fn thing, pictures ->
          key = Cauldron2D.Art.key(thing.art, thing.picture)
          sprite = Atlas.entry(atlas, key).sprite
          pictures = Map.put_new_lazy(pictures, key, fn -> picture_material(target, sprite) end)
          {x, y} = thing.at
          uv = if thing.mirror, do: {1.0, 0.0, 0.0, 1.0}, else: {0.0, 0.0, 1.0, 1.0}

          {%{
             at: {x * 1.0, Space3D.height(level, thing.at), y * 1.0},
             size: {sprite.width / tile, sprite.height / tile},
             key: key,
             uv: uv,
             anchor: :bottom,
             upright: true
           }, pictures}
        end)

      cache = %{cache | pictures: pictures}

      case Billboards.mesh(boards, camera(view, look, level, nil)) do
        {nil, _keys} ->
          {[{:remove_instance, @boards}], cache}

        {mesh, keys} ->
          {mesh_changes, handle, cache} = board_mesh(target, cache, mesh)
          materials = Enum.map(keys, &Map.fetch!(pictures, &1))
          instance = %Instance{mesh: handle, materials: materials, shadows: false}
          {mesh_changes ++ [{:instance, @boards, instance}], cache}
      end
    end

    defp seen(%{me: %{eye: true, thing: own}} = view),
      do: Enum.reject(view.things, &(&1.id == own))

    defp seen(view), do: view.things

    defp board_mesh(target, %{board_mesh: nil} = cache, mesh) do
      handle = Target.mesh(target, mesh)
      {[], handle, %{cache | board_mesh: handle}}
    end

    defp board_mesh(_target, %{board_mesh: handle} = cache, mesh),
      do: {[{:mesh, handle.id, mesh}], handle, cache}

    defp picture_material(target, sprite) do
      texture =
        Target.texture(target, %Texture{
          width: sprite.width,
          height: sprite.height,
          pixels: Cauldron2D.Raster.to_rgba_binary(sprite.raster)
        })

      Target.material(target, %Material{base_texture: texture, alpha_cutoff: 0.5})
    end

    defp thing_lights(cache, view, level) do
      lights =
        view.lights
        |> Enum.with_index(@first_thing_light)
        |> Enum.map(fn {light, id} ->
          {x, y} = light.at

          {:light, id,
           %Light{
             kind: :point,
             position:
               {x * 1.0, Space3D.height(level, light.at) + (light.height || @lamp), y * 1.0},
             color: Space3D.color(light.color),
             range: light.reach * 1.0,
             intensity: 2.0
           }}
        end)

      count = length(lights)

      gone =
        for id <- (@first_thing_light + count)..(@first_thing_light + cache.thing_lights - 1)//1,
            do: {:remove_light, id}

      {lights ++ gone, %{cache | thing_lights: count}}
    end

    defp shown_aspect(_size, pixel_aspect) when pixel_aspect == 1, do: nil
    defp shown_aspect({width, height}, pixel_aspect), do: width * pixel_aspect / height

    defp camera(%{me: %{at: {x, y}} = me}, look, level, aspect) do
      heading = Map.get(look, :heading) || me.heading || 0.0
      pitch = Map.get(look, :pitch, 0.0)
      yaw = :math.atan2(-:math.cos(heading), -:math.sin(heading))
      ground = Space3D.height(level, {x, y})

      if me.eye do
        %Camera{
          position: {x * 1.0, ground + @eye, y * 1.0},
          rotation: Quat.yaw_pitch(yaw, pitch),
          aspect: aspect,
          fov_y: 1.1
        }
      else
        %Camera{
          position:
            {x - :math.cos(heading) * @behind, ground + @above, y - :math.sin(heading) * @behind},
          rotation: Quat.yaw_pitch(yaw, pitch - 0.32),
          aspect: aspect,
          fov_y: 1.1
        }
      end
    end

    defp camera(view, _look, level, aspect) do
      {x, y} = view.focus

      %Camera{
        position: {x * 1.0, Space3D.height(level, view.focus) + 12.0, y + 10.0},
        rotation: Quat.yaw_pitch(0.0, -0.8),
        aspect: aspect,
        fov_y: 1.1
      }
    end
  end
end
