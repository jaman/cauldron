defmodule Cauldron2D.Shape do
  @moduledoc """
  A shape placed in world pixels, for collision.

  Its `form` is measured in the shape's own pixels, `{0, 0}` at the top left:

    * `{:rectangle, width, height}` — every pixel from `{0, 0}` to `{width, height}` solid
    * `{:mask, mask}` — the solid pixels of a `Cauldron2D.Mask`
    * `{:circle, {x, y}, radius}` — `circle/2`
    * `{:capsule, {x1, y1}, {x2, y2}, radius}` — every point within `radius` of the
      segment between the two ends, `capsule/3`
    * `{:polygon, corners, parts}` — a simple polygon and its convex parts, `polygon/1`
      and `box/1`

  It is placed as a picture is drawn by `Cauldron2D.Blend.draw/6`: its `origin` lands on
  `position`, scaled per axis by `scale` (negative mirrors) and turned by `angle` degrees
  counter-clockwise. A circle's or capsule's radius is scaled by the larger of the two
  scales, so it stays round.

      keeper = Cauldron2D.Shape.polygon([{9, 14}, {23, 14}, {26, 30}, {6, 30}])
      shape = Cauldron2D.Shape.new(keeper, {120, 88}, origin: {16, 28}, scale: {-1, 1})
      Cauldron2D.Shape.contains?(shape, {121.5, 80.5})

  A world point is inside a rectangle or mask when the shape's pixel it falls on is
  solid; a pixel covers `[x, x + 1)` by `[y, y + 1)` of the shape's own pixels. It is
  inside a circle, capsule or polygon when it lies strictly within it.
  """

  alias Cauldron.Math
  alias Cauldron2D.Mask
  alias Cauldron2D.Shape.Polygon

  @enforce_keys [:form, :position]
  defstruct [:form, :position, origin: {0, 0}, scale: {1, 1}, cos: 1, sin: 0]

  @type point :: {number(), number()}
  @type form ::
          {:rectangle, number(), number()}
          | {:mask, Mask.t()}
          | {:circle, point(), number()}
          | {:capsule, point(), point(), number()}
          | {:polygon, [point()], [[point()]]}
  @type t :: %__MODULE__{
          form: form(),
          position: point(),
          origin: point(),
          scale: {number(), number()},
          cos: number(),
          sin: number()
        }

  @doc "`form` placed at `position`, with `:origin`, `:scale` and `:angle` as above."
  @spec new(form(), point(), keyword()) :: t()
  def new(form, position, opts \\ []) do
    {cos, sin} = cos_sin(Keyword.get(opts, :angle, 0))

    %__MODULE__{
      form: form,
      position: position,
      origin: Keyword.get(opts, :origin, {0, 0}),
      scale: Keyword.get(opts, :scale, {1, 1}),
      cos: cos,
      sin: sin
    }
  end

  @doc "A circle form around `center`."
  @spec circle(point(), number()) :: form()
  def circle(center, radius) when radius > 0, do: {:circle, center, radius}

  @doc "A capsule form: every point within `radius` of the segment from `from` to `to`."
  @spec capsule(point(), point(), number()) :: form()
  def capsule(from, to, radius) when radius > 0, do: {:capsule, from, to, radius}

  @doc """
  A polygon form through `points`, closed from the last back to the first, in either
  winding, its edges not crossing. Raises `ArgumentError` as `Cauldron2D.Shape.Polygon`
  does.
  """
  @spec polygon([point()]) :: form()
  def polygon(points) do
    corners = Polygon.corners(points)
    {:polygon, corners, Polygon.parts(corners)}
  end

  @doc "A polygon form of the box `{left, top, right, bottom}`."
  @spec box({number(), number(), number(), number()}) :: form()
  def box({left, top, right, bottom}) when right > left and bottom > top,
    do: polygon([{left, top}, {right, top}, {right, bottom}, {left, bottom}])

  @doc "The shape moved by `{dx, dy}` world pixels."
  @spec moved(t(), point()) :: t()
  def moved(%__MODULE__{position: {x, y}} = shape, {dx, dy}),
    do: %{shape | position: {x + dx, y + dy}}

  @doc "Whether the form is a circle, capsule or polygon, tested by its geometry rather than by pixels."
  @spec geometric?(t()) :: boolean()
  def geometric?(%__MODULE__{form: {kind, _, _}}) when kind in [:circle, :polygon], do: true
  def geometric?(%__MODULE__{form: {:capsule, _, _, _}}), do: true
  def geometric?(%__MODULE__{}), do: false

  @doc "Whether the world point `{x, y}` is inside the shape."
  @spec contains?(t(), point()) :: boolean()
  def contains?(%__MODULE__{scale: {scale_x, scale_y}}, _point)
      when scale_x == 0 or scale_y == 0,
      do: false

  def contains?(%__MODULE__{form: {:circle, center, radius}} = shape, point),
    do: within?(point, [to_world(shape, center)], world_radius(shape, radius))

  def contains?(%__MODULE__{form: {:capsule, from, to, radius}} = shape, point),
    do: within?(point, [to_world(shape, from), to_world(shape, to)], world_radius(shape, radius))

  def contains?(%__MODULE__{form: {:polygon, corners, _parts}} = shape, point),
    do: Polygon.inside?(corners, to_local(shape, point))

  def contains?(%__MODULE__{} = shape, point), do: solid?(shape.form, to_local(shape, point))

  @doc """
  The world rectangle `{left, top, right, bottom}` the shape lies within; `nil` for a
  shape scaled to nothing.
  """
  @spec bounds(t()) :: {number(), number(), number(), number()} | nil
  def bounds(%__MODULE__{scale: {scale_x, scale_y}}) when scale_x == 0 or scale_y == 0,
    do: nil

  def bounds(%__MODULE__{form: {:circle, center, radius}} = shape),
    do: around([to_world(shape, center)], world_radius(shape, radius))

  def bounds(%__MODULE__{form: {:capsule, from, to, radius}} = shape),
    do: around([to_world(shape, from), to_world(shape, to)], world_radius(shape, radius))

  def bounds(%__MODULE__{form: {:polygon, corners, _parts}} = shape),
    do: corners |> Enum.map(&to_world(shape, &1)) |> around(0)

  def bounds(%__MODULE__{} = shape) do
    {width, height} = size(shape.form)

    [{0, 0}, {width, 0}, {0, height}, {width, height}]
    |> Enum.map(&to_world(shape, &1))
    |> around(0)
  end

  @doc "Where the shape's own point `{u, v}` lands in the world."
  @spec to_world(t(), point()) :: point()
  def to_world(%__MODULE__{} = shape, {u, v}) do
    {origin_x, origin_y} = shape.origin
    {scale_x, scale_y} = shape.scale
    {x, y} = shape.position
    dx = (u - origin_x) * scale_x
    dy = (v - origin_y) * scale_y
    {x + dx * shape.cos + dy * shape.sin, y - dx * shape.sin + dy * shape.cos}
  end

  @doc "The radius in world pixels of a circle or capsule of `radius` in the shape's own pixels."
  @spec world_radius(t(), number()) :: number()
  def world_radius(%__MODULE__{scale: {scale_x, scale_y}}, radius),
    do: radius * max(abs(scale_x), abs(scale_y))

  defp cos_sin(degrees) do
    quarters = degrees / 90

    if quarters == Float.round(quarters * 1.0),
      do: elem({{1, 0}, {0, 1}, {-1, 0}, {0, -1}}, Integer.mod(round(quarters), 4)),
      else:
        degrees |> Kernel.*(Math.pi() / 180) |> Math.sin_cos() |> then(fn {s, c} -> {c, s} end)
  end

  defp around(points, reach) do
    {xs, ys} = Enum.unzip(points)
    {Enum.min(xs) - reach, Enum.min(ys) - reach, Enum.max(xs) + reach, Enum.max(ys) + reach}
  end

  defp within?(point, [center], radius), do: square_distance(point, center) < radius * radius

  defp within?(point, [from, to], radius),
    do: square_distance(point, nearest_on(from, to, point)) < radius * radius

  defp nearest_on({ax, ay} = from, {bx, by}, {px, py}) do
    {dx, dy} = {bx - ax, by - ay}
    length = dx * dx + dy * dy

    if length == 0 do
      from
    else
      t = (((px - ax) * dx + (py - ay) * dy) / length) |> max(0.0) |> min(1.0)
      {ax + dx * t, ay + dy * t}
    end
  end

  defp square_distance({x1, y1}, {x2, y2}), do: (x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2)

  defp size({:rectangle, width, height}), do: {width, height}
  defp size({:mask, %Mask{width: width, height: height}}), do: {width, height}

  defp to_local(%__MODULE__{} = shape, {px, py}) do
    {origin_x, origin_y} = shape.origin
    {scale_x, scale_y} = shape.scale
    {x, y} = shape.position
    rx = px - x
    ry = py - y

    {(rx * shape.cos - ry * shape.sin) / scale_x + origin_x,
     (rx * shape.sin + ry * shape.cos) / scale_y + origin_y}
  end

  defp solid?({:rectangle, width, height}, {u, v}),
    do: u >= 0 and v >= 0 and u < width and v < height

  defp solid?({:mask, %Mask{} = mask}, {u, v}) when u >= 0 and v >= 0,
    do: Mask.set?(mask, {floor(u), floor(v)})

  defp solid?({:mask, %Mask{}}, _point), do: false
end
