defmodule Cauldron2D.Shape.Trace do
  @moduledoc """
  A polygon traced around a picture's opaque pixels.

      {:ok, form} = Cauldron2D.Shape.Trace.polygon(Cauldron2D.Mask.from_raster(frame), 1.5)
      Cauldron2D.Shape.new(form, {x, y}, origin: {16, 28})

  The outline follows the pixel edges of the largest group of solid pixels that touch
  along their sides, around its outside: holes are left solid and other groups are left
  out. `tolerance` is how many pixels the polygon may stray from that outline: `0` keeps
  every corner of the pixel steps, and a larger tolerance keeps fewer corners. The
  polygon never crosses itself; where simplifying would make it cross, it follows the
  outline more closely there.
  """

  alias Cauldron2D.{Mask, Raster, Shape}
  alias Cauldron2D.Shape.Polygon

  @type point :: {integer(), integer()}

  @doc """
  The polygon form around the opaque pixels of `picture` (a mask, or a raster read at
  alpha 1 and up), within `tolerance` pixels; `{:error, :empty}` when no pixel is solid.
  """
  @spec polygon(Mask.t() | Raster.t(), number()) :: {:ok, Shape.form()} | {:error, :empty}
  def polygon(%Mask{} = mask, tolerance) when tolerance >= 0 do
    case outline(mask) do
      nil -> {:error, :empty}
      corners -> {:ok, corners |> simplified(tolerance) |> Shape.polygon()}
    end
  end

  def polygon(%FrenchCurve.Raster{} = raster, tolerance),
    do: polygon(Mask.from_raster(raster), tolerance)

  @doc """
  The corners of the pixel-edge outline `polygon/2` follows, before any simplifying,
  wound as `Cauldron2D.Shape.Polygon.corners/1` winds them; `nil` when no pixel is solid.
  """
  @spec outline(Mask.t()) :: [point()] | nil
  def outline(%Mask{} = mask) do
    mask
    |> edges()
    |> loops()
    |> Enum.filter(&(Polygon.area(&1) > 0))
    |> Enum.max_by(&Polygon.area/1, fn -> nil end)
    |> then(&if(&1, do: &1 |> straightened() |> Polygon.corners()))
  end

  defp edges(mask) do
    for y <- 0..(mask.height - 1),
        x <- 0..(mask.width - 1),
        Mask.set?(mask, {x, y}),
        {neighbor, edge} <- sides(x, y),
        not Mask.set?(mask, neighbor),
        reduce: %{} do
      found -> Map.update(found, elem(edge, 0), [elem(edge, 1)], &[elem(edge, 1) | &1])
    end
  end

  defp sides(x, y) do
    [
      {{x, y - 1}, {{x, y}, {x + 1, y}}},
      {{x + 1, y}, {{x + 1, y}, {x + 1, y + 1}}},
      {{x, y + 1}, {{x + 1, y + 1}, {x, y + 1}}},
      {{x - 1, y}, {{x, y + 1}, {x, y}}}
    ]
  end

  defp loops(edges), do: loops(edges, [])

  defp loops(edges, found) when map_size(edges) == 0, do: found

  defp loops(edges, found) do
    start = edges |> Map.keys() |> Enum.min()
    {loop, edges} = walk(edges, start, start, nil, [])
    loops(edges, split(loop) ++ found)
  end

  defp walk(edges, start, at, heading, path) do
    {next, edges} = take(edges, at, heading)
    path = [at | path]

    if next == start,
      do: {Enum.reverse(path), edges},
      else: walk(edges, start, next, direction(at, next), path)
  end

  defp take(edges, at, heading) do
    choices = Map.fetch!(edges, at)
    next = Enum.min_by(choices, &preference(heading, direction(at, &1)))
    left = List.delete(choices, next)
    edges = if left == [], do: Map.delete(edges, at), else: Map.put(edges, at, left)
    {next, edges}
  end

  defp preference(nil, _direction), do: 0
  defp preference({dx, dy}, {ex, ey}) when {ex, ey} == {-dy, dx}, do: 0
  defp preference({dx, dy}, {ex, ey}) when {ex, ey} == {dx, dy}, do: 1
  defp preference(_heading, _direction), do: 2

  defp direction({x1, y1}, {x2, y2}), do: {x2 - x1, y2 - y1}

  defp split(loop) do
    case repeated(loop) do
      nil ->
        [loop]

      {first, second} ->
        {before, rest} = Enum.split(loop, first)
        {inner, after_inner} = Enum.split(rest, second - first)
        split(inner) ++ split(before ++ after_inner)
    end
  end

  defp repeated(loop) do
    loop
    |> Enum.with_index()
    |> Enum.reduce_while(%{}, fn {point, index}, seen ->
      case Map.fetch(seen, point) do
        {:ok, first} -> {:halt, {first, index}}
        :error -> {:cont, Map.put(seen, point, index)}
      end
    end)
    |> then(&if(is_tuple(&1), do: &1))
  end

  defp straightened(loop) do
    count = length(loop)
    tuple = List.to_tuple(loop)

    for index <- 0..(count - 1),
        not straight?(
          elem(tuple, Integer.mod(index - 1, count)),
          elem(tuple, index),
          elem(tuple, Integer.mod(index + 1, count))
        ),
        do: elem(tuple, index)
  end

  defp straight?({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) == (by - ay) * (cx - ax)

  defp simplified(corners, tolerance) when tolerance < 0.25, do: corners

  defp simplified(corners, tolerance) do
    fewer = reduce_closed(corners, tolerance)

    if length(fewer) >= 3 and simple?(fewer) and Polygon.area(fewer) > 0,
      do: fewer,
      else: simplified(corners, tolerance / 2)
  end

  defp reduce_closed([first | _rest] = corners, tolerance) do
    far = Enum.max_by(corners, &square_distance(&1, first))
    index = Enum.find_index(corners, &(&1 == far))
    {there, back} = Enum.split(corners, index)
    there = reduce_open(there ++ [far], tolerance)
    back = reduce_open(back ++ [first], tolerance)
    Enum.drop(there, -1) ++ Enum.drop(back, -1)
  end

  defp reduce_open([_first, _last] = points, _tolerance), do: points

  defp reduce_open(points, tolerance) do
    first = hd(points)
    last = List.last(points)
    inner = points |> Enum.drop(1) |> Enum.drop(-1)

    {far, distance} =
      inner |> Enum.map(&{&1, off_line(&1, first, last)}) |> Enum.max_by(&elem(&1, 1))

    if distance > tolerance do
      index = Enum.find_index(points, &(&1 == far))
      {left, right} = Enum.split(points, index)
      Enum.drop(reduce_open(left ++ [far], tolerance), -1) ++ reduce_open(right, tolerance)
    else
      [first, last]
    end
  end

  defp off_line({px, py} = point, {ax, ay} = a, {bx, by}) do
    {dx, dy} = {bx - ax, by - ay}
    length = dx * dx + dy * dy

    if length == 0,
      do: :math.sqrt(square_distance(point, a)),
      else: abs(dy * px - dx * py + bx * ay - by * ax) / :math.sqrt(length)
  end

  defp square_distance({x1, y1}, {x2, y2}), do: (x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2)

  defp simple?(corners) do
    edges = Enum.zip(corners, tl(corners) ++ [hd(corners)]) |> Enum.with_index()
    count = length(corners)

    not Enum.any?(edges, fn {first, i} ->
      Enum.any?(edges, fn {second, j} ->
        j > i + 1 and not (i == 0 and j == count - 1) and touching?(first, second)
      end)
    end)
  end

  defp touching?({a, b} = first, {c, d} = second) do
    crossing?(first, second) or grazing?(second, a) or grazing?(second, b) or
      grazing?(first, c) or grazing?(first, d)
  end

  defp crossing?({a, b}, {c, d}),
    do: cross(c, d, a) * cross(c, d, b) < 0 and cross(a, b, c) * cross(a, b, d) < 0

  defp grazing?({from, to}, point), do: cross(from, to, point) == 0 and on?(from, to, point)

  defp on?({ax, ay}, {bx, by}, {px, py}),
    do: px >= min(ax, bx) and px <= max(ax, bx) and py >= min(ay, by) and py <= max(ay, by)

  defp cross({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
end
