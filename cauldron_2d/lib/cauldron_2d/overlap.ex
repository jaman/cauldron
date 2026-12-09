defmodule Cauldron2D.Overlap do
  @moduledoc """
  Whether placed shapes (`Cauldron2D.Shape`) touch each other, a point, a rectangle, a
  circle or a line, for every pair of forms.

  Two circles, capsules or polygons, or one of them and a rectangle, overlap when they
  share any area, tested by their geometry (`Cauldron2D.Shape.Geometry`): polygons by
  separating axes, one convex part against another. Edges that only meet do not
  overlap. Where a mask is one of the two, or both are rectangles, they overlap when
  some world pixel's center, `{x + 0.5, y + 0.5}`, lies inside both.

  A rectangle query is a shape like any other. Against a rectangle or mask, a circle
  covers the pixel centers within its radius and a line is sampled every half pixel
  along its length, both ends included; against a geometric form both are geometry.

      Cauldron2D.Overlap.shapes?(player, wall)
      Cauldron2D.Overlap.line?(wall, {0, 10}, {200, 10})
  """

  alias Cauldron2D.Shape
  alias Cauldron2D.Shape.Geometry

  @doc "Whether `first` and `second` overlap."
  @spec shapes?(Shape.t(), Shape.t()) :: boolean()
  def shapes?(%Shape{} = first, %Shape{} = second) do
    if geometry?(first, second),
      do:
        bounds_meet?(first, second) and Geometry.overlap?(Geometry.of(first), Geometry.of(second)),
      else: pixels?(first, second)
  end

  @doc "Whether the world point `{x, y}` is inside `shape`."
  @spec point?(Shape.t(), {number(), number()}) :: boolean()
  def point?(%Shape{} = shape, point), do: Shape.contains?(shape, point)

  @doc "Whether `shape` shares a pixel with the rectangle `{left, top, right, bottom}`."
  @spec rectangle?(Shape.t(), {number(), number(), number(), number()}) :: boolean()
  def rectangle?(%Shape{} = shape, {left, top, right, bottom})
      when right > left and bottom > top,
      do: shapes?(shape, Shape.new({:rectangle, right - left, bottom - top}, {left, top}))

  def rectangle?(%Shape{}, _rectangle), do: false

  @doc "Whether `shape` shares a pixel with the circle of `radius` around `{x, y}`."
  @spec circle?(Shape.t(), {number(), number()}, number()) :: boolean()
  def circle?(%Shape{} = shape, center, radius) do
    if Shape.geometric?(shape),
      do: Geometry.overlap?(Geometry.of(shape), {:circle, center, radius}),
      else: circle_pixels?(shape, center, radius)
  end

  @doc "Whether the segment from `from` to `to` passes through `shape`."
  @spec line?(Shape.t(), {number(), number()}, {number(), number()}) :: boolean()
  def line?(%Shape{} = shape, from, to) do
    if Shape.geometric?(shape),
      do: Geometry.overlap?(Geometry.of(shape), Geometry.segment(from, to)),
      else: line_pixels?(shape, from, to)
  end

  defp geometry?(first, second),
    do:
      not mask?(first) and not mask?(second) and
        (Shape.geometric?(first) or Shape.geometric?(second))

  defp mask?(%Shape{form: {:mask, _}}), do: true
  defp mask?(%Shape{}), do: false

  defp bounds_meet?(first, second) do
    with {l1, t1, r1, b1} <- Shape.bounds(first),
         {l2, t2, r2, b2} <- Shape.bounds(second) do
      l1 < r2 and l2 < r1 and t1 < b2 and t2 < b1
    else
      nil -> false
    end
  end

  defp pixels?(first, second) do
    with {left, top, right, bottom} <- Shape.bounds(first),
         {other_left, other_top, other_right, other_bottom} <- Shape.bounds(second) do
      {max(left, other_left), max(top, other_top), min(right, other_right),
       min(bottom, other_bottom)}
      |> any_center?(&(Shape.contains?(first, &1) and Shape.contains?(second, &1)))
    else
      nil -> false
    end
  end

  defp circle_pixels?(shape, {x, y}, radius) do
    case Shape.bounds(shape) do
      nil ->
        false

      {left, top, right, bottom} ->
        {max(left, x - radius), max(top, y - radius), min(right, x + radius),
         min(bottom, y + radius)}
        |> any_center?(fn {px, py} = center ->
          (px - x) * (px - x) + (py - y) * (py - y) <= radius * radius and
            Shape.contains?(shape, center)
        end)
    end
  end

  defp line_pixels?(shape, {x1, y1} = from, {x2, y2}) do
    steps = ceil(:math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)) * 2)

    if steps == 0 do
      Shape.contains?(shape, from)
    else
      Enum.any?(0..steps, fn step ->
        Shape.contains?(shape, {x1 + (x2 - x1) * step / steps, y1 + (y2 - y1) * step / steps})
      end)
    end
  end

  defp any_center?({left, top, right, bottom}, inside?) do
    columns = {ceil(left - 0.5), ceil(right - 0.5) - 1}
    any_row?(ceil(top - 0.5), ceil(bottom - 0.5) - 1, columns, inside?)
  end

  defp any_row?(row, last_row, _columns, _inside?) when row > last_row, do: false

  defp any_row?(row, last_row, {first_column, last_column} = columns, inside?),
    do:
      any_column?(first_column, last_column, row + 0.5, inside?) or
        any_row?(row + 1, last_row, columns, inside?)

  defp any_column?(column, last_column, _y, _inside?) when column > last_column, do: false

  defp any_column?(column, last_column, y, inside?),
    do: inside?.({column + 0.5, y}) or any_column?(column + 1, last_column, y, inside?)
end
