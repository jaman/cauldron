defmodule Cauldron2D.Physics.Collide do
  @moduledoc """
  Where two posed shapes (`Cauldron2D.Physics.Body.posed/1`) touch: up to two contact
  points, each with the normal from the first shape to the second, its separation
  (negative when they overlap) and a feature naming which edges and corners made it, so
  a contact found again next step is known as the same one.

  Shapes closer than `slop` count as touching, so a resting body keeps its contacts.

      Cauldron2D.Physics.Collide.shapes({:circle, {0.0, 0.0}, 1.0}, {:circle, {1.5, 0.0}, 1.0}, 0.005)
      #=> [%{point: {1.0, 0.0}, normal: {1.0, 0.0}, separation: -0.5, feature: :circles}]
  """

  @type vec :: {float(), float()}
  @type contact :: %{point: vec(), normal: vec(), separation: float(), feature: term()}

  @tolerance 0.0005

  @doc "The contacts of shape `a` with shape `b`."
  @spec shapes(Cauldron2D.Physics.Body.shape(), Cauldron2D.Physics.Body.shape(), float()) :: [
          contact()
        ]
  def shapes({:circle, c1, r1}, {:circle, c2, r2}, slop) do
    d = sub(c2, c1)
    distance = :math.sqrt(dot(d, d))
    separation = distance - r1 - r2

    if separation > slop do
      []
    else
      normal = if distance > 1.0e-12, do: scale(d, 1.0 / distance), else: {0.0, 1.0}

      [
        %{
          point: add(c1, scale(normal, r1 + separation / 2)),
          normal: normal,
          separation: separation,
          feature: :circles
        }
      ]
    end
  end

  def shapes({:polygon, points}, {:circle, center, radius}, slop),
    do: polygon_circle(points, center, radius, slop)

  def shapes({:circle, _, _} = circle, {:polygon, _} = polygon, slop),
    do:
      polygon
      |> shapes(circle, slop)
      |> Enum.map(&%{&1 | normal: scale(&1.normal, -1.0), feature: {:flip, &1.feature}})

  def shapes({:polygon, a}, {:polygon, b}, slop) do
    {separation_a, edge_a} = deepest(a, b)
    {separation_b, edge_b} = deepest(b, a)

    cond do
      separation_a > slop or separation_b > slop -> []
      separation_b > separation_a + @tolerance -> clipped(b, edge_b, a, true, slop)
      true -> clipped(a, edge_a, b, false, slop)
    end
  end

  @doc "How far apart shapes `a` and `b` are: the gap between them, or how deep they overlap as a negative number."
  @spec separation(Cauldron2D.Physics.Body.shape(), Cauldron2D.Physics.Body.shape()) :: float()
  def separation({:circle, c1, r1}, {:circle, c2, r2}) do
    d = sub(c2, c1)
    :math.sqrt(dot(d, d)) - r1 - r2
  end

  def separation({:polygon, points}, {:circle, center, radius}) do
    case points
         |> edges()
         |> Enum.map(fn {v1, v2} -> dot(normal(v1, v2), sub(center, v1)) end)
         |> Enum.max() do
      inside when inside < 0 ->
        inside - radius

      _outside ->
        points |> edges() |> Enum.map(&to_segment(center, &1)) |> Enum.min() |> Kernel.-(radius)
    end
  end

  def separation({:circle, _, _} = circle, {:polygon, _} = polygon),
    do: separation(polygon, circle)

  def separation({:polygon, a}, {:polygon, b}) do
    case max(elem(deepest(a, b), 0), elem(deepest(b, a), 0)) do
      overlap when overlap <= 0 ->
        overlap

      _apart ->
        Enum.min(
          for(point <- a, edge <- edges(b), do: to_segment(point, edge)) ++
            for(point <- b, edge <- edges(a), do: to_segment(point, edge))
        )
    end
  end

  defp to_segment(point, {v1, v2}) do
    along = sub(v2, v1)
    t = dot(sub(point, v1), along) / max(dot(along, along), 1.0e-18)
    closest = add(v1, scale(along, t |> max(0.0) |> min(1.0)))
    gap = sub(point, closest)
    :math.sqrt(dot(gap, gap))
  end

  defp polygon_circle(points, center, radius, slop) do
    edges = edges(points)

    {separation, index} =
      edges
      |> Enum.with_index()
      |> Enum.map(fn {{v1, v2}, i} -> {dot(normal(v1, v2), sub(center, v1)), i} end)
      |> Enum.max_by(&elem(&1, 0))

    if separation > radius + slop do
      []
    else
      {v1, v2} = Enum.at(edges, index)
      nearest(center, radius, v1, v2, separation, index, slop)
    end
  end

  defp nearest(center, radius, v1, v2, separation, index, slop) do
    cond do
      separation < 1.0e-12 ->
        touching(center, radius, normal(v1, v2), separation, {:face, index})

      dot(sub(center, v1), sub(v2, v1)) <= 0 ->
        corner(center, radius, v1, {:corner, index}, slop)

      dot(sub(center, v2), sub(v1, v2)) <= 0 ->
        corner(center, radius, v2, {:corner, index + 1}, slop)

      true ->
        touching(center, radius, normal(v1, v2), separation, {:face, index})
    end
  end

  defp corner(center, radius, corner, feature, slop) do
    d = sub(center, corner)
    distance = :math.sqrt(dot(d, d))

    if distance - radius > slop or distance < 1.0e-12,
      do: [],
      else: touching(center, radius, scale(d, 1.0 / distance), distance, feature)
  end

  defp touching(center, radius, normal, distance, feature) do
    separation = distance - radius

    [
      %{
        point: sub(center, scale(normal, radius + separation / 2)),
        normal: normal,
        separation: separation,
        feature: feature
      }
    ]
  end

  defp clipped(reference, edge, incident, flip?, slop) do
    {r1, r2} = Enum.at(edges(reference), edge)
    face_normal = normal(r1, r2)
    {incident_edge, {i1, i2}} = incident(incident, face_normal)
    tangent = unit(sub(r2, r1))

    [{i1, 0}, {i2, 1}]
    |> clip(scale(tangent, -1.0), -dot(tangent, r1))
    |> clip(tangent, dot(tangent, r2))
    |> Enum.flat_map(fn {point, which} ->
      separation = dot(face_normal, sub(point, r1))
      contact(point, separation, face_normal, {edge, incident_edge, which, flip?}, slop)
    end)
  end

  defp contact(_point, separation, _face_normal, _feature, slop) when separation > slop, do: []

  defp contact(point, separation, face_normal, {_edge, _incident, _which, flip?} = feature, _slop) do
    normal = if flip?, do: scale(face_normal, -1.0), else: face_normal

    [
      %{
        point: sub(point, scale(face_normal, separation / 2)),
        normal: normal,
        separation: separation,
        feature: feature
      }
    ]
  end

  defp clip([_, _] = points, normal, offset) do
    [{p1, f1}, {p2, f2}] = points
    d1 = dot(normal, p1) - offset
    d2 = dot(normal, p2) - offset

    kept =
      Enum.filter([{p1, f1, d1}, {p2, f2, d2}], fn {_p, _f, d} -> d <= 0 end)
      |> Enum.map(fn {p, f, _d} -> {p, f} end)

    if d1 * d2 < 0 do
      t = d1 / (d1 - d2)
      crossing = add(p1, scale(sub(p2, p1), t))
      kept ++ [{crossing, if(d1 > 0, do: f1, else: f2)}]
    else
      kept
    end
  end

  defp clip(points, _normal, _offset), do: points

  defp incident(points, face_normal) do
    points
    |> edges()
    |> Enum.with_index()
    |> Enum.min_by(fn {{v1, v2}, _i} -> dot(normal(v1, v2), face_normal) end)
    |> then(fn {edge, i} -> {i, edge} end)
  end

  defp deepest(a, b) do
    a
    |> edges()
    |> Enum.with_index()
    |> Enum.map(fn {{v1, v2}, i} ->
      n = normal(v1, v2)
      {b |> Enum.map(&dot(n, sub(&1, v1))) |> Enum.min(), i}
    end)
    |> Enum.max_by(&elem(&1, 0))
  end

  defp edges(points), do: Enum.zip(points, tl(points) ++ [hd(points)])

  defp normal(v1, v2) do
    {x, y} = sub(v2, v1)
    unit({y, -x})
  end

  defp add({a, b}, {c, d}), do: {a + c, b + d}
  defp sub({a, b}, {c, d}), do: {a - c, b - d}
  defp scale({a, b}, s), do: {a * s, b * s}
  defp dot({a, b}, {c, d}), do: a * c + b * d

  defp unit({x, y} = v) do
    size = :math.sqrt(x * x + y * y)
    if size == 0, do: {0.0, 1.0}, else: scale(v, 1.0 / size)
  end
end
