if Code.ensure_loaded?(Cauldron3D.Render) and
     Code.ensure_loaded?(Cauldron2D.Raster) and
     Code.ensure_loaded?(Cauldron3D.Formats.Gltf.Rig) do
  defmodule Cauldron3D.Scene.Character.Baker do
    @moduledoc """
    Offscreen 3D-to-2D sprite baker bridging `Cauldron3D.Scene.Character` into
    `Cauldron2D.Atlas`.

    Renders a posed 3D character (and any equipped gear) across standard Cauldron2D facings
    (`:front`, `:front_side`, `:side`, `:back_side`, `:back`) and animation timestamps using
    `Cauldron3D.Scene.Software`, returning `Cauldron2D.Raster` frames ready for
    `Cauldron2D.Atlas.put/4`.
    """

    alias Cauldron2D.Raster
    alias Cauldron3D.Formats.Gltf
    alias Cauldron3D.Formats.Gltf.Clip

    alias Cauldron3D.Scene.{
      Camera,
      Character,
      Environment,
      Light,
      Quat,
      Software,
      Target,
      Transform
    }

    @pose_angles %{
      front: 0.0,
      front_side: :math.pi() / 4,
      side: :math.pi() / 2,
      back_side: 3 * :math.pi() / 4,
      back: :math.pi()
    }

    @default_poses [:front, :back, :side]

    @chroma_key {1.0, 0.0, 1.0}

    @doc """
    Bakes a 3D mannequin + gear setup into a multi-pose 2D sprite table
    `%{frames: [Raster.t()], poses: %{pose => [Raster.t()]}}`.

    ## Options

      * `:size` — `{width, height}` of each output frame in pixels. Default `{32, 48}`
      * `:poses` — list of poses from `[:front, :front_side, :side, :back_side, :back]`.
        Default `[:front, :back, :side]`
      * `:clip` — optional glTF animation clip to sample
      * `:times` — list of timestamps in seconds to render per pose. Default `[0.0]`
      * `:distance` — camera distance from character center in meters. Default `3.0`
      * `:focus_y` — camera look-at height in meters. Default `0.9`
      * `:fov_y` — camera vertical FOV in radians. Default `0.65`
      * `:transparent` — when `true`, renders against a chroma-key sky and replaces
        background pixels with transparent `{0, 0, 0, 0}` for clean 2D sprite compositing.
        Default `false`
      * `:setup` — optional `fn character, target -> {:ok, character, changes} end` hook for
        equipping wardrobe items before baking
      * `:timeout` — per-frame software render timeout in milliseconds. Default `5_000`
    """
    @spec bake(Gltf.t(), keyword()) ::
            {:ok, %{frames: [Raster.t()], poses: %{atom() => [Raster.t()]}}} | {:error, term()}
    def bake(%Gltf{} = base_document, opts \\ []) do
      {width, height} = Keyword.get(opts, :size, {32, 48})
      poses = Keyword.get(opts, :poses, @default_poses)
      clip = Keyword.get(opts, :clip)
      times = Keyword.get(opts, :times, [0.0])
      setup = Keyword.get(opts, :setup, fn char, _target -> {:ok, char, []} end)
      timeout = Keyword.get(opts, :timeout, 5_000)

      caller = self()

      with {:ok, software} <-
             Software.open(
               width: width,
               height: height,
               present: fn rgba, w, h -> send(caller, {:baked_frame, rgba, w, h}) end
             ) do
        try do
          run_bake(software, base_document, setup, poses, clip, times, opts, timeout)
        after
          Software.close(software)
        end
      end
    end

    defp run_bake(software, base_document, setup, poses, clip, times, opts, timeout) do
      with {:ok, character, init_changes} <- Character.upload(software, base_document),
           {:ok, character, equip_changes} <- setup.(character, software) do
        transparent? = Keyword.get(opts, :transparent, false)

        env =
          if transparent? do
            %Environment{
              ambient: {0.45, 0.45, 0.45},
              exposure: 1.0,
              sky_top: @chroma_key,
              sky_horizon: @chroma_key,
              sky_ground: @chroma_key
            }
          else
            %Environment{ambient: {0.45, 0.45, 0.45}, exposure: 1.0}
          end

        env_changes = [
          env,
          {:light, 1,
           %Light{
             kind: :directional,
             direction: {-0.4, -0.8, -0.5},
             color: {1.0, 0.98, 0.95},
             intensity: 1.6
           }}
        ]

        Target.submit(software, env_changes ++ init_changes ++ equip_changes)
        sync_software(software, timeout)

        baked_poses =
          Map.new(poses, fn pose_name ->
            {pose_name, bake_pose(software, character, pose_name, clip, times, opts, timeout)}
          end)

        primary_frames = Map.get(baked_poses, :front) || Map.fetch!(baked_poses, hd(poses))
        {:ok, %{frames: primary_frames, poses: baked_poses}}
      end
    end

    defp bake_pose(software, character, pose_name, clip, times, opts, timeout) do
      Enum.map(times, &render_frame(software, character, pose_name, clip, &1, opts, timeout))
    end

    defp render_frame(software, character, pose_name, clip, time, opts, timeout) do
      yaw = Map.fetch!(@pose_angles, pose_name)
      distance = Keyword.get(opts, :distance, 3.0)
      focus_y = Keyword.get(opts, :focus_y, 0.9)
      fov_y = Keyword.get(opts, :fov_y, 0.65)

      sample = if clip, do: Clip.sample(clip, time, loop: true), else: Clip.empty()
      place = Transform.new(rotation: Quat.axis_angle({0.0, 1.0, 0.0}, yaw))
      pose_changes = Character.pose(character, sample, place)

      camera = %Camera{
        position: {0.0, focus_y, -distance},
        rotation: Quat.look_at({0.0, focus_y, -distance}, {0.0, focus_y, 0.0}),
        fov_y: fov_y
      }

      Target.submit(software, pose_changes ++ [camera])
      {:ok, rgba, w, h} = await_frame(timeout)
      pixels = if Keyword.get(opts, :transparent, false), do: strip_chroma(rgba), else: rgba
      Raster.from_rgba(w, h, pixels)
    end

    defp strip_chroma(rgba) do
      for <<r, g, b, a <- rgba>>, into: <<>> do
        if r > 220 and g < 35 and b > 220, do: <<0, 0, 0, 0>>, else: <<r, g, b, a>>
      end
    end

    defp sync_software(software, timeout) do
      if :sys.get_state(software.server).due? do
        await_frame(timeout)
      end

      flush_frames()
    end

    defp flush_frames do
      receive do
        {:baked_frame, _rgba, _w, _h} -> flush_frames()
      after
        0 -> :ok
      end
    end

    defp await_frame(timeout) do
      receive do
        {:baked_frame, rgba, w, h} -> {:ok, rgba, w, h}
      after
        timeout -> raise "timed out waiting for software baked frame"
      end
    end
  end
end
