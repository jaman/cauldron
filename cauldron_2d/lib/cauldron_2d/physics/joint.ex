defmodule Cauldron2D.Physics.Joint do
  @moduledoc """
  Joints between two bodies of `Cauldron2D.Physics`, each held by an impulse every pass:

    * `{:hinge, a, b, anchor}` — the bodies turn about one shared point, given in the
      world where they are joined
    * `{:rod, a, b, anchor_a, anchor_b}` — two points, one on each, kept the distance
      apart they are when joined
    * `{:rope, a, b, anchor_a, anchor_b, length}` — two points no further apart than
      `length` (by default the distance when joined), free to come closer

  Anchors are given in the world and kept in each body's own frame.
  """

  alias Cauldron.Math
  alias Cauldron2D.Physics.{Arbiter, Body}

  @bias 0.2

  @type spec ::
          {:hinge, term(), term(), {number(), number()}}
          | {:rod, term(), term(), {number(), number()}, {number(), number()}}
          | {:rope, term(), term(), {number(), number()}, {number(), number()}}
          | {:rope, term(), term(), {number(), number()}, {number(), number()}, number()}
  @type t :: map()

  @doc "A joint of `spec` between bodies as they are now in `bodies`."
  @spec new(spec(), %{term() => Body.t()}) :: t()
  def new({:hinge, a, b, anchor}, bodies) do
    %{
      kind: :hinge,
      a: a,
      b: b,
      local_a: local(bodies[a], anchor),
      local_b: local(bodies[b], anchor),
      impulse: {0.0, 0.0}
    }
  end

  def new({kind, a, b, anchor_a, anchor_b}, bodies) when kind in [:rod, :rope],
    do: new({kind, a, b, anchor_a, anchor_b, distance(anchor_a, anchor_b)}, bodies)

  def new({kind, a, b, anchor_a, anchor_b, length}, bodies) when kind in [:rod, :rope] do
    %{
      kind: kind,
      a: a,
      b: b,
      local_a: local(bodies[a], anchor_a),
      local_b: local(bodies[b], anchor_b),
      length: length / 1,
      impulse: 0.0
    }
  end

  @doc "Before the passes: the joint's masses and correction, and last step's impulse applied again."
  @spec prepare(t(), %{term() => Body.t()}, map(), float()) :: {t(), map()}
  def prepare(joint, bodies, velocities, inverse_dt) do
    a = bodies[joint.a]
    b = bodies[joint.b]
    r1 = world_arm(a, joint.local_a)
    r2 = world_arm(b, joint.local_b)
    gap = sub(add(b.position, r2), add(a.position, r1))
    joint = Map.merge(joint, %{r1: r1, r2: r2})
    prepared(joint, a, b, gap, velocities, inverse_dt)
  end

  @doc "One pass of the joint's impulse."
  @spec apply_impulse(t(), %{term() => Body.t()}, map()) :: {t(), map()}
  def apply_impulse(%{kind: :hinge} = joint, bodies, velocities) do
    a = bodies[joint.a]
    b = bodies[joint.b]
    dv = Arbiter.relative(velocities, a, b, joint.r1, joint.r2)
    impulse = times(joint.matrix, sub(joint.bias, dv))

    {%{joint | impulse: add(joint.impulse, impulse)},
     Arbiter.push(velocities, a, b, joint, impulse)}
  end

  def apply_impulse(%{active: false} = joint, _bodies, velocities), do: {joint, velocities}

  def apply_impulse(joint, bodies, velocities) do
    a = bodies[joint.a]
    b = bodies[joint.b]
    speed = dot(Arbiter.relative(velocities, a, b, joint.r1, joint.r2), joint.direction)
    change = joint.mass * (joint.bias - speed)

    total =
      if joint.kind == :rope, do: min(joint.impulse + change, 0.0), else: joint.impulse + change

    impulse = scale(joint.direction, total - joint.impulse)
    {%{joint | impulse: total}, Arbiter.push(velocities, a, b, joint, impulse)}
  end

  defp prepared(%{kind: :hinge, r1: r1, r2: r2} = joint, a, b, gap, velocities, inverse_dt) do
    {ma, mb, ia, ib} = {a.inverse_mass, b.inverse_mass, a.inverse_inertia, b.inverse_inertia}
    {x1, y1} = r1
    {x2, y2} = r2
    k11 = ma + mb + ia * y1 * y1 + ib * y2 * y2
    k12 = -ia * x1 * y1 - ib * x2 * y2
    k22 = ma + mb + ia * x1 * x1 + ib * x2 * x2
    determinant = k11 * k22 - k12 * k12

    matrix =
      if determinant == 0,
        do: {0.0, 0.0, 0.0, 0.0},
        else: {k22 / determinant, -k12 / determinant, -k12 / determinant, k11 / determinant}

    joint = Map.merge(joint, %{matrix: matrix, bias: scale(gap, -@bias * inverse_dt)})
    {joint, Arbiter.push(velocities, a, b, joint, joint.impulse)}
  end

  defp prepared(%{r1: r1, r2: r2} = joint, a, b, gap, velocities, inverse_dt) do
    length = distance({0.0, 0.0}, gap)
    direction = if length > 1.0e-12, do: scale(gap, 1.0 / length), else: {1.0, 0.0}
    stretch = length - joint.length
    active = joint.kind == :rod or stretch > 0

    k =
      a.inverse_mass + b.inverse_mass + a.inverse_inertia * square(cross(r1, direction)) +
        b.inverse_inertia * square(cross(r2, direction))

    impulse = if active, do: joint.impulse, else: 0.0

    joint =
      Map.merge(joint, %{
        direction: direction,
        mass: if(k > 0, do: 1.0 / k, else: 0.0),
        bias: -@bias * inverse_dt * stretch,
        active: active,
        impulse: impulse
      })

    {joint, Arbiter.push(velocities, a, b, joint, scale(direction, impulse))}
  end

  defp local(%Body{position: position, angle: angle}, anchor) do
    {sine, cosine} = Math.sin_cos(-angle)
    {x, y} = sub(vec(anchor), position)
    {x * cosine - y * sine, x * sine + y * cosine}
  end

  defp world_arm(%Body{angle: angle}, {x, y}) do
    {sine, cosine} = Math.sin_cos(angle)
    {x * cosine - y * sine, x * sine + y * cosine}
  end

  defp times({m11, m12, m21, m22}, {x, y}), do: {m11 * x + m12 * y, m21 * x + m22 * y}
  defp distance(a, b), do: Math.sqrt(dot(sub(b, a), sub(b, a)))
  defp square(x), do: x * x
  defp cross({a, b}, {c, d}), do: a * d - b * c
  defp add({a, b}, {c, d}), do: {a + c, b + d}
  defp sub({a, b}, {c, d}), do: {a - c, b - d}
  defp scale({a, b}, s), do: {a * s, b * s}
  defp dot({a, b}, {c, d}), do: a * c + b * d
  defp vec({x, y}), do: {x / 1, y / 1}
end
