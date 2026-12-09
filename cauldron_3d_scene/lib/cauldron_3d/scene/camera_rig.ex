defmodule Cauldron3D.Scene.CameraRig do
  @moduledoc """
  Generic damped 3D camera controller producing `%Cauldron3D.Scene.Camera{}` snapshots.

  Supports smooth exponential target transitions (position, look-at/rotation, and FOV),
  orbital pan/dolly offsets, trauma-driven camera shake, instant anchor snaps, and an
  `idle?/1` predicate so render loops skip redundant submits when the camera is settled.
  """

  alias Cauldron3D.Scene.{Camera, Quat}

  @type vec3 :: {float(), float(), float()}

  @type t :: %__MODULE__{
          position: vec3(),
          target_position: vec3(),
          rotation: Quat.t(),
          target_rotation: Quat.t(),
          fov_y: float(),
          target_fov_y: float(),
          near: float(),
          far: float(),
          damping: float(),
          trauma: float(),
          trauma_decay: float(),
          shake_pos: float(),
          shake_rot: float(),
          clock: float(),
          snap_next?: boolean()
        }

  defstruct position: {0.0, 2.0, 4.0},
            target_position: {0.0, 2.0, 4.0},
            rotation: {0.0, 0.0, 0.0, 1.0},
            target_rotation: {0.0, 0.0, 0.0, 1.0},
            fov_y: 0.78,
            target_fov_y: 0.78,
            near: 0.05,
            far: 1000.0,
            damping: 8.0,
            trauma: 0.0,
            trauma_decay: 1.6,
            shake_pos: 0.06,
            shake_rot: 0.025,
            clock: 0.0,
            snap_next?: true

  @doc """
  Builds a camera rig initialized at `position` and `rotation` (or `look_at: target`).
  Options: `:position`, `:rotation`, `:look_at`, `:fov_y`, `:near`, `:far`, `:damping`,
  `:trauma_decay`, `:shake_pos`, `:shake_rot`.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    pos = opts |> Keyword.get(:position, {0.0, 2.0, 4.0}) |> to_f3()
    rot = resolve_rotation(pos, opts)
    fov = Keyword.get(opts, :fov_y, 0.78) * 1.0

    %__MODULE__{
      position: pos,
      target_position: pos,
      rotation: rot,
      target_rotation: rot,
      fov_y: fov,
      target_fov_y: fov,
      near: Keyword.get(opts, :near, 0.05) * 1.0,
      far: Keyword.get(opts, :far, 1000.0) * 1.0,
      damping: Keyword.get(opts, :damping, 8.0) * 1.0,
      trauma_decay: Keyword.get(opts, :trauma_decay, 1.6) * 1.0,
      shake_pos: Keyword.get(opts, :shake_pos, 0.06) * 1.0,
      shake_rot: Keyword.get(opts, :shake_rot, 0.025) * 1.0
    }
  end

  @doc "Sets a smooth damped target (`:position`, `:rotation`, `:look_at`, `:fov_y`)."
  @spec set_target(t(), keyword()) :: t()
  def set_target(%__MODULE__{} = rig, opts) do
    pos =
      case Keyword.fetch(opts, :position) do
        {:ok, p} -> to_f3(p)
        :error -> rig.target_position
      end

    rot = resolve_rotation(pos, opts, rig.target_rotation)

    fov =
      case Keyword.fetch(opts, :fov_y) do
        {:ok, f} -> f * 1.0
        :error -> rig.target_fov_y
      end

    %{rig | target_position: pos, target_rotation: rot, target_fov_y: fov, snap_next?: false}
  end

  @doc "Teleports immediately to the target pose (sets `snap: true` on the next `camera/1`)."
  @spec snap(t(), keyword()) :: t()
  def snap(%__MODULE__{} = rig, opts \\ []) do
    next = set_target(rig, opts)

    %{
      next
      | position: next.target_position,
        rotation: next.target_rotation,
        fov_y: next.target_fov_y,
        snap_next?: true
    }
  end

  @doc """
  Orbits the target camera around `pivot` by `delta_yaw` and `delta_pitch` radians,
  clamping elevation within `min_pitch..max_pitch` (defaults `-1.4..1.4`).
  """
  @spec orbit(t(), {number(), number(), number()}, number(), number(), keyword()) :: t()
  def orbit(%__MODULE__{} = rig, pivot, delta_yaw, delta_pitch, opts \\ []) do
    {px, py, pz} = to_f3(pivot)
    {ex, ey, ez} = rig.target_position
    {ox, oy, oz} = {ex - px, ey - py, ez - pz}
    dist = max(0.05, :math.sqrt(ox * ox + oy * oy + oz * oz))
    min_p = Keyword.get(opts, :min_pitch, -1.4) * 1.0
    max_p = Keyword.get(opts, :max_pitch, 1.4) * 1.0

    yaw = :math.atan2(ox, oz) + delta_yaw
    pitch = clamp(:math.asin(clamp(oy / dist, -1.0, 1.0)) + delta_pitch, min_p, max_p)
    cos_p = :math.cos(pitch)

    next_pos = {
      px + dist * cos_p * :math.sin(yaw),
      py + dist * :math.sin(pitch),
      pz + dist * cos_p * :math.cos(yaw)
    }

    set_target(rig, position: next_pos, look_at: pivot)
  end

  @doc "Moves the target position closer to or farther from `pivot`, clamped to `min_dist..max_dist`."
  @spec dolly(t(), {number(), number(), number()}, number(), {number(), number()}) :: t()
  def dolly(%__MODULE__{} = rig, pivot, factor, {min_d, max_d} \\ {0.4, 30.0}) do
    {px, py, pz} = to_f3(pivot)
    {ex, ey, ez} = rig.target_position
    {ox, oy, oz} = {ex - px, ey - py, ez - pz}
    dist = max(1.0e-5, :math.sqrt(ox * ox + oy * oy + oz * oz))
    next_dist = clamp(dist * factor, min_d * 1.0, max_d * 1.0)
    scale = next_dist / dist
    set_target(rig, position: {px + ox * scale, py + oy * scale, pz + oz * scale}, look_at: pivot)
  end

  @doc "Adds camera shake trauma in `0.0..1.0` (clamped at `1.0`)."
  @spec add_trauma(t(), number()) :: t()
  def add_trauma(%__MODULE__{} = rig, amount) do
    %{rig | trauma: clamp(rig.trauma + amount * 1.0, 0.0, 1.0)}
  end

  @doc "Advances damping and shake decay by `dt` seconds."
  @spec step(t(), number()) :: t()
  def step(%__MODULE__{} = rig, dt) when dt <= 0, do: rig

  def step(%__MODULE__{} = rig, dt) do
    dt = dt * 1.0
    alpha = 1.0 - :math.exp(-rig.damping * dt)
    pos = lerp3(rig.position, rig.target_position, alpha)
    rot = Quat.slerp(rig.rotation, rig.target_rotation, alpha)
    fov = rig.fov_y + (rig.target_fov_y - rig.fov_y) * alpha
    trauma = max(0.0, rig.trauma - rig.trauma_decay * dt)

    %{
      rig
      | position: pos,
        rotation: rot,
        fov_y: fov,
        trauma: trauma,
        clock: rig.clock + dt,
        snap_next?: false
    }
  end

  @doc "Clears the one-shot `snap_next?` flag after submitting the initial mounted camera."
  @spec mark_mounted(t()) :: t()
  def mark_mounted(%__MODULE__{} = rig), do: %{rig | snap_next?: false}

  @doc """
  Advances by `dt` seconds and returns `{next_rig, changes}`.
  Returns `{rig, []}` without building a `%Camera{}` when already `idle?/1`.
  """
  @spec step_changes(t(), number()) :: {t(), [Camera.t()]}
  def step_changes(%__MODULE__{} = rig, dt) do
    if idle?(rig) do
      {rig, []}
    else
      next = step(rig, dt)
      {next, [camera(next)]}
    end
  end

  @doc "True when camera position, rotation, FOV, and trauma have all settled."
  @spec idle?(t()) :: boolean()
  def idle?(%__MODULE__{} = rig) do
    {ax, ay, az} = rig.position
    {bx, by, bz} = rig.target_position
    {rax, ray, raz, raw} = rig.rotation
    {rbx, rby, rbz, rbw} = rig.target_rotation
    pos_err = abs(ax - bx) + abs(ay - by) + abs(az - bz)
    rot_dot = abs(rax * rbx + ray * rby + raz * rbz + raw * rbw)
    fov_err = abs(rig.fov_y - rig.target_fov_y)

    pos_err < 1.0e-4 and rot_dot > 0.99999 and fov_err < 1.0e-4 and rig.trauma < 1.0e-4 and
      not rig.snap_next?
  end

  @doc "Builds the `%Cauldron3D.Scene.Camera{}` for the current rig state (including shake)."
  @spec camera(t()) :: Camera.t()
  def camera(%__MODULE__{} = rig) do
    {pos, rot} = apply_shake(rig)

    %Camera{
      position: pos,
      rotation: rot,
      fov_y: rig.fov_y,
      near: rig.near,
      far: rig.far,
      snap: rig.snap_next?
    }
  end

  defp apply_shake(%__MODULE__{trauma: t, position: pos, rotation: rot}) when t < 1.0e-4,
    do: {pos, rot}

  defp apply_shake(%__MODULE__{} = rig) do
    amp = rig.trauma * rig.trauma
    c = rig.clock
    {px, py, pz} = rig.position

    pos = {
      px + :math.sin(c * 43.0) * rig.shake_pos * amp,
      py + :math.cos(c * 37.0) * rig.shake_pos * amp,
      pz + :math.sin(c * 29.0) * rig.shake_pos * amp * 0.5
    }

    yaw = :math.sin(c * 31.0) * rig.shake_rot * amp
    pitch = :math.cos(c * 41.0) * rig.shake_rot * amp
    rot = Quat.multiply(rig.rotation, Quat.yaw_pitch(yaw, pitch))
    {pos, rot}
  end

  defp resolve_rotation(pos, opts, fallback \\ Quat.identity()) do
    cond do
      Keyword.has_key?(opts, :rotation) ->
        Quat.normalize(Keyword.fetch!(opts, :rotation))

      Keyword.has_key?(opts, :look_at) ->
        Quat.look_at(pos, Keyword.fetch!(opts, :look_at))

      true ->
        fallback
    end
  end

  defp to_f3({x, y, z}), do: {x * 1.0, y * 1.0, z * 1.0}

  defp lerp3({ax, ay, az}, {bx, by, bz}, t) do
    {ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t}
  end

  defp clamp(v, lo, hi), do: max(lo, min(hi, v))
end
