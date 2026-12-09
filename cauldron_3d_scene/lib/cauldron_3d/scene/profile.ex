defmodule Cauldron3D.Scene.Profile do
  @moduledoc """
  Responsible 3D rendering quality and power presets for `Cauldron3D.Scene.Target`.

  Instead of hand-listing every ray-tracing effect on every surface (which burns battery on
  phones and forces 15+ temporal settle frames on idle desktops), choose a named profile
  matched to the device and workload:

    * `:companion_mobile` — battery-conscious preset for phones and companion desks; uses
      shadow maps and hardware upscaling without continuous ray-tracing passes
    * `:tabletop` — balanced preset for Apple TV and desktop parlor tables; enables hardware
      ray-traced shadows, ray-traced ambient occlusion, and upscaling when supported
    * `:cinema` — high-craft showcase preset adding ray-traced reflections when supported
    * `:action` — high-motion 3D world preset pairing ray-traced shadows with upscaling and
      frame generation when supported

  Every preset automatically filters against `Cauldron3D.Scene.Capabilities`.
  """

  alias Cauldron3D.Scene.{Capabilities, Target}

  @type name :: :companion_mobile | :tabletop | :cinema | :action
  @type effect ::
          :ray_traced_shadows
          | :ray_traced_ambient_occlusion
          | :ray_traced_reflections
          | :ray_traced_global_illumination
          | :upscaling
          | :frame_generation

  @profiles [:companion_mobile, :tabletop, :cinema, :action]

  @doc "Returns all supported rendering profile names."
  @spec list() :: [name()]
  def list, do: @profiles

  @doc """
  Builds `{:effects, effects}` for `profile` filtered by `target_or_caps`.
  """
  @spec effects(name(), Capabilities.t() | Target.t()) :: {:effects, [effect()]}
  def effects(profile, %Capabilities{} = caps) when profile in @profiles do
    {:effects, filter_effects(requested_effects(profile), caps)}
  end

  def effects(profile, target) when profile in @profiles do
    effects(profile, Target.capabilities(target))
  end

  defp requested_effects(:companion_mobile), do: [:upscaling]

  defp requested_effects(:tabletop),
    do: [:ray_traced_shadows, :ray_traced_ambient_occlusion, :upscaling]

  defp requested_effects(:cinema),
    do: [
      :ray_traced_shadows,
      :ray_traced_ambient_occlusion,
      :ray_traced_reflections,
      :upscaling
    ]

  defp requested_effects(:action), do: [:ray_traced_shadows, :upscaling, :frame_generation]

  defp filter_effects(list, %Capabilities{} = caps) do
    Enum.filter(list, &supported?(&1, caps))
  end

  defp supported?(:upscaling, caps), do: caps.upscaling
  defp supported?(:frame_generation, caps), do: caps.frame_generation
  defp supported?(_rt_effect, caps), do: caps.ray_tracing
end
