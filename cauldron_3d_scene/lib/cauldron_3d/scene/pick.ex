defmodule Cauldron3D.Scene.Pick do
  @moduledoc """
  Generic 3D screen-space raycasting, primitive intersection, and 3D manipulation math
  over `Cauldron3D.Scene.Camera` and `Cauldron3D.Scene.Transform`.

  Converts pixel coordinates from touch (`CauldronNative`) or mouse (`CauldronGPU`) events
  into world-space rays (`screen_ray/4`), tests rays against spheres, axis-aligned boxes,
  oriented boxes, and planes, picks the closest tagged collider (`pick/2`), and computes
  rotary dial angles (`rotary_angle/4`) or linear slider offsets (`axis_drag/4`).
  """

  alias Cauldron3D.Scene.{Camera, Quat, Transform}

  @type vec3 :: {float(), float(), float()}
  @type ray :: %{origin: vec3(), direction: vec3()}
  @type hit :: %{t: float(), point: vec3()}
  @type pick_hit :: %{id: term(), t: float(), point: vec3()}
  @type collider ::
          {:sphere, term(), vec3(), number()}
          | {:aabb, term(), vec3(), vec3()}
          | {:obb, term(), Transform.t(), vec3()}

  @epsilon 1.0e-7

  @doc """
  Casts a world-space ray from `camera` through screen pixel `(px, py)` in a surface of
  size `width × height` (origin at top-left, respecting `camera.viewport` and `camera.aspect`).
  """
  @spec screen_ray(Camera.t(), number(), number(), {number(), number()}) :: ray()
  def screen_ray(%Camera{} = camera, width, height, {px, py})
      when width > 0 and height > 0 do
    {vx, vy, vw, vh} = camera.viewport
    vp_x = vx * width
    vp_y = vy * height
    vp_w = max(1.0, vw * width)
    vp_h = max(1.0, vh * height)

    ndc_x = (px - vp_x) / vp_w * 2.0 - 1.0
    ndc_y = 1.0 - (py - vp_y) / vp_h * 2.0
    aspect = camera.aspect || vp_w / vp_h
    tan_half = :math.tan(camera.fov_y / 2.0)

    local_dir = normalize({ndc_x * aspect * tan_half, ndc_y * tan_half, -1.0})
    world_dir = normalize(Quat.rotate(camera.rotation, local_dir))
    {ox, oy, oz} = camera.position
    %{origin: {ox * 1.0, oy * 1.0, oz * 1.0}, direction: world_dir}
  end

  @doc "Intersects `ray` with a sphere at `center` of `radius`. Returns `{:ok, hit}` or `:miss`."
  @spec ray_sphere(ray(), {number(), number(), number()}, number()) :: {:ok, hit()} | :miss
  def ray_sphere(%{origin: origin, direction: dir}, center, radius) when radius > 0 do
    oc = sub(origin, to_f3(center))
    b = dot(oc, dir)
    c = dot(oc, oc) - radius * radius
    disc = b * b - c

    if disc < 0.0 do
      :miss
    else
      root = :math.sqrt(disc)
      t = first_positive(-b - root, -b + root)
      hit_at(origin, dir, t)
    end
  end

  @doc """
  Intersects `ray` with an axis-aligned bounding box `{min_corner, max_corner}` using the
  slab method. Returns `{:ok, hit}` or `:miss`.
  """
  @spec ray_aabb(ray(), {number(), number(), number()}, {number(), number(), number()}) ::
          {:ok, hit()} | :miss
  def ray_aabb(%{origin: {ox, oy, oz} = origin, direction: {dx, dy, dz} = dir}, min_c, max_c) do
    {min_x, min_y, min_z} = to_f3(min_c)
    {max_x, max_y, max_z} = to_f3(max_c)

    with {:ok, tx1, tx2} <- slab(ox, dx, min_x, max_x),
         {:ok, ty1, ty2} <- slab(oy, dy, min_y, max_y),
         {:ok, tz1, tz2} <- slab(oz, dz, min_z, max_z) do
      aabb_hit(origin, dir, max(max(tx1, ty1), tz1), min(min(tx2, ty2), tz2))
    end
  end

  defp aabb_hit(origin, dir, t_near, t_far) when t_far >= t_near and t_far >= 0.0 do
    hit_at(origin, dir, if(t_near >= 0.0, do: t_near, else: t_far))
  end

  defp aabb_hit(_origin, _dir, _t_near, _t_far), do: :miss

  @doc """
  Intersects `ray` with an oriented bounding box centered at `transform` with local
  `half_extents` (`{hx, hy, hz}` before `transform.scale`).
  """
  @spec ray_obb(ray(), Transform.t(), {number(), number(), number()}) :: {:ok, hit()} | :miss
  def ray_obb(%{origin: origin, direction: dir}, %Transform{} = transform, half_extents) do
    inv_rot = Quat.conjugate(Quat.normalize(transform.rotation))
    {sx, sy, sz} = to_f3(transform.scale)
    {hx, hy, hz} = to_f3(half_extents)
    scaled_half = {abs(hx * sx), abs(hy * sy), abs(hz * sz)}

    local_origin = Quat.rotate(inv_rot, sub(origin, to_f3(transform.position)))
    local_dir = Quat.rotate(inv_rot, dir)
    {ex, ey, ez} = scaled_half

    case ray_aabb(
           %{origin: local_origin, direction: local_dir},
           {-ex, -ey, -ez},
           {ex, ey, ez}
         ) do
      {:ok, %{t: t}} -> hit_at(origin, dir, t)
      :miss -> :miss
    end
  end

  @doc "Intersects `ray` with an infinite plane through `plane_point` with `normal`."
  @spec ray_plane(ray(), {number(), number(), number()}, {number(), number(), number()}) ::
          {:ok, hit()} | :miss
  def ray_plane(%{origin: origin, direction: dir}, plane_point, normal) do
    n = normalize(to_f3(normal))
    denom = dot(dir, n)

    if abs(denom) < @epsilon do
      :miss
    else
      t = dot(sub(to_f3(plane_point), origin), n) / denom
      if t >= 0.0, do: hit_at(origin, dir, t), else: :miss
    end
  end

  @doc """
  Tests `ray` against a list of tagged colliders (`{:sphere, id, center, radius}`,
  `{:aabb, id, min, max}`, `{:obb, id, transform, half_extents}`) and returns the closest hit.
  """
  @spec pick(ray(), [collider()]) :: {:ok, pick_hit()} | :miss
  def pick(ray, colliders) when is_list(colliders) do
    Enum.reduce(colliders, :miss, fn collider, best ->
      choose_closer(best, test_collider(ray, collider))
    end)
  end

  @doc """
  Computes the signed angle in radians around a local Z-axis dial centered at `transform`
  where `ray` strikes the dial's XY plane. Useful for rotary safes, knobs, valves, and rings.
  """
  @spec rotary_angle(ray(), Transform.t()) :: {:ok, float()} | :miss
  def rotary_angle(ray, %Transform{} = transform) do
    rot = Quat.normalize(transform.rotation)
    normal = Quat.rotate(rot, {0.0, 0.0, 1.0})

    case ray_plane(ray, transform.position, normal) do
      {:ok, %{point: point}} ->
        rel = sub(point, to_f3(transform.position))
        {lx, ly, _lz} = Quat.rotate(Quat.conjugate(rot), rel)
        {:ok, :math.atan2(ly, lx)}

      :miss ->
        :miss
    end
  end

  @doc """
  Computes the shortest signed angular delta `b - a` wrapped to `-pi..pi`.
  """
  @spec angle_delta(number(), number()) :: float()
  def angle_delta(a, b) do
    tau = 2.0 * :math.pi()
    raw = :math.fmod((b - a) * 1.0 + :math.pi(), tau)
    wrapped = if raw < 0.0, do: raw + tau, else: raw
    wrapped - :math.pi()
  end

  @doc """
  Projects `ray` onto a plane facing `plane_normal` through `origin` and returns the scalar
  projection along `axis` (useful for 3D sliders, levers, latches, and drawers).
  """
  @spec axis_drag(
          ray(),
          {number(), number(), number()},
          {number(), number(), number()},
          {number(), number(), number()}
        ) :: {:ok, float()} | :miss
  def axis_drag(ray, origin, axis, plane_normal) do
    unit_axis = normalize(to_f3(axis))

    case ray_plane(ray, origin, plane_normal) do
      {:ok, %{point: point}} -> {:ok, dot(sub(point, to_f3(origin)), unit_axis)}
      :miss -> :miss
    end
  end

  defp test_collider(ray, {:sphere, id, center, radius}),
    do: tag_hit(id, ray_sphere(ray, center, radius))

  defp test_collider(ray, {:aabb, id, min_c, max_c}),
    do: tag_hit(id, ray_aabb(ray, min_c, max_c))

  defp test_collider(ray, {:obb, id, transform, half_extents}),
    do: tag_hit(id, ray_obb(ray, transform, half_extents))

  defp tag_hit(_id, :miss), do: :miss
  defp tag_hit(id, {:ok, hit}), do: {:ok, Map.put(hit, :id, id)}

  defp choose_closer(best, :miss), do: best
  defp choose_closer(:miss, candidate), do: candidate
  defp choose_closer({:ok, %{t: ta}} = a, {:ok, %{t: tb}}) when ta <= tb, do: a
  defp choose_closer(_a, b), do: b

  defp slab(origin, dir, min_v, max_v) when abs(dir) < @epsilon do
    if origin >= min_v and origin <= max_v, do: {:ok, -1.0e18, 1.0e18}, else: :miss
  end

  defp slab(origin, dir, min_v, max_v) do
    t1 = (min_v - origin) / dir
    t2 = (max_v - origin) / dir
    if t1 <= t2, do: {:ok, t1, t2}, else: {:ok, t2, t1}
  end

  defp first_positive(t1, _t2) when t1 >= 0.0, do: t1
  defp first_positive(_t1, t2) when t2 >= 0.0, do: t2
  defp first_positive(_t1, _t2), do: nil

  defp hit_at(_origin, _dir, nil), do: :miss

  defp hit_at({ox, oy, oz}, {dx, dy, dz}, t) do
    {:ok, %{t: t * 1.0, point: {ox + dx * t, oy + dy * t, oz + dz * t}}}
  end

  defp to_f3({x, y, z}), do: {x * 1.0, y * 1.0, z * 1.0}
  defp sub({ax, ay, az}, {bx, by, bz}), do: {ax - bx, ay - by, az - bz}
  defp dot({ax, ay, az}, {bx, by, bz}), do: ax * bx + ay * by + az * bz

  defp normalize({x, y, z}) do
    len = :math.sqrt(x * x + y * y + z * z)
    if len < @epsilon, do: {0.0, 0.0, -1.0}, else: {x / len, y / len, z / len}
  end
end
