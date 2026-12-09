defmodule Cauldron2D.Physics.Sweep do
  @moduledoc """
  Where a body moving fast in a step of `Cauldron2D.Physics` first comes within reach of
  another body: the share of the step, `0.0..1.0`, at which their shapes first come
  within `slop` of each other, each body going in a straight line from its place and turn
  at the step's start to those at its end.

  Each body is given as `{start, finish}`, the same body at the step's start and end.
  Shape pairs already within reach at the start are left to the step's contacts.

      Cauldron2D.Physics.Sweep.impact({ball_before, ball_after}, {wall, wall}, 0.01)
  """

  alias Cauldron2D.Physics.{Body, Collide}

  @tries 32

  @doc "Whether `start` going to `finish` moves further than half its own thickness."
  @spec fast?(Body.t(), Body.t()) :: boolean()
  def fast?(%Body{shapes: []}, _finish), do: false

  def fast?(start, finish), do: motion(start, finish) > 0.5 * thickness(start)

  @doc "The first share of the step at which the bodies' shapes come within `slop`, or `nil` when they never do."
  @spec impact({Body.t(), Body.t()}, {Body.t(), Body.t()}, float()) :: float() | nil
  def impact({a0, a1} = a, {b0, b1} = b, slop) do
    reach = 1.5 * slop
    pairs = for {sa, i} <- indexed(a0), {sb, j} <- indexed(b0), apart?(sa, sb, reach), do: {i, j}
    bound = motion(a0, a1) + motion(b0, b1)

    if pairs == [] or bound <= 0, do: nil, else: advance(a, b, pairs, bound, slop, 0.0, @tries)
  end

  @doc "`start` moved a share `t` of the way to the place and turn of `finish`."
  @spec pose(Body.t(), Body.t(), float()) :: Body.t()
  def pose(start, finish, t) do
    {x0, y0} = start.position
    {x1, y1} = finish.position

    %{
      start
      | position: {x0 + (x1 - x0) * t, y0 + (y1 - y0) * t},
        angle: start.angle + (finish.angle - start.angle) * t
    }
  end

  defp advance(_a, _b, _pairs, _bound, _slop, _t, 0), do: nil

  defp advance(a, b, pairs, bound, slop, t, tries) do
    gap = gap(a, b, pairs, t)

    cond do
      gap <= 1.5 * slop -> t
      t >= 1.0 -> nil
      true -> advance(a, b, pairs, bound, slop, min(t + (gap - slop) / bound, 1.0), tries - 1)
    end
  end

  defp gap({a0, a1}, {b0, b1}, pairs, t) do
    posed_a = a0 |> pose(a1, t) |> Body.posed() |> List.to_tuple()
    posed_b = b0 |> pose(b1, t) |> Body.posed() |> List.to_tuple()

    pairs
    |> Enum.map(fn {i, j} -> Collide.separation(elem(posed_a, i), elem(posed_b, j)) end)
    |> Enum.min()
  end

  defp apart?(sa, sb, reach), do: Collide.separation(sa, sb) > reach

  defp indexed(body), do: body |> Body.posed() |> Enum.with_index()

  defp motion(start, finish) do
    {x0, y0} = start.position
    {x1, y1} = finish.position
    dx = x1 - x0
    dy = y1 - y0
    :math.sqrt(dx * dx + dy * dy) + abs(finish.angle - start.angle) * radius(start)
  end

  defp radius(%Body{shapes: shapes}) do
    shapes
    |> Enum.flat_map(fn
      {:circle, {x, y}, r} -> [:math.sqrt(x * x + y * y) + r]
      {:polygon, points} -> Enum.map(points, fn {x, y} -> :math.sqrt(x * x + y * y) end)
    end)
    |> Enum.max(fn -> 0.0 end)
  end

  defp thickness(%Body{shapes: shapes}) do
    {left, top, right, bottom} = Body.bounds(shapes)
    min(right - left, bottom - top)
  end
end
