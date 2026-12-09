defmodule Cauldron3D.Scene.Shape.Query do
  @moduledoc """
  Tests between shapes (`Cauldron3D.Scene.Shape`): whether two overlap, where a ray first
  meets one, and how far a moving shape gets before it touches any of several.

  Convex shapes are tested with each other through their support points
  (`Cauldron3D.Scene.Shape.Convex`); a mesh is tested triangle by triangle, against the
  triangles near the other shape; a compound by its parts. Two meshes are never tested
  against each other, and a mesh never moves.

      Cauldron3D.Scene.Shape.Query.raycast(floor, {0.0, 5.0, 0.0}, {0.0, -1.0, 0.0}, 10.0)
      #=> %{distance: 5.0, point: {0.0, 0.0, 0.0}, normal: {0.0, 1.0, 0.0}}

      Cauldron3D.Scene.Shape.Query.sweep(player, {3.0, 0.0, 0.0}, [wall, crate])
      #=> %{fraction: 0.6, normal: {-1.0, 0.0, 0.0}, index: 0, start_solid: false}
  """

  alias Cauldron3D.Scene.{Quat, Shape}
  alias Cauldron3D.Scene.Shape.{Convex, Tree}

  @type vec :: {float(), float(), float()}
  @type hit :: %{distance: float(), point: vec(), normal: vec()}
  @type trace :: %{
          fraction: float(),
          normal: vec() | nil,
          index: non_neg_integer() | nil,
          start_solid: boolean()
        }

  @doc "Whether `a` and `b` overlap."
  @spec overlap?(Shape.t(), Shape.t()) :: boolean()
  def overlap?(%Shape{form: {:compound, parts}} = a, b),
    do: Enum.any?(parts, &overlap?(Shape.child(a, &1), b))

  def overlap?(a, %Shape{form: {:compound, _}} = b), do: overlap?(b, a)
  def overlap?(%Shape{form: {:mesh, _}}, %Shape{form: {:mesh, _}}), do: false
  def overlap?(%Shape{form: {:mesh, _}} = mesh, other), do: overlap?(other, mesh)

  def overlap?(convex, %Shape{form: {:mesh, _}} = mesh) do
    mesh
    |> triangles_near(Shape.bounds(convex))
    |> Enum.any?(&(Convex.distance(supported(convex), Convex.triangle_support(&1)) == :intersect))
  end

  def overlap?(a, b) do
    if boxes_meet?(Shape.bounds(a), Shape.bounds(b)),
      do: Convex.distance(supported(a), supported(b)) == :intersect,
      else: false
  end

  @doc """
  Where the ray from `origin` along `direction` first meets `shape` within `reach`, the
  normal facing back along the ray; `nil` when it meets nothing. A ray starting inside a
  convex shape meets it at distance 0.
  """
  @spec raycast(Shape.t(), vec(), vec(), number()) :: hit() | nil
  def raycast(shape, origin, direction, reach) do
    direction = unit(float(direction))
    origin = float(origin)

    case ray(shape, origin, direction, reach / 1) do
      nil ->
        nil

      {distance, normal} ->
        %{distance: distance, point: add(origin, scale(direction, distance)), normal: normal}
    end
  end

  @doc """
  How far `moving` (convex, or a compound of convex shapes) gets along `delta` before it
  touches one of `shapes`: the fraction of the move made, the normal of what it touched
  (facing it) and that shape's index in `shapes`. `start_solid` is `true` when it already
  overlapped one, and then nothing of the move is made.
  """
  @spec sweep(Shape.t(), vec(), [Shape.t()]) :: trace()
  def sweep(moving, delta, shapes) do
    delta = float(delta)
    path = swept_box(Shape.bounds(moving), delta)

    shapes
    |> Enum.with_index()
    |> Enum.filter(fn {shape, _index} -> boxes_meet?(Shape.bounds(shape), path) end)
    |> Enum.reduce(%{fraction: 1.0, normal: nil, index: nil, start_solid: false}, fn {shape,
                                                                                      index},
                                                                                     best ->
      case swept(moving, delta, shape, path) do
        :start_solid ->
          %{fraction: 0.0, normal: nil, index: index, start_solid: true}

        {:hit, fraction, normal} when fraction < best.fraction ->
          %{best | fraction: fraction, normal: normal, index: index}

        _other ->
          best
      end
    end)
  end

  defp swept(%Shape{form: {:compound, parts}} = moving, delta, shape, path) do
    parts
    |> Enum.map(&swept(Shape.child(moving, &1), delta, shape, path))
    |> earliest()
  end

  defp swept(moving, delta, %Shape{form: {:compound, parts}} = shape, path) do
    parts
    |> Enum.map(&swept(moving, delta, Shape.child(shape, &1), path))
    |> earliest()
  end

  defp swept(moving, delta, %Shape{form: {:mesh, _}} = mesh, path) do
    mesh
    |> triangles_near(path)
    |> Enum.map(&Convex.sweep(supported(moving), delta, Convex.triangle_support(&1)))
    |> earliest()
  end

  defp swept(moving, delta, shape, _path),
    do: Convex.sweep(supported(moving), delta, supported(shape))

  defp earliest(results) do
    if :start_solid in results do
      :start_solid
    else
      results
      |> Enum.filter(&match?({:hit, _, _}, &1))
      |> Enum.min_by(&elem(&1, 1), fn -> :miss end)
    end
  end

  defp ray(%Shape{form: {:compound, parts}} = shape, origin, direction, reach) do
    parts
    |> Enum.map(&ray(Shape.child(shape, &1), origin, direction, reach))
    |> Enum.reject(&is_nil/1)
    |> Enum.min_by(&elem(&1, 0), fn -> nil end)
  end

  defp ray(
         %Shape{form: {:mesh, tree}, position: position, rotation: rotation},
         origin,
         direction,
         reach
       ) do
    inverse = Shape.conjugate(rotation)
    local_origin = Quat.rotate(inverse, sub(origin, position))
    local_direction = Quat.rotate(inverse, direction)

    case Tree.ray(tree, local_origin, local_direction, reach) do
      nil -> nil
      {distance, normal} -> {distance, Quat.rotate(rotation, normal)}
    end
  end

  defp ray(shape, origin, direction, reach) do
    case Convex.sweep(Convex.point_support(origin), scale(direction, reach), supported(shape)) do
      :start_solid -> {0.0, scale(direction, -1.0)}
      {:hit, fraction, normal} -> {fraction * reach, normal}
      :miss -> nil
    end
  end

  defp supported(%Shape{position: position} = shape), do: {position, &Shape.support(shape, &1)}

  defp triangles_near(
         %Shape{form: {:mesh, tree}, position: position, rotation: rotation},
         {low, high}
       ) do
    inverse = Shape.conjugate(rotation)

    local =
      for x <- [elem(low, 0), elem(high, 0)],
          y <- [elem(low, 1), elem(high, 1)],
          z <- [elem(low, 2), elem(high, 2)],
          do: Quat.rotate(inverse, sub({x, y, z}, position))

    tree
    |> Tree.within(box_of(local))
    |> Enum.map(fn {a, b, c} ->
      {placed(a, position, rotation), placed(b, position, rotation),
       placed(c, position, rotation)}
    end)
  end

  defp placed(point, position, rotation), do: add(position, Quat.rotate(rotation, point))

  defp swept_box({low, high}, delta) do
    moved_low = add(low, delta)
    moved_high = add(high, delta)
    {mins(low, moved_low), maxes(high, moved_high)}
  end

  defp boxes_meet?({{a, b, c}, {d, e, f}}, {{g, h, i}, {j, k, l}}),
    do: a <= j and d >= g and b <= k and e >= h and c <= l and f >= i

  defp box_of([first | rest]),
    do: Enum.reduce(rest, {first, first}, fn p, {low, high} -> {mins(low, p), maxes(high, p)} end)

  defp mins({a, b, c}, {d, e, f}), do: {min(a, d), min(b, e), min(c, f)}
  defp maxes({a, b, c}, {d, e, f}), do: {max(a, d), max(b, e), max(c, f)}
  defp float({x, y, z}), do: {x / 1, y / 1, z / 1}
  defp add({a, b, c}, {d, e, f}), do: {a + d, b + e, c + f}
  defp sub({a, b, c}, {d, e, f}), do: {a - d, b - e, c - f}
  defp scale({a, b, c}, s), do: {a * s, b * s, c * s}

  defp unit({a, b, c} = v) do
    size = :math.sqrt(a * a + b * b + c * c)
    if size == 0, do: {0.0, -1.0, 0.0}, else: scale(v, 1.0 / size)
  end
end
