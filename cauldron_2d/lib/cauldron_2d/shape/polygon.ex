defmodule Cauldron2D.Shape.Polygon do
  @moduledoc """
  Simple polygons as convex parts: the form `Cauldron2D.Shape.polygon/1` keeps, so a
  concave outline is tested by separating axes one convex part at a time.

      Cauldron2D.Shape.Polygon.parts([{0, 0}, {4, 0}, {4, 4}, {2, 2}, {0, 4}])
      #=> [[{4, 0}, {4, 4}, {0, 0}], [{0, 0}, {2, 2}, {0, 4}]]

  A polygon is a list of at least three points, closed from the last back to the first,
  in either winding, whose edges do not cross. Repeated points and points on a straight
  run between their neighbors are dropped first.
  """

  @type point :: {number(), number()}

  @doc """
  The points with repeats and straight runs removed, wound so the signed area
  (`area/1`) is positive. Raises `ArgumentError` when fewer than three corners remain.
  """
  @spec corners([point()]) :: [point()]
  def corners(points) do
    cleaned = points |> Enum.dedup() |> drop_closing() |> drop_straight()

    if length(cleaned) < 3 do
      raise ArgumentError, "a polygon needs three corners, got: #{inspect(points)}"
    end

    if area(cleaned) < 0, do: Enum.reverse(cleaned), else: cleaned
  end

  @doc """
  The polygon cut into convex parts, each wound as `corners/1` winds it. A convex
  polygon is one part. Raises `ArgumentError` for a polygon whose edges cross.
  """
  @spec parts([point()]) :: [[point()]]
  def parts(points) do
    corners = corners(points)
    if convex?(corners), do: [corners], else: corners |> triangles() |> merged()
  end

  @doc "Twice the polygon's signed area: positive when its corners turn as `+x` turns toward `+y`."
  @spec area([point()]) :: number()
  def area(points) do
    points
    |> Enum.zip(tl(points) ++ [hd(points)])
    |> Enum.reduce(0, fn {{x1, y1}, {x2, y2}}, sum -> sum + x1 * y2 - x2 * y1 end)
  end

  @doc "Whether every corner turns the same way."
  @spec convex?([point()]) :: boolean()
  def convex?(points) do
    points
    |> triples()
    |> Enum.map(fn {a, b, c} -> cross(a, b, c) end)
    |> Enum.reject(&(&1 == 0))
    |> then(fn turns -> Enum.all?(turns, &(&1 > 0)) or Enum.all?(turns, &(&1 < 0)) end)
  end

  @doc "Whether `point` lies strictly inside the polygon, by the even-odd rule."
  @spec inside?([point()], point()) :: boolean()
  def inside?(points, {x, y}) do
    points
    |> Enum.zip(tl(points) ++ [hd(points)])
    |> Enum.reduce(false, fn {{x1, y1}, {x2, y2}}, inside ->
      if y1 > y != y2 > y and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1,
        do: not inside,
        else: inside
    end)
  end

  defp drop_closing([first | _rest] = points) do
    if List.last(points) == first, do: Enum.drop(points, -1), else: points
  end

  defp drop_straight(points) when length(points) < 3, do: points

  defp drop_straight(points) do
    kept = points |> triples() |> Enum.reject(fn {a, b, c} -> cross(a, b, c) == 0 end)
    kept = Enum.map(kept, &elem(&1, 1))
    if length(kept) == length(points), do: points, else: drop_straight(kept)
  end

  defp triples(points) do
    count = length(points)
    tuple = List.to_tuple(points)

    for index <- 0..(count - 1),
        do:
          {elem(tuple, Integer.mod(index - 1, count)), elem(tuple, index),
           elem(tuple, Integer.mod(index + 1, count))}
  end

  defp cross({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)

  defp triangles(corners), do: clip(corners, [])

  defp clip([a, b, c], found), do: Enum.reverse([[a, b, c] | found])

  defp clip(corners, found) do
    case ear(corners) do
      nil -> raise ArgumentError, "a polygon's edges cross: #{inspect(corners)}"
      index -> clip(List.delete_at(corners, index), [triangle_at(corners, index) | found])
    end
  end

  defp ear(corners) do
    corners
    |> triples()
    |> Enum.with_index()
    |> Enum.find_value(fn {{a, b, c} = triangle, index} ->
      if cross(a, b, c) > 0 and not Enum.any?(corners -- [a, b, c], &in_triangle?(triangle, &1)),
        do: index
    end)
  end

  defp triangle_at(corners, index) do
    count = length(corners)
    tuple = List.to_tuple(corners)

    [
      elem(tuple, Integer.mod(index - 1, count)),
      elem(tuple, index),
      elem(tuple, Integer.mod(index + 1, count))
    ]
  end

  defp in_triangle?({a, b, c}, point),
    do: cross(a, b, point) >= 0 and cross(b, c, point) >= 0 and cross(c, a, point) >= 0

  defp merged(parts) do
    case merge_once(parts) do
      nil -> parts
      fewer -> merged(fewer)
    end
  end

  defp merge_once(parts) do
    indexed = Enum.with_index(parts)

    Enum.find_value(indexed, fn {first, i} ->
      Enum.find_value(indexed, &merged_pair(parts, {first, i}, &1))
    end)
  end

  defp merged_pair(parts, {first, i}, {second, j}) when i < j do
    case joined(first, second) do
      nil -> nil
      joined -> if convex?(joined), do: parts |> List.delete_at(j) |> List.replace_at(i, joined)
    end
  end

  defp merged_pair(_parts, _first, _second), do: nil

  defp joined(first, second) do
    Enum.find_value(edges(first), fn {a, b} ->
      if {b, a} in edges(second), do: splice(first, second, a, b)
    end)
  end

  defp edges(points), do: Enum.zip(points, tl(points) ++ [hd(points)])

  defp splice(first, second, a, b) do
    from_b = rotate_to(first, b)
    from_a = rotate_to(second, a)
    (Enum.drop(from_b, -1) ++ Enum.drop(from_a, -1)) |> drop_straight()
  end

  defp rotate_to(points, point) do
    index = Enum.find_index(points, &(&1 == point))
    Enum.drop(points, index) ++ Enum.take(points, index)
  end
end
