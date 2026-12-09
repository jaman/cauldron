defmodule Cauldron2D.Shape.Geometry do
  @moduledoc """
  A circle, capsule or polygon shape as world geometry, and whether two of them share
  any area: what `Cauldron2D.Overlap` uses for every pair of those forms. A rectangle
  taken this way is a four-cornered polygon.

      Cauldron2D.Shape.Geometry.overlap?(
        Cauldron2D.Shape.Geometry.of(ember),
        Cauldron2D.Shape.Geometry.of(keeper)
      )

  Polygons are tested by separating axes, one convex part against another. Shapes whose
  edges only meet, or that only touch at a point, do not overlap.
  """

  alias Cauldron2D.Shape

  @type point :: {float(), float()}
  @type t ::
          {:circle, point(), float()}
          | {:capsule, point(), point(), float()}
          | {:convex, [[point()]]}

  @doc "`shape` in world pixels."
  @spec of(Shape.t()) :: t()
  def of(%Shape{form: {:circle, center, radius}} = shape),
    do: {:circle, Shape.to_world(shape, center), Shape.world_radius(shape, radius)}

  def of(%Shape{form: {:capsule, from, to, radius}} = shape),
    do:
      {:capsule, Shape.to_world(shape, from), Shape.to_world(shape, to),
       Shape.world_radius(shape, radius)}

  def of(%Shape{form: {:polygon, _corners, parts}} = shape),
    do: {:convex, Enum.map(parts, fn part -> Enum.map(part, &Shape.to_world(shape, &1)) end)}

  def of(%Shape{form: {:rectangle, width, height}} = shape),
    do:
      {:convex,
       [Enum.map([{0, 0}, {width, 0}, {width, height}, {0, height}], &Shape.to_world(shape, &1))]}

  @doc "A segment from `from` to `to` as geometry: a capsule of no radius."
  @spec segment(point(), point()) :: t()
  def segment(from, to), do: {:capsule, from, to, 0.0}

  @doc "Whether the two share any area."
  @spec overlap?(t(), t()) :: boolean()
  def overlap?({:circle, a, ra}, {:circle, b, rb}), do: distance(a, b) < ra + rb

  def overlap?({:circle, c, r}, {:capsule, a, b, rc}),
    do: distance(c, nearest_on(a, b, c)) < r + rc

  def overlap?({:capsule, _, _, _} = capsule, {:circle, _, _} = circle),
    do: overlap?(circle, capsule)

  def overlap?({:capsule, a1, b1, r1}, {:capsule, a2, b2, r2}),
    do: segment_distance({a1, b1}, {a2, b2}) < r1 + r2

  def overlap?({:convex, parts}, {:circle, c, r}),
    do: Enum.any?(parts, &(point_distance(&1, c) < r))

  def overlap?({:convex, parts}, {:capsule, a, b, r}),
    do: Enum.any?(parts, &(segment_to_part(&1, {a, b}) < r))

  def overlap?({:convex, first}, {:convex, second}),
    do: Enum.any?(first, fn part -> Enum.any?(second, &separated_none?(part, &1)) end)

  def overlap?(other, {:convex, _} = convex), do: overlap?(convex, other)

  @doc "The distance between two points."
  @spec distance(point(), point()) :: float()
  def distance({x1, y1}, {x2, y2}), do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2))

  @doc "The point of the segment from `a` to `b` nearest `point`."
  @spec nearest_on(point(), point(), point()) :: point()
  def nearest_on({ax, ay} = a, {bx, by}, {px, py}) do
    {dx, dy} = {bx - ax, by - ay}
    length = dx * dx + dy * dy

    if length == 0 do
      a
    else
      t = min(1.0, max(0.0, ((px - ax) * dx + (py - ay) * dy) / length))
      {ax + dx * t, ay + dy * t}
    end
  end

  @doc "The least distance between two segments, `0.0` where they cross."
  @spec segment_distance({point(), point()}, {point(), point()}) :: float()
  def segment_distance({a, b} = first, {c, d} = second) do
    if crossing?(first, second) do
      0.0
    else
      [
        distance(a, nearest_on(c, d, a)),
        distance(b, nearest_on(c, d, b)),
        distance(c, nearest_on(a, b, c)),
        distance(d, nearest_on(a, b, d))
      ]
      |> Enum.min()
    end
  end

  @doc "Whether `point` is strictly inside the convex `part`, in either winding."
  @spec inside_part?([point()], point()) :: boolean()
  def inside_part?(part, point) do
    turns = part |> edges() |> Enum.map(fn {a, b} -> cross(a, b, point) end)
    Enum.all?(turns, &(&1 > 0)) or Enum.all?(turns, &(&1 < 0))
  end

  defp point_distance(part, point) do
    if inside_part?(part, point),
      do: 0.0,
      else:
        part
        |> edges()
        |> Enum.map(fn {a, b} -> distance(point, nearest_on(a, b, point)) end)
        |> Enum.min()
  end

  defp segment_to_part(part, {a, b} = segment) do
    if inside_part?(part, a) or inside_part?(part, b),
      do: 0.0,
      else: part |> edges() |> Enum.map(&segment_distance(&1, segment)) |> Enum.min()
  end

  defp separated_none?(first, second),
    do: not Enum.any?(axes(first) ++ axes(second), &apart_along?(first, second, &1))

  defp axes(part),
    do: part |> edges() |> Enum.map(fn {{x1, y1}, {x2, y2}} -> {y1 - y2, x2 - x1} end)

  defp apart_along?(first, second, axis) do
    {min1, max1} = projected(first, axis)
    {min2, max2} = projected(second, axis)
    max1 <= min2 or max2 <= min1
  end

  defp projected(part, {ax, ay}) do
    part |> Enum.map(fn {x, y} -> x * ax + y * ay end) |> Enum.min_max()
  end

  defp edges(part), do: Enum.zip(part, tl(part) ++ [hd(part)])

  defp crossing?({a, b}, {c, d}) do
    d1 = cross(c, d, a)
    d2 = cross(c, d, b)
    d3 = cross(a, b, c)
    d4 = cross(a, b, d)
    ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0))
  end

  defp cross({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
end
