defmodule Cauldron3D.Scene.Shape do
  @moduledoc """
  A collision shape in 3D, placed at a position and a rotation, in the scene's units.

  The forms:

    * `{:box, {hx, hy, hz}}` — a box of those half sizes, centered on its place
    * `{:sphere, radius}`
    * `{:capsule, half, radius}` — the points within `radius` of the segment from `-half`
      to `half` along its local y
    * `{:hull, points}` — the convex hull of `points` (a tuple of `{x, y, z}`), in its
      own frame
    * `{:mesh, tree}` — triangles (`Cauldron3D.Scene.Shape.Tree`), for static level
      geometry; a mesh never moves
    * `{:compound, shapes}` — several shapes placed in this one's frame

  Boxes, spheres, capsules and hulls are convex: `support/2` gives the point of one
  furthest along a direction, and every test on them (`Cauldron3D.Scene.Shape.Query`)
  is made through it. Every test uses addition, multiplication and square roots only, so
  it gives the same answer on every machine.

      crate = Cauldron3D.Scene.Shape.box({0.5, 0.5, 0.5}) |> Cauldron3D.Scene.Shape.at({2.0, 0.5, 0.0})
      Cauldron3D.Scene.Shape.bounds(crate)
      #=> {{1.5, 0.0, -0.5}, {2.5, 1.0, 0.5}}
  """

  alias Cauldron3D.Scene.{Mesh, Quat}
  alias Cauldron3D.Scene.Shape.{Directions, Tree}

  @type vec :: {float(), float(), float()}
  @type form ::
          {:box, vec()}
          | {:sphere, float()}
          | {:capsule, float(), float()}
          | {:hull, tuple()}
          | {:mesh, Tree.t()}
          | {:compound, [t()]}

  @enforce_keys [:form]
  defstruct [:form, position: {0.0, 0.0, 0.0}, rotation: {0.0, 0.0, 0.0, 1.0}]

  @type t :: %__MODULE__{form: form(), position: vec(), rotation: Quat.t()}

  @doc "A box of half sizes `{hx, hy, hz}`."
  @spec box({number(), number(), number()}) :: t()
  def box({hx, hy, hz}) when hx > 0 and hy > 0 and hz > 0,
    do: %__MODULE__{form: {:box, {hx / 1, hy / 1, hz / 1}}}

  @doc "A sphere of `radius`."
  @spec sphere(number()) :: t()
  def sphere(radius) when radius > 0, do: %__MODULE__{form: {:sphere, radius / 1}}

  @doc "A capsule: the points within `radius` of the segment from `-half` to `half` along y."
  @spec capsule(number(), number()) :: t()
  def capsule(half, radius) when half >= 0 and radius > 0,
    do: %__MODULE__{form: {:capsule, half / 1, radius / 1}}

  @doc """
  The convex hull of `points`. Of many points, those furthest along each of 162 directions
  spread over the sphere are kept, so a hull of a large model is tested quickly; the
  hull they make lies within the model's own.
  """
  @spec hull([vec()] | tuple()) :: t()
  def hull(points) when is_tuple(points), do: hull(Tuple.to_list(points))

  def hull([_, _, _, _ | _] = points) do
    kept = if length(points) > 162, do: Directions.extremes(points), else: Enum.uniq(points)
    %__MODULE__{form: {:hull, kept |> Enum.map(&float/1) |> List.to_tuple()}}
  end

  @doc "A static mesh of `triangles` (`[{a, b, c}]`) or of a `Cauldron3D.Scene.Mesh`'s triangles."
  @spec mesh([{vec(), vec(), vec()}] | Mesh.t()) :: t()
  def mesh(%Mesh{} = mesh), do: mesh(triangles(mesh))
  def mesh([_ | _] = triangles), do: %__MODULE__{form: {:mesh, Tree.build(triangles)}}

  @doc "Several shapes moved and turned as one."
  @spec compound([t()]) :: t()
  def compound([_ | _] = shapes), do: %__MODULE__{form: {:compound, shapes}}

  @doc "`shape` placed at `position`, turned by `rotation`."
  @spec at(t(), {number(), number(), number()}, Quat.t()) :: t()
  def at(%__MODULE__{} = shape, position, rotation \\ {0.0, 0.0, 0.0, 1.0}),
    do: %{shape | position: float(position), rotation: rotation}

  @doc "`shape` moved by `delta`."
  @spec moved(t(), {number(), number(), number()}) :: t()
  def moved(%__MODULE__{position: position} = shape, delta),
    do: %{shape | position: add(position, float(delta))}

  @doc "Whether every test on `shape` is made through its support point."
  @spec convex?(t()) :: boolean()
  def convex?(%__MODULE__{form: {kind, _}}) when kind in [:sphere, :hull, :box], do: true
  def convex?(%__MODULE__{form: {:capsule, _, _}}), do: true
  def convex?(%__MODULE__{}), do: false

  @doc "The point of convex `shape` furthest along `direction`, in the world."
  @spec support(t(), vec()) :: vec()
  def support(%__MODULE__{form: form, position: position, rotation: rotation}, direction) do
    local = Quat.rotate(conjugate(rotation), direction)
    position |> add(Quat.rotate(rotation, local_support(form, local))) |> float()
  end

  @doc "The box around `shape` in the world: `{min, max}`."
  @spec bounds(t()) :: {vec(), vec()}
  def bounds(%__MODULE__{form: {:compound, shapes}} = shape) do
    shapes |> Enum.map(&bounds(child(shape, &1))) |> Enum.reduce(&union/2)
  end

  def bounds(%__MODULE__{form: {:mesh, tree}, position: position, rotation: rotation}) do
    {min, max} = Tree.bounds(tree)
    corners(min, max) |> Enum.map(&add(position, Quat.rotate(rotation, &1))) |> box_of()
  end

  def bounds(%__MODULE__{} = shape) do
    axes = [{1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}]
    highs = Enum.map(axes, &support(shape, &1))
    lows = Enum.map(axes, &support(shape, scale(&1, -1.0)))

    {{elem(Enum.at(lows, 0), 0), elem(Enum.at(lows, 1), 1), elem(Enum.at(lows, 2), 2)},
     {elem(Enum.at(highs, 0), 0), elem(Enum.at(highs, 1), 1), elem(Enum.at(highs, 2), 2)}}
  end

  @doc "A child of a compound placed in the world: the compound's place and turn applied to it."
  @spec child(t(), t()) :: t()
  def child(%__MODULE__{position: position, rotation: rotation}, %__MODULE__{} = inner) do
    %{
      inner
      | position: add(position, Quat.rotate(rotation, inner.position)),
        rotation: Quat.multiply(rotation, inner.rotation)
    }
  end

  @doc "The box that fits `points` (or a mesh's vertices), placed at their middle."
  @spec fit_box([vec()] | Mesh.t()) :: t()
  def fit_box(%Mesh{} = mesh), do: fit_box(positions(mesh))

  def fit_box(points) do
    {min, max} = box_of(points)
    half = scale(sub(max, min), 0.5)
    half |> positive() |> box() |> at(scale(add(min, max), 0.5))
  end

  @doc "The sphere around `points` (or a mesh's vertices), centered on their box's middle."
  @spec fit_sphere([vec()] | Mesh.t()) :: t()
  def fit_sphere(%Mesh{} = mesh), do: fit_sphere(positions(mesh))

  def fit_sphere(points) do
    {min, max} = box_of(points)
    center = scale(add(min, max), 0.5)
    radius = points |> Enum.map(&norm(sub(&1, center))) |> Enum.max()
    radius |> max(1.0e-6) |> sphere() |> at(center)
  end

  @doc "The vertex positions of a mesh."
  @spec positions(Mesh.t()) :: [vec()]
  def positions(%Mesh{vertices: vertices}),
    do:
      for(
        <<x::little-float-32, y::little-float-32, z::little-float-32,
          _rest::binary-size(36) <- vertices>>,
        do: {x, y, z}
      )

  @doc "The triangles of a mesh, three positions each."
  @spec triangles(Mesh.t()) :: [{vec(), vec(), vec()}]
  def triangles(%Mesh{indices: indices} = mesh) do
    points = mesh |> positions() |> List.to_tuple()

    for <<a::little-32, b::little-32, c::little-32 <- indices>>,
      do: {elem(points, a), elem(points, b), elem(points, c)}
  end

  @doc false
  def conjugate({x, y, z, w}), do: {-x, -y, -z, w}

  defp local_support({:box, {hx, hy, hz}}, {x, y, z}),
    do: {sign(x) * hx, sign(y) * hy, sign(z) * hz}

  defp local_support({:sphere, radius}, direction), do: scale(unit(direction), radius)

  defp local_support({:capsule, half, radius}, {_x, y, _z} = direction),
    do: add({0.0, sign(y) * half, 0.0}, scale(unit(direction), radius))

  defp local_support({:hull, points}, direction) do
    points |> Tuple.to_list() |> Enum.max_by(&dot(&1, direction))
  end

  defp sign(value) when value < 0, do: -1.0
  defp sign(_value), do: 1.0

  defp corners({x1, y1, z1}, {x2, y2, z2}),
    do: for(x <- [x1, x2], y <- [y1, y2], z <- [z1, z2], do: {x, y, z})

  defp box_of(points) do
    Enum.reduce(points, {hd(points), hd(points)}, fn {x, y, z}, {{a, b, c}, {d, e, f}} ->
      {{min(a, x), min(b, y), min(c, z)}, {max(d, x), max(e, y), max(f, z)}}
    end)
  end

  defp union({{a, b, c}, {d, e, f}}, {{g, h, i}, {j, k, l}}),
    do: {{min(a, g), min(b, h), min(c, i)}, {max(d, j), max(e, k), max(f, l)}}

  defp positive({x, y, z}), do: {max(x, 1.0e-6), max(y, 1.0e-6), max(z, 1.0e-6)}
  defp float({x, y, z}), do: {x / 1, y / 1, z / 1}
  defp add({a, b, c}, {d, e, f}), do: {a + d, b + e, c + f}
  defp sub({a, b, c}, {d, e, f}), do: {a - d, b - e, c - f}
  defp scale({a, b, c}, s), do: {a * s, b * s, c * s}
  defp dot({a, b, c}, {d, e, f}), do: a * d + b * e + c * f
  defp norm(v), do: :math.sqrt(dot(v, v))

  defp unit(v) do
    size = norm(v)
    if size == 0, do: {1.0, 0.0, 0.0}, else: scale(v, 1.0 / size)
  end
end
