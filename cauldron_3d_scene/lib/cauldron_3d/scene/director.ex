defmodule Cauldron3D.Scene.Director do
  @moduledoc """
  Demand-driven 3D stage coordinator for `Cauldron3D.Scene.Target`.

  Owns a `Cauldron3D.Scene.CameraRig`, a `Cauldron3D.Scene.LightRig`, a power-aware
  `Cauldron3D.Scene.Profile`, and tick scheduling state so 3D scenes default to **0% GPU**
  when idle:

    1. `mount_changes/1` emits the initial profile `{:effects, ...}`, snapped camera, and
       lights, then marks the camera rig mounted so static scenes start `idle?/1 == true`.
    2. `step/2` submits camera/light updates **only** when a rig is actively moving or
       transitioning, and never submits no-op frames once settled.
    3. `ensure_tick/3` schedules a single timer message only while animations are active,
       eliminating hand-rolled unconditional `33ms` loops.
  """

  alias Cauldron3D.Scene.{CameraRig, LightRig, Profile, Target}

  @type t :: %__MODULE__{
          target: Target.t(),
          profile: Profile.name(),
          camera_rig: CameraRig.t(),
          light_rig: LightRig.t(),
          tick_ms: pos_integer(),
          ticking?: boolean()
        }

  @enforce_keys [:target, :camera_rig, :light_rig]
  defstruct [
    :target,
    :camera_rig,
    :light_rig,
    profile: :tabletop,
    tick_ms: 33,
    ticking?: false
  ]

  @doc """
  Creates a new director for `target`.

  Required options: `:camera_rig`, `:light_rig`.
  Optional: `:profile` (default `:tabletop`), `:tick_ms` (default `33`).
  """
  @spec new(Target.t(), keyword()) :: t()
  def new(target, opts) when is_list(opts) do
    %__MODULE__{
      target: target,
      camera_rig: Keyword.fetch!(opts, :camera_rig),
      light_rig: Keyword.fetch!(opts, :light_rig),
      profile: Keyword.get(opts, :profile, :tabletop),
      tick_ms: Keyword.get(opts, :tick_ms, 33),
      ticking?: false
    }
  end

  @doc """
  Returns `{mounted_director, changes}` containing the profile `{:effects, ...}`, initial
  snapped camera, and initial lighting changes, clearing `camera_rig.snap_next?` so static
  scenes start settled (`idle?/1 == true`).
  """
  @spec mount_changes(t()) :: {t(), [term()]}
  def mount_changes(%__MODULE__{} = director) do
    changes =
      [
        Profile.effects(director.profile, director.target),
        CameraRig.camera(director.camera_rig)
        | LightRig.changes(director.light_rig)
      ]

    {%{director | camera_rig: CameraRig.mark_mounted(director.camera_rig)}, changes}
  end

  @doc "Sets a smooth damped camera target on the owned `CameraRig`."
  @spec set_camera(t(), keyword()) :: t()
  def set_camera(%__MODULE__{camera_rig: rig} = director, opts),
    do: %{director | camera_rig: CameraRig.set_target(rig, opts)}

  @doc "Teleports the camera immediately to `opts` and submits the snapped pose."
  @spec snap_camera(t(), keyword()) :: t()
  def snap_camera(%__MODULE__{camera_rig: rig, target: target} = director, opts) do
    snapped = CameraRig.snap(rig, opts)
    Target.submit(target, [CameraRig.camera(snapped)])
    %{director | camera_rig: CameraRig.mark_mounted(snapped)}
  end

  @doc "Orbits the camera around `pivot` by `delta_yaw` and `delta_pitch` radians."
  @spec orbit(t(), CameraRig.vec3(), number(), number(), keyword()) :: t()
  def orbit(%__MODULE__{camera_rig: rig} = director, pivot, delta_yaw, delta_pitch, opts \\ []) do
    %{director | camera_rig: CameraRig.orbit(rig, pivot, delta_yaw, delta_pitch, opts)}
  end

  @doc "Dollies the camera toward or away from `pivot` by `factor` within `{min_dist, max_dist}`."
  @spec dolly(t(), CameraRig.vec3(), number(), {number(), number()}) :: t()
  def dolly(%__MODULE__{camera_rig: rig} = director, pivot, factor, bounds \\ {0.5, 40.0}) do
    %{director | camera_rig: CameraRig.dolly(rig, pivot, factor, bounds)}
  end

  @doc "Adds trauma-driven camera shake in `0.0..1.0`."
  @spec add_trauma(t(), number()) :: t()
  def add_trauma(%__MODULE__{camera_rig: rig} = director, amount) do
    %{director | camera_rig: CameraRig.add_trauma(rig, amount)}
  end

  @doc "Starts a smooth lighting and environment transition."
  @spec transition_lights(t(), struct(), map(), keyword()) :: t()
  def transition_lights(%__MODULE__{light_rig: rig} = director, env, lights, opts \\ []) do
    %{director | light_rig: LightRig.transition(rig, env, lights, opts)}
  end

  @doc "Triggers a transient light pulse (e.g. storm lightning or spell flash)."
  @spec pulse_light(t(), LightRig.light_id(), keyword()) :: t()
  def pulse_light(%__MODULE__{light_rig: rig} = director, id, opts \\ []) do
    %{director | light_rig: LightRig.pulse(rig, id, opts)}
  end

  @doc "Enables or pauses continuous light flicker, submitting steady lights when paused."
  @spec set_flicker_enabled(t(), boolean()) :: t()
  def set_flicker_enabled(%__MODULE__{light_rig: rig, target: target} = director, enabled?)
      when is_boolean(enabled?) do
    next_rig = LightRig.set_flicker_enabled(rig, enabled?)
    unless enabled?, do: Target.submit(target, LightRig.changes(next_rig))
    %{director | light_rig: next_rig}
  end

  @doc "Current `%Cauldron3D.Scene.Camera{}` snapshot."
  @spec camera(t()) :: Cauldron3D.Scene.Camera.t()
  def camera(%__MODULE__{camera_rig: rig}), do: CameraRig.camera(rig)

  @doc "True when camera, lighting, and optional caller `extra_idle?` are all settled."
  @spec idle?(t(), boolean()) :: boolean()
  def idle?(%__MODULE__{camera_rig: cam, light_rig: lights}, extra_idle? \\ true)
      when is_boolean(extra_idle?) do
    extra_idle? and CameraRig.idle?(cam) and LightRig.idle?(lights)
  end

  @doc """
  Advances camera and lighting by `dt` seconds, submitting only when at least one rig was
  active. Clears `ticking?: false` and returns `{next_director, :active | :idle}`.
  """
  @spec step(t(), number()) :: {t(), :active | :idle}
  def step(%__MODULE__{} = director, dt) do
    {cam, cam_changes} = CameraRig.step_changes(director.camera_rig, dt)
    {lights, light_changes} = LightRig.step_changes(director.light_rig, dt)
    changes = cam_changes ++ light_changes

    if changes != [] do
      Target.submit(director.target, changes)
    end

    next = %{director | camera_rig: cam, light_rig: lights, ticking?: false}
    status = if idle?(next), do: :idle, else: :active
    {next, status}
  end

  @doc """
  Schedules a single timer message (`Process.send_after/3`) only when not already ticking
  and either the director is active or `extra_active?` is `true`.

  Options: `:pid` (default `self()`), `:msg` (default `:tick`).
  """
  @spec ensure_tick(t(), boolean(), keyword()) :: t()
  def ensure_tick(director, extra_active? \\ false, opts \\ [])

  def ensure_tick(%__MODULE__{ticking?: true} = director, _extra_active?, _opts), do: director

  def ensure_tick(%__MODULE__{} = director, extra_active?, opts) when is_boolean(extra_active?) do
    if idle?(director) and not extra_active? do
      director
    else
      pid = Keyword.get(opts, :pid, self())
      msg = Keyword.get(opts, :msg, :tick)
      Process.send_after(pid, msg, director.tick_ms)
      %{director | ticking?: true}
    end
  end
end
