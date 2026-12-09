defmodule Cauldron2D.Physics.Body do
  @moduledoc """
  A rigid body of `Cauldron2D.Physics`: its shapes, its mass and how it turns, where it is
  and how it moves.

  Shapes are in the body's own frame, about its position, which it turns about:

    * `{:circle, {x, y}, radius}`
    * `{:polygon, points}` — convex, its points in order around it
    * `{:box, half_width, half_height}` — a polygon

  A `:dynamic` body has mass (`:mass`, or `:density` times its shapes' area) and moves
  under forces, impulses and contacts; a `:static` body never moves; a `:kinematic` body
  moves by its own velocity and pushes dynamic bodies without being pushed.

      Cauldron2D.Physics.Body.new(:crate, shapes: [{:box, 0.5, 0.5}], position: {3.0, 1.0}, density: 1.0)
  """

  alias Cauldron.Math

  @type vec :: {float(), float()}
  @type shape :: {:circle, vec(), float()} | {:polygon, [vec()]}
  @type t :: %__MODULE__{
          id: term(),
          kind: :dynamic | :static | :kinematic,
          shapes: [shape()],
          position: vec(),
          angle: float(),
          velocity: vec(),
          spin: float(),
          force: vec(),
          torque: float(),
          mass: float(),
          inverse_mass: float(),
          inverse_inertia: float(),
          friction: float(),
          restitution: float(),
          gravity_scale: float(),
          damping: float(),
          spin_damping: float(),
          asleep: boolean(),
          rest: float(),
          layers: term(),
          one_way: {float(), float()} | nil
        }

  @enforce_keys [:id]
  defstruct [
    :id,
    kind: :dynamic,
    shapes: [],
    position: {0.0, 0.0},
    angle: 0.0,
    velocity: {0.0, 0.0},
    spin: 0.0,
    force: {0.0, 0.0},
    torque: 0.0,
    mass: 0.0,
    inverse_mass: 0.0,
    inverse_inertia: 0.0,
    friction: 0.4,
    restitution: 0.0,
    gravity_scale: 1.0,
    damping: 0.0,
    spin_damping: 0.0,
    asleep: false,
    rest: 0.0,
    layers: nil,
    one_way: nil
  ]

  @doc """
  A body named `id`. Options: `:kind`, `:shapes`, `:position`, `:angle`, `:velocity`,
  `:spin` (radians a second), `:mass` or `:density` (default 1.0), `:fixed_rotation`,
  `:friction` (0.4), `:restitution` (0.0), `:gravity_scale` (1.0), `:damping` and
  `:spin_damping` (each a share lost a second), `:layers` (anything `Cauldron2D.Physics`'s
  `:meets` function takes), `:one_way` (for a static body: the direction `{x, y}` its
  solid side faces; it holds only bodies meeting it from that side, as a platform does).
  """
  @spec new(term(), keyword()) :: t()
  def new(id, opts) do
    shapes = opts |> Keyword.get(:shapes, []) |> Enum.map(&shape!/1)
    kind = Keyword.get(opts, :kind, :dynamic)

    body = %__MODULE__{
      id: id,
      kind: kind,
      shapes: shapes,
      position: vec(Keyword.get(opts, :position, {0.0, 0.0})),
      angle: Keyword.get(opts, :angle, 0.0) / 1,
      velocity: vec(Keyword.get(opts, :velocity, {0.0, 0.0})),
      spin: Keyword.get(opts, :spin, 0.0) / 1,
      friction: Keyword.get(opts, :friction, 0.4) / 1,
      restitution: Keyword.get(opts, :restitution, 0.0) / 1,
      gravity_scale: Keyword.get(opts, :gravity_scale, 1.0) / 1,
      damping: Keyword.get(opts, :damping, 0.0) / 1,
      spin_damping: Keyword.get(opts, :spin_damping, 0.0) / 1,
      layers: Keyword.get(opts, :layers),
      one_way: one_way(Keyword.get(opts, :one_way))
    }

    if kind == :dynamic, do: weighed(body, opts), else: body
  end

  @doc "`body`'s shapes placed in the world: circles' centers and polygons' points moved and turned with it."
  @spec posed(t()) :: [shape()]
  def posed(%__MODULE__{shapes: shapes, position: position, angle: angle}) do
    {sine, cosine} = Math.sin_cos(angle)
    place = fn point -> add(position, turn(point, sine, cosine)) end

    Enum.map(shapes, fn
      {:circle, center, radius} -> {:circle, place.(center), radius}
      {:polygon, points} -> {:polygon, Enum.map(points, place)}
    end)
  end

  @doc "The box around posed shapes: `{left, top, right, bottom}`."
  @spec bounds([shape()]) :: {float(), float(), float(), float()}
  def bounds(posed) do
    posed
    |> Enum.flat_map(fn
      {:circle, {x, y}, r} -> [{x - r, y - r}, {x + r, y + r}]
      {:polygon, points} -> points
    end)
    |> Enum.reduce(nil, fn
      {x, y}, nil -> {x, y, x, y}
      {x, y}, {l, t, r, b} -> {min(l, x), min(t, y), max(r, x), max(b, y)}
    end)
  end

  @doc "Whether contacts and joints move `body`."
  @spec moved?(t()) :: boolean()
  def moved?(%__MODULE__{kind: :dynamic}), do: true
  def moved?(%__MODULE__{}), do: false

  defp weighed(body, opts) do
    {area, second_moment} =
      Enum.reduce(body.shapes, {0.0, 0.0}, fn shape, {a, i} -> add_moments(shape, a, i) end)

    mass =
      Keyword.get_lazy(opts, :mass, fn -> Keyword.get(opts, :density, 1.0) * max(area, 1.0e-9) end) /
        1

    inertia = if area > 0, do: second_moment * mass / area, else: 0.0
    fixed? = Keyword.get(opts, :fixed_rotation, false) or inertia <= 0

    %{
      body
      | mass: mass,
        inverse_mass: if(mass > 0, do: 1.0 / mass, else: 0.0),
        inverse_inertia: if(fixed?, do: 0.0, else: 1.0 / inertia)
    }
  end

  defp add_moments({:circle, {x, y}, r}, area, moment) do
    a = Math.pi() * r * r
    {area + a, moment + a * (r * r / 2 + x * x + y * y)}
  end

  defp add_moments({:polygon, points}, area, moment) do
    pairs = Enum.zip(points, tl(points) ++ [hd(points)])

    Enum.reduce(pairs, {area, moment}, fn {{x1, y1}, {x2, y2}}, {area, moment} ->
      cross = x1 * y2 - x2 * y1
      a = cross / 2
      i = cross * (x1 * x1 + x1 * x2 + x2 * x2 + y1 * y1 + y1 * y2 + y2 * y2) / 12
      {area + a, moment + i}
    end)
  end

  defp one_way(nil), do: nil

  defp one_way({x, y}) do
    size = :math.sqrt(x * x + y * y)
    {x / size, y / size}
  end

  defp shape!({:box, hw, hh}) when hw > 0 and hh > 0,
    do: {:polygon, [{-hw / 1, -hh / 1}, {hw / 1, -hh / 1}, {hw / 1, hh / 1}, {-hw / 1, hh / 1}]}

  defp shape!({:circle, center, r}) when r > 0, do: {:circle, vec(center), r / 1}

  defp shape!({:polygon, [_, _, _ | _] = points}) do
    points = Enum.map(points, &vec/1)
    if signed_area(points) < 0, do: {:polygon, Enum.reverse(points)}, else: {:polygon, points}
  end

  defp signed_area(points) do
    points
    |> Enum.zip(tl(points) ++ [hd(points)])
    |> Enum.reduce(0.0, fn {{x1, y1}, {x2, y2}}, sum -> sum + x1 * y2 - x2 * y1 end)
  end

  defp turn({x, y}, sine, cosine), do: {x * cosine - y * sine, x * sine + y * cosine}
  defp add({a, b}, {c, d}), do: {a + c, b + d}
  defp vec({x, y}), do: {x / 1, y / 1}
end
