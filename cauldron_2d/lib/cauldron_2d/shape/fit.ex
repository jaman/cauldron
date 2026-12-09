defmodule Cauldron2D.Shape.Fit do
  @moduledoc """
  The smallest box, circle or capsule around a picture's opaque pixels, as shape forms
  (`Cauldron2D.Shape`).

      mask = Cauldron2D.Mask.from_raster(frame)
      {:ok, body} = Cauldron2D.Shape.Fit.capsule(mask)
      {:ok, reach} = Cauldron2D.Shape.Fit.circle(mask)

  Each takes a mask, or a raster read at alpha 1 and up, and encloses every solid pixel
  whole, corners included. Each is `{:error, :empty}` when no pixel is solid. A capsule
  runs along the longer side of the pixels' bounding box.
  """

  alias Cauldron2D.{Mask, Raster, Shape}

  @type picture :: Mask.t() | Raster.t()
  @type point :: {number(), number()}

  @radii 24

  @doc "The box around the solid pixels, as a polygon form."
  @spec box(picture()) :: {:ok, Shape.form()} | {:error, :empty}
  def box(picture) do
    with {:ok, corners} <- corners(picture) do
      {xs, ys} = Enum.unzip(corners)
      {:ok, Shape.box({Enum.min(xs), Enum.min(ys), Enum.max(xs), Enum.max(ys)})}
    end
  end

  @doc "The smallest circle around the solid pixels."
  @spec circle(picture()) :: {:ok, Shape.form()} | {:error, :empty}
  def circle(picture) do
    with {:ok, corners} <- corners(picture) do
      {center, radius} = corners |> hull() |> enclosing()
      {:ok, Shape.circle(center, max(radius, 0.5))}
    end
  end

  @doc "The smallest capsule around the solid pixels along the longer side of their box."
  @spec capsule(picture()) :: {:ok, Shape.form()} | {:error, :empty}
  def capsule(picture) do
    with {:ok, corners} <- corners(picture) do
      points = hull(corners)
      {xs, ys} = Enum.unzip(points)
      {width, height} = {Enum.max(xs) - Enum.min(xs), Enum.max(ys) - Enum.min(ys)}

      {:ok,
       if(height >= width,
         do: upright(points, (Enum.min(xs) + Enum.max(xs)) / 2),
         else:
           points |> Enum.map(&swap/1) |> upright((Enum.min(ys) + Enum.max(ys)) / 2) |> swapped()
       )}
    end
  end

  defp corners(%FrenchCurve.Raster{} = raster), do: corners(Mask.from_raster(raster))

  defp corners(%Mask{} = mask) do
    corners =
      for y <- 0..(mask.height - 1),
          x <- 0..(mask.width - 1),
          Mask.set?(mask, {x, y}),
          corner <- [{x, y}, {x + 1, y}, {x, y + 1}, {x + 1, y + 1}],
          uniq: true,
          do: corner

    if corners == [], do: {:error, :empty}, else: {:ok, corners}
  end

  defp hull(points) do
    sorted = Enum.sort(points)
    lower = half_hull(sorted)
    upper = half_hull(Enum.reverse(sorted))
    Enum.drop(lower, -1) ++ Enum.drop(upper, -1)
  end

  defp half_hull(points) do
    points
    |> Enum.reduce([], fn point, kept -> [point | popped(kept, point)] end)
    |> Enum.reverse()
  end

  defp popped([b, a | rest], c) do
    if cross(a, b, c) <= 0, do: popped([a | rest], c), else: [b, a | rest]
  end

  defp popped(kept, _point), do: kept

  defp cross({ax, ay}, {bx, by}, {cx, cy}), do: (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)

  defp enclosing(points) do
    points
    |> Enum.with_index()
    |> Enum.reduce(nil, fn {point, index}, circle ->
      if outside?(circle, point),
        do: with_one(point, Enum.take(points, index)),
        else: circle
    end)
  end

  defp with_one(first, earlier) do
    earlier
    |> Enum.with_index()
    |> Enum.reduce({first, 0.0}, fn {point, index}, circle ->
      if outside?(circle, point),
        do: with_two(first, point, Enum.take(earlier, index)),
        else: circle
    end)
  end

  defp with_two(first, second, earlier) do
    Enum.reduce(earlier, through_two(first, second), fn point, circle ->
      if outside?(circle, point), do: through_three(first, second, point), else: circle
    end)
  end

  defp outside?(nil, _point), do: true
  defp outside?({center, radius}, point), do: distance(center, point) > radius + 1.0e-9

  defp through_two({x1, y1} = first, {x2, y2}) do
    center = {(x1 + x2) / 2, (y1 + y2) / 2}
    {center, distance(center, first)}
  end

  defp through_three({ax, ay} = a, {bx, by} = b, {cx, cy} = c) do
    d = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))

    if d == 0 do
      [through_two(a, b), through_two(a, c), through_two(b, c)] |> Enum.max_by(&elem(&1, 1))
    else
      square_a = ax * ax + ay * ay
      square_b = bx * bx + by * by
      square_c = cx * cx + cy * cy
      ux = (square_a * (by - cy) + square_b * (cy - ay) + square_c * (ay - by)) / d
      uy = (square_a * (cx - bx) + square_b * (ax - cx) + square_c * (bx - ax)) / d
      {{ux, uy}, distance({ux, uy}, a)}
    end
  end

  defp distance({x1, y1}, {x2, y2}), do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2))

  defp upright(points, center_x) do
    least = points |> Enum.map(fn {x, _y} -> abs(x - center_x) end) |> Enum.max() |> max(0.5)

    0..@radii
    |> Enum.map(&along(points, center_x, least * (1 + &1 / @radii)))
    |> Enum.min_by(fn {top, bottom, radius} ->
      :math.pi() * radius * radius + 2 * radius * (bottom - top)
    end)
    |> then(fn {top, bottom, radius} ->
      Shape.capsule({center_x, top}, {center_x, bottom}, radius)
    end)
  end

  defp along(points, center_x, radius) do
    reaches =
      Enum.map(points, fn {x, y} ->
        {y, :math.sqrt(max(0.0, radius * radius - (x - center_x) * (x - center_x)))}
      end)

    top = reaches |> Enum.map(fn {y, reach} -> y + reach end) |> Enum.min()
    bottom = reaches |> Enum.map(fn {y, reach} -> y - reach end) |> Enum.max()

    if top <= bottom,
      do: {top, bottom, radius},
      else: {(top + bottom) / 2, (top + bottom) / 2, radius}
  end

  defp swap({x, y}), do: {y, x}

  defp swapped({:capsule, from, to, radius}), do: {:capsule, swap(from), swap(to), radius}
end
