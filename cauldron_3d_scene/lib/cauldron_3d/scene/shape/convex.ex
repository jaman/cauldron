defmodule Cauldron3D.Scene.Shape.Convex do
  @moduledoc """
  Tests between convex shapes given by their support functions (a direction to the point
  of the shape furthest along it): the closest distance between two (GJK), and the first
  contact of one moved along a straight line against another (conservative advancement).

  A support function is `{center, fun}`: a point inside the shape and
  `fun.(direction) :: point`.

      a = {{0.0, 0.0, 0.0}, &Cauldron3D.Scene.Shape.support(sphere, &1)}
      Cauldron3D.Scene.Shape.Convex.distance(a, b)
      #=> {:separated, 1.5, point_on_a, point_on_b}
  """

  @type vec :: {float(), float(), float()}
  @type supported :: {vec(), (vec() -> vec())}

  @iterations 64
  @skin 1.0e-4

  @doc "`:intersect`, or `{:separated, distance, point on a, point on b}`."
  @spec distance(supported(), supported()) :: :intersect | {:separated, float(), vec(), vec()}
  def distance({center_a, _} = a, {center_b, _} = b) do
    direction = sub(center_a, center_b)
    direction = if dot(direction, direction) < 1.0e-24, do: {1.0, 0.0, 0.0}, else: direction
    first = point(a, b, scale(direction, -1.0))
    iterate(a, b, [first], first.w, [1.0], @iterations)
  end

  @doc """
  Moving `a` by `delta`, the fraction of the move made before it touches `b` (leaving a
  skin of 0.0001 between them) and the normal of `b`'s surface there, facing `a`:
  `{:hit, fraction, normal}`, `:start_solid` when they already meet, or `:miss`.
  """
  @spec sweep(supported(), vec(), supported()) :: {:hit, float(), vec()} | :start_solid | :miss
  def sweep(a, delta, b) do
    case distance(a, b) do
      :intersect -> :start_solid
      {:separated, gap, on_a, on_b} -> advance(a, delta, b, 0.0, gap, on_a, on_b, @iterations)
    end
  end

  @doc "The support function of a point."
  @spec point_support(vec()) :: supported()
  def point_support(point), do: {point, fn _direction -> point end}

  @doc "The support function of a triangle."
  @spec triangle_support({vec(), vec(), vec()}) :: supported()
  def triangle_support({a, b, c}) do
    center = scale(add(add(a, b), c), 1 / 3)
    {center, fn direction -> Enum.max_by([a, b, c], &dot(&1, direction)) end}
  end

  defp advance(_a, _delta, _b, _fraction, _gap, _on_a, _on_b, 0), do: :miss

  defp advance(a, delta, b, fraction, gap, on_a, on_b, left) do
    normal = unit(sub(on_a, on_b))
    closing = -dot(delta, normal)

    cond do
      gap <= @skin * 2 ->
        {:hit, fraction, normal}

      closing <= 1.0e-12 ->
        :miss

      true ->
        further(a, delta, b, fraction + (gap - @skin) / closing, normal, left)
    end
  end

  defp further(_a, _delta, _b, fraction, _normal, _left) when fraction > 1.0, do: :miss

  defp further(a, delta, b, fraction, normal, left) do
    case distance(moved(a, scale(delta, fraction)), b) do
      :intersect -> {:hit, max(fraction - @skin, 0.0), normal}
      {:separated, gap, on_a, on_b} -> advance(a, delta, b, fraction, gap, on_a, on_b, left - 1)
    end
  end

  defp moved({center, support}, by),
    do: {add(center, by), fn direction -> add(support.(direction), by) end}

  defp iterate(_a, _b, simplex, v, weights, 0), do: separated(simplex, v, weights)

  defp iterate(a, b, simplex, v, weights, left) do
    vv = dot(v, v)

    if vv < 1.0e-20 do
      :intersect
    else
      w = point(a, b, scale(v, -1.0))

      if vv - dot(v, w.w) <= 1.0e-9 * vv or Enum.any?(simplex, &(&1.w == w.w)),
        do: separated(simplex, v, weights),
        else: grown(a, b, closest(simplex ++ [w]), left)
    end
  end

  defp grown(_a, _b, :inside, _left), do: :intersect
  defp grown(a, b, {v, simplex, weights}, left), do: iterate(a, b, simplex, v, weights, left - 1)

  defp separated(simplex, v, weights) do
    on_a = weighted(simplex, weights, & &1.a)
    on_b = weighted(simplex, weights, & &1.b)
    {:separated, :math.sqrt(dot(v, v)), on_a, on_b}
  end

  defp weighted(simplex, weights, pick) do
    simplex
    |> Enum.zip(weights)
    |> Enum.reduce({0.0, 0.0, 0.0}, fn {vertex, weight}, sum ->
      add(sum, scale(pick.(vertex), weight))
    end)
  end

  defp point({_, support_a}, {_, support_b}, direction) do
    on_a = support_a.(direction)
    on_b = support_b.(scale(direction, -1.0))
    %{w: sub(on_a, on_b), a: on_a, b: on_b}
  end

  defp closest([p]), do: {p.w, [p], [1.0]}

  defp closest([p, q]) do
    edge = sub(q.w, p.w)
    t = -dot(p.w, edge) / max(dot(edge, edge), 1.0e-30)

    cond do
      t <= 0 -> {p.w, [p], [1.0]}
      t >= 1 -> {q.w, [q], [1.0]}
      true -> {add(p.w, scale(edge, t)), [p, q], [1.0 - t, t]}
    end
  end

  defp closest([p, q, r]), do: triangle(p, q, r)

  defp closest([p, q, r, s]) do
    faces = [{p, q, r, s}, {p, r, s, q}, {p, s, q, r}, {q, s, r, p}]
    volume = dot(cross(sub(q.w, p.w), sub(r.w, p.w)), sub(s.w, p.w))

    outside =
      if abs(volume) < 1.0e-18,
        do: faces,
        else: Enum.filter(faces, fn {a, b, c, d} -> outside?(a.w, b.w, c.w, d.w) end)

    case outside do
      [] ->
        :inside

      faces ->
        faces
        |> Enum.map(fn {a, b, c, _d} -> triangle(a, b, c) end)
        |> Enum.min_by(fn {v, _, _} -> dot(v, v) end)
    end
  end

  defp outside?(a, b, c, d) do
    normal = cross(sub(b, a), sub(c, a))
    side_origin = dot(normal, scale(a, -1.0))
    side_d = dot(normal, sub(d, a))
    side_origin * side_d < 0
  end

  defp triangle(p, q, r) do
    {a, b, c} = {p.w, q.w, r.w}
    ab = sub(b, a)
    ac = sub(c, a)
    ap = scale(a, -1.0)
    d1 = dot(ab, ap)
    d2 = dot(ac, ap)

    if d1 <= 0 and d2 <= 0 do
      {a, [p], [1.0]}
    else
      bp = scale(b, -1.0)
      d3 = dot(ab, bp)
      d4 = dot(ac, bp)

      if d3 >= 0 and d4 <= d3 do
        {b, [q], [1.0]}
      else
        triangle_edges(p, q, r, {ab, ac, d1, d2, d3, d4})
      end
    end
  end

  defp triangle_edges(p, q, r, {ab, ac, d1, d2, d3, d4}) do
    {a, c} = {p.w, r.w}
    vc = d1 * d4 - d3 * d2

    if vc <= 0 and d1 >= 0 and d3 <= 0 do
      t = d1 / (d1 - d3)
      {add(a, scale(ab, t)), [p, q], [1.0 - t, t]}
    else
      cp = scale(c, -1.0)
      d5 = dot(ab, cp)
      d6 = dot(ac, cp)
      triangle_far(p, q, r, {ab, ac, d1, d2, d3, d4, d5, d6, vc})
    end
  end

  defp triangle_far(p, q, r, {ab, ac, d1, d2, d3, d4, d5, d6, vc}) do
    {a, c} = {p.w, r.w}
    vb = d5 * d2 - d1 * d6
    va = d3 * d6 - d5 * d4

    cond do
      d6 >= 0 and d5 <= d6 ->
        {c, [r], [1.0]}

      vb <= 0 and d2 >= 0 and d6 <= 0 ->
        t = d2 / (d2 - d6)
        {add(a, scale(ac, t)), [p, r], [1.0 - t, t]}

      true ->
        triangle_inside(p, q, r, {ab, ac, d3, d4, d5, d6, va, vb, vc})
    end
  end

  defp triangle_inside(p, q, r, {ab, ac, d3, d4, d5, d6, va, vb, vc}) do
    {a, b, c} = {p.w, q.w, r.w}

    if va <= 0 and d4 - d3 >= 0 and d5 - d6 >= 0 do
      t = (d4 - d3) / (d4 - d3 + (d5 - d6))
      {add(b, scale(sub(c, b), t)), [q, r], [1.0 - t, t]}
    else
      denominator = 1.0 / (va + vb + vc)
      v = vb * denominator
      w = vc * denominator
      {add(a, add(scale(ab, v), scale(ac, w))), [p, q, r], [1.0 - v - w, v, w]}
    end
  end

  defp add({a, b, c}, {d, e, f}), do: {a + d, b + e, c + f}
  defp sub({a, b, c}, {d, e, f}), do: {a - d, b - e, c - f}
  defp scale({a, b, c}, s), do: {a * s, b * s, c * s}
  defp dot({a, b, c}, {d, e, f}), do: a * d + b * e + c * f
  defp cross({a, b, c}, {d, e, f}), do: {b * f - c * e, c * d - a * f, a * e - b * d}

  defp unit(v) do
    size = :math.sqrt(dot(v, v))
    if size == 0, do: {0.0, 1.0, 0.0}, else: scale(v, 1.0 / size)
  end
end
