defmodule Cauldron3D.Scene.Shape.Tree do
  @moduledoc """
  A mesh's triangles in a bounding-volume tree: each node's box holds its triangles,
  split at the middle of the longest axis of their centers until a leaf has four or
  fewer.

      tree = Cauldron3D.Scene.Shape.Tree.build([{{0.0, 0.0, 0.0}, {1.0, 0.0, 0.0}, {0.0, 0.0, 1.0}}])
      Cauldron3D.Scene.Shape.Tree.ray(tree, {0.2, 1.0, 0.2}, {0.0, -1.0, 0.0}, 10.0)
      #=> {1.0, {0.0, 1.0, 0.0}}
  """

  @type vec :: {float(), float(), float()}
  @type triangle :: {vec(), vec(), vec()}
  @type box :: {vec(), vec()}
  @type tree :: {:leaf, box(), [triangle()]} | {:node, box(), tree(), tree()}
  @type t :: %__MODULE__{root: tree(), count: non_neg_integer()}

  @enforce_keys [:root, :count]
  defstruct [:root, :count]

  @leaf 4

  @doc "The tree of `triangles`."
  @spec build([triangle()]) :: t()
  def build([_ | _] = triangles) do
    triangles = Enum.map(triangles, fn {a, b, c} -> {float(a), float(b), float(c)} end)
    %__MODULE__{root: branch(triangles), count: length(triangles)}
  end

  @doc "The box around every triangle."
  @spec bounds(t()) :: box()
  def bounds(%__MODULE__{root: root}), do: elem(root, 1)

  @doc """
  Where the ray from `origin` along unit `direction` first meets a triangle within
  `reach`: `{distance, normal}`, the normal facing the ray; `nil` when it meets none.
  """
  @spec ray(t(), vec(), vec(), number()) :: {float(), vec()} | nil
  def ray(%__MODULE__{root: root}, origin, direction, reach),
    do: ray_node(root, origin, direction, reach / 1, nil)

  @doc "The triangles whose leaves' boxes meet `box`."
  @spec within(t(), box()) :: [triangle()]
  def within(%__MODULE__{root: root}, box), do: within_node(root, box, [])

  defp branch(triangles) when length(triangles) <= @leaf,
    do: {:leaf, box_of(triangles), triangles}

  defp branch(triangles) do
    centers = Enum.map(triangles, &center/1)
    {low, high} = points_box(centers)
    axis = longest(low, high)
    sorted = Enum.sort_by(triangles, &elem(center(&1), axis))
    {left, right} = Enum.split(sorted, div(length(sorted), 2))
    {:node, box_of(triangles), branch(left), branch(right)}
  end

  defp ray_node({:node, box, left, right}, origin, direction, reach, best) do
    limit = if best, do: elem(best, 0), else: reach

    if slab?(box, origin, direction, limit) do
      best = ray_node(left, origin, direction, reach, best)
      ray_node(right, origin, direction, reach, best)
    else
      best
    end
  end

  defp ray_node({:leaf, box, triangles}, origin, direction, reach, best) do
    limit = if best, do: elem(best, 0), else: reach

    if slab?(box, origin, direction, limit) do
      Enum.reduce(triangles, best, &nearer(hit(&1, origin, direction), &2, reach))
    else
      best
    end
  end

  defp nearer({distance, _normal} = found, best, reach)
       when distance <= reach and (best == nil or distance < elem(best, 0)),
       do: found

  defp nearer(_found, best, _reach), do: best

  defp within_node({:leaf, box, triangles}, query, found),
    do: if(meets?(box, query), do: triangles ++ found, else: found)

  defp within_node({:node, box, left, right}, query, found) do
    if meets?(box, query),
      do: within_node(right, query, within_node(left, query, found)),
      else: found
  end

  defp hit({a, b, c}, origin, direction) do
    edge1 = sub(b, a)
    edge2 = sub(c, a)
    p = cross(direction, edge2)
    det = dot(edge1, p)

    if abs(det) < 1.0e-12 do
      nil
    else
      inverse = 1.0 / det
      s = sub(origin, a)
      u = dot(s, p) * inverse
      q = cross(s, edge1)
      v = dot(direction, q) * inverse
      distance = dot(edge2, q) * inverse

      if u >= 0 and v >= 0 and u + v <= 1 and distance >= 0,
        do: {distance, facing(unit(cross(edge1, edge2)), direction)},
        else: nil
    end
  end

  defp facing(normal, direction),
    do: if(dot(normal, direction) > 0, do: scale(normal, -1.0), else: normal)

  defp slab?({{x1, y1, z1}, {x2, y2, z2}}, {ox, oy, oz}, {dx, dy, dz}, reach) do
    {near, far} =
      Enum.reduce([{ox, dx, x1, x2}, {oy, dy, y1, y2}, {oz, dz, z1, z2}], {0.0, reach}, fn
        _axis, {near, far} when near > far ->
          {near, far}

        {o, d, low, high}, {near, far} when d == 0 ->
          if o < low or o > high, do: {1.0, 0.0}, else: {near, far}

        {o, d, low, high}, {near, far} ->
          t1 = (low - o) / d
          t2 = (high - o) / d
          {max(near, min(t1, t2)), min(far, max(t1, t2))}
      end)

    near <= far
  end

  defp meets?({{a, b, c}, {d, e, f}}, {{g, h, i}, {j, k, l}}),
    do: a <= j and d >= g and b <= k and e >= h and c <= l and f >= i

  defp box_of(triangles),
    do: triangles |> Enum.flat_map(fn {a, b, c} -> [a, b, c] end) |> points_box()

  defp points_box([first | rest]) do
    Enum.reduce(rest, {first, first}, fn {x, y, z}, {{a, b, c}, {d, e, f}} ->
      {{min(a, x), min(b, y), min(c, z)}, {max(d, x), max(e, y), max(f, z)}}
    end)
  end

  defp longest({a, b, c}, {d, e, f}) do
    [{d - a, 0}, {e - b, 1}, {f - c, 2}] |> Enum.max_by(&elem(&1, 0)) |> elem(1)
  end

  defp center({{a, b, c}, {d, e, f}, {g, h, i}}),
    do: {(a + d + g) / 3, (b + e + h) / 3, (c + f + i) / 3}

  defp float({x, y, z}), do: {x / 1, y / 1, z / 1}
  defp sub({a, b, c}, {d, e, f}), do: {a - d, b - e, c - f}
  defp scale({a, b, c}, s), do: {a * s, b * s, c * s}
  defp dot({a, b, c}, {d, e, f}), do: a * d + b * e + c * f
  defp cross({a, b, c}, {d, e, f}), do: {b * f - c * e, c * d - a * f, a * e - b * d}

  defp unit(v) do
    size = :math.sqrt(dot(v, v))
    if size == 0, do: {0.0, 1.0, 0.0}, else: scale(v, 1.0 / size)
  end
end
