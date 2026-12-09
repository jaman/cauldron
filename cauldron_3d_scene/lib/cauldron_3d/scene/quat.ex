defmodule Cauldron3D.Scene.Quat do
  @moduledoc """
  Rotations as unit quaternions `{x, y, z, w}`, in the renderer's frame: right-handed,
  +Y up, the camera looking down -Z.

      Cauldron3D.Scene.Quat.yaw_pitch(:math.pi() / 2, -0.2)
  """

  @type t :: {float(), float(), float(), float()}
  @type vec3 :: {number(), number(), number()}

  @doc "No rotation."
  @spec identity() :: t()
  def identity, do: {0.0, 0.0, 0.0, 1.0}

  @doc "A rotation of `angle` radians about `axis` (any length but zero)."
  @spec axis_angle(vec3(), number()) :: t()
  def axis_angle({x, y, z}, angle) do
    size = :math.sqrt(x * x + y * y + z * z)
    half = angle / 2
    scale = :math.sin(half) / size
    {x * scale, y * scale, z * scale, :math.cos(half)}
  end

  @doc "Turn `yaw` radians about +Y, then tilt `pitch` radians about the turned +X."
  @spec yaw_pitch(number(), number()) :: t()
  def yaw_pitch(yaw, pitch),
    do: multiply(axis_angle({0, 1, 0}, yaw), axis_angle({1, 0, 0}, pitch))

  @doc "The rotation `a` applied after `b`."
  @spec multiply(t(), t()) :: t()
  def multiply({ax, ay, az, aw}, {bx, by, bz, bw}) do
    {aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
     aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz}
  end

  @doc "`vector` turned by `rotation`."
  @spec rotate(t(), vec3()) :: {float(), float(), float()}
  def rotate({qx, qy, qz, qw}, {vx, vy, vz}) do
    {tx, ty, tz} = scale(cross({qx, qy, qz}, {vx, vy, vz}), 2)
    {cx, cy, cz} = cross({qx, qy, qz}, {tx, ty, tz})
    {vx + tx * qw + cx, vy + ty * qw + cy, vz + tz * qw + cz}
  end

  @doc "Inverse of a unit quaternion."
  @spec conjugate(t()) :: t()
  def conjugate({x, y, z, w}), do: {-x * 1.0, -y * 1.0, -z * 1.0, w * 1.0}

  @doc "Unit-length quaternion; returns `identity/0` for a zero quaternion."
  @spec normalize(t()) :: t()
  def normalize({x, y, z, w}) do
    len = :math.sqrt(x * x + y * y + z * z + w * w)
    if len < 1.0e-12, do: identity(), else: {x / len, y / len, z / len, w / len}
  end

  @doc "Spherical linear interpolation from `a` to `b` at fraction `t` in `0.0..1.0`."
  @spec slerp(t(), t(), number()) :: t()
  def slerp({ax, ay, az, aw}, {bx, by, bz, bw}, t) do
    t = max(0.0, min(1.0, t * 1.0))
    dot = ax * bx + ay * by + az * bz + aw * bw

    {bx, by, bz, bw, dot} =
      if dot < 0.0, do: {-bx, -by, -bz, -bw, -dot}, else: {bx, by, bz, bw, dot}

    if dot > 0.9995 do
      normalize({
        ax + t * (bx - ax),
        ay + t * (by - ay),
        az + t * (bz - az),
        aw + t * (bw - aw)
      })
    else
      theta = :math.acos(min(1.0, dot))
      sin_t = :math.sin(theta)
      w1 = :math.sin((1.0 - t) * theta) / sin_t
      w2 = :math.sin(t * theta) / sin_t
      {ax * w1 + bx * w2, ay * w1 + by * w2, az * w1 + bz * w2, aw * w1 + bw * w2}
    end
  end

  @doc """
  Rotation looking from `eye` toward `target` with `up` (default `{0, 1, 0}`), matching
  the camera frame (-Z forward, +Y up).
  """
  @spec look_at(vec3(), vec3(), vec3()) :: t()
  def look_at({ex, ey, ez}, {tx, ty, tz}, up \\ {0.0, 1.0, 0.0}) do
    {fx, fy, fz} = {tx - ex, ty - ey, tz - ez}
    horiz = :math.sqrt(fx * fx + fz * fz)
    dist = :math.sqrt(fx * fx + fy * fy + fz * fz)

    if dist < 1.0e-9 do
      identity()
    else
      yaw = :math.atan2(-fx, -fz)
      pitch = :math.atan2(fy, horiz)
      base = yaw_pitch(yaw, pitch)
      apply_roll(base, up)
    end
  end

  defp apply_roll(q, {ux, uy, uz}) when ux == 0 and uy == 1 and uz == 0, do: q

  defp apply_roll(q, {ux, uy, uz}) do
    {rx, ry, rz} = rotate(q, {1.0, 0.0, 0.0})
    {qx, qy, qz} = rotate(q, {0.0, 1.0, 0.0})
    dot_r = ux * rx + uy * ry + uz * rz
    dot_u = ux * qx + uy * qy + uz * qz
    roll = :math.atan2(-dot_r, dot_u)
    multiply(q, axis_angle({0.0, 0.0, -1.0}, roll))
  end

  defp cross({ax, ay, az}, {bx, by, bz}),
    do: {ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx}

  defp scale({x, y, z}, factor), do: {x * factor, y * factor, z * factor}
end
