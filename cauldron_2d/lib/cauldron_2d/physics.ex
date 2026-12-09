defmodule Cauldron2D.Physics do
  @moduledoc """
  Rigid bodies with mass, in a world value stepped by the game: bodies
  (`Cauldron2D.Physics.Body`) of circles, boxes and convex polygons that fall, collide,
  push each other, bounce, rub, turn, rest, and hang from joints
  (`Cauldron2D.Physics.Joint`).

  Units are the game's (tiles, seconds); `y` grows downward, so gravity is positive `y`.
  Every step runs in the same order on every machine, with `Cauldron.Math` for its
  trigonometry, so worlds stepped alike stay alike.

      world =
        Cauldron2D.Physics.new(gravity: {0.0, 20.0})
        |> Cauldron2D.Physics.add(:floor, kind: :static, shapes: [{:box, 10.0, 0.5}], position: {0.0, 10.0})
        |> Cauldron2D.Physics.add(:crate, shapes: [{:box, 0.5, 0.5}], position: {0.0, 2.0})
        |> Cauldron2D.Physics.step(1 / 60)

      Cauldron2D.Physics.body(world, :crate).position

  A step: forces and gravity change the velocities of awake bodies; pairs of bodies
  within a few `:slop`s of each other are found and their contacts worked out; the
  contacts' and joints' impulses are applied (each step's impulses kept for the next),
  letting bodies close no more than the gap between them; bodies that meet bounce by
  their restitution; overlapping bodies are pushed apart without changing their
  velocities; positions follow the velocities; a body moving further than half its
  thickness in the step stops where it first meets a static or kinematic body, so it
  never passes through a wall; and a group of bodies touching one another that has
  stayed still for half a second sleeps until something touches it, pushes it or
  moves it.

  ## Options of `new/1`

    * `:gravity` — `{x, y}`, default `{0.0, 20.0}`
    * `:iterations` — impulse passes a step, default 8
    * `:meets` — `fn layers_a, layers_b -> boolean end`, whether bodies of those
      `:layers` collide; by default every pair does
    * `:slop` — how far bodies may sink into each other before they are pushed apart,
      default 0.01
  """

  alias Cauldron2D.Physics.{Arbiter, Body, Collide, Joint, Sweep}

  @speculative 4.0

  @sleep_speed 0.02
  @sleep_spin 0.035
  @sleep_after 0.5

  @type t :: %__MODULE__{
          bodies: %{term() => Body.t()},
          joints: %{term() => Joint.t()},
          arbiters: %{{term(), term()} => Arbiter.t()},
          gravity: {float(), float()},
          iterations: pos_integer(),
          meets: (term(), term() -> boolean()),
          slop: float()
        }

  defstruct bodies: %{},
            joints: %{},
            arbiters: %{},
            gravity: {0.0, 20.0},
            iterations: 8,
            meets: nil,
            slop: 0.01

  @doc "An empty world; see the module documentation for the options."
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    {gx, gy} = Keyword.get(opts, :gravity, {0.0, 20.0})

    %__MODULE__{
      gravity: {gx / 1, gy / 1},
      iterations: Keyword.get(opts, :iterations, 8),
      meets: Keyword.get(opts, :meets, fn _a, _b -> true end),
      slop: Keyword.get(opts, :slop, 0.01) / 1
    }
  end

  @doc "`world` with a body named `id`, made with `Cauldron2D.Physics.Body.new/2`'s options."
  @spec add(t(), term(), keyword()) :: t()
  def add(%__MODULE__{} = world, id, opts),
    do: %{world | bodies: Map.put(world.bodies, id, Body.new(id, opts))}

  @doc "`world` without body `id`, its contacts and its joints."
  @spec remove(t(), term()) :: t()
  def remove(%__MODULE__{} = world, id) do
    %{
      world
      | bodies: Map.delete(world.bodies, id),
        arbiters: Map.reject(world.arbiters, fn {{a, b}, _} -> a == id or b == id end),
        joints: Map.reject(world.joints, fn {_name, joint} -> joint.a == id or joint.b == id end)
    }
  end

  @doc "`world` with joint `name` of `spec` (`Cauldron2D.Physics.Joint`) between two of its bodies, which wake."
  @spec join(t(), term(), Joint.spec()) :: t()
  def join(%__MODULE__{} = world, name, spec) do
    joint = Joint.new(spec, world.bodies)
    world = %{world | joints: Map.put(world.joints, name, joint)}
    world |> wake(joint.a) |> wake(joint.b)
  end

  @doc "`world` without joint `name`."
  @spec unjoin(t(), term()) :: t()
  def unjoin(%__MODULE__{} = world, name), do: %{world | joints: Map.delete(world.joints, name)}

  @doc "Body `id`, or `nil`."
  @spec body(t(), term()) :: Body.t() | nil
  def body(%__MODULE__{bodies: bodies}, id), do: Map.get(bodies, id)

  @doc "`world` with body `id` pushed by `impulse` at world `point` (its position by default); it wakes."
  @spec impulse(t(), term(), {number(), number()}, {number(), number()} | nil) :: t()
  def impulse(%__MODULE__{} = world, id, impulse, point \\ nil) do
    update(world, id, fn body ->
      {px, py} = impulse
      {rx, ry} = sub(point || body.position, body.position)

      %{
        body
        | velocity: add(body.velocity, {px * body.inverse_mass, py * body.inverse_mass}),
          spin: body.spin + body.inverse_inertia * (rx * py - ry * px)
      }
    end)
  end

  @doc "`world` with `force` on body `id` for the next step; it wakes."
  @spec force(t(), term(), {number(), number()}) :: t()
  def force(%__MODULE__{} = world, id, {fx, fy}),
    do: update(world, id, &%{&1 | force: add(&1.force, {fx / 1, fy / 1})})

  @doc "`world` with body `id`'s place, turn, velocity or spin set from `fields`; it wakes."
  @spec set(t(), term(), keyword()) :: t()
  def set(%__MODULE__{} = world, id, fields) do
    update(world, id, fn body ->
      Enum.reduce(fields, body, fn
        {key, {x, y}}, body when key in [:position, :velocity] ->
          Map.put(body, key, {x / 1, y / 1})

        {key, value}, body when key in [:angle, :spin] ->
          Map.put(body, key, value / 1)
      end)
    end)
  end

  @doc "The pairs of bodies touching after the last step, each `{a, b}` once."
  @spec touching(t()) :: [{term(), term()}]
  def touching(%__MODULE__{arbiters: arbiters}), do: arbiters |> Map.keys() |> Enum.sort()

  @doc "`world` `dt` seconds on."
  @spec step(t(), number()) :: t()
  def step(%__MODULE__{} = world, dt) when dt > 0 do
    dt = dt / 1
    bodies = Map.new(world.bodies, fn {id, body} -> {id, forced(body, world.gravity, dt)} end)
    world = %{world | bodies: bodies}
    world = %{world | arbiters: collide(world, posed(world))}
    velocities = Map.new(bodies, fn {id, body} -> {id, {body.velocity, body.spin}} end)
    {world, velocities, corrections} = solve(world, velocities, 1.0 / dt)

    bodies =
      Map.new(world.bodies, fn {id, body} ->
        {id, moved(body, Map.fetch!(velocities, id), Map.fetch!(corrections, id), dt)}
      end)

    rest(%{world | bodies: swept(world, bodies)}, dt)
  end

  defp update(world, id, fun) do
    case Map.fetch(world.bodies, id) do
      {:ok, body} ->
        %{world | bodies: Map.put(world.bodies, id, %{fun.(body) | asleep: false, rest: 0.0})}

      :error ->
        world
    end
  end

  defp wake(world, id), do: update(world, id, & &1)

  defp posed(world) do
    world.bodies
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {id, body} ->
      shapes = Body.posed(body)
      {id, body, shapes, if(shapes == [], do: nil, else: reach(shapes, world.slop))}
    end)
    |> Enum.reject(fn {_id, _body, _shapes, bounds} -> bounds == nil end)
  end

  defp reach(shapes, slop) do
    {left, top, right, bottom} = Body.bounds(shapes)
    grow = @speculative * slop
    {left - grow, top - grow, right + grow, bottom + grow}
  end

  defp collide(world, posed) do
    posed
    |> Enum.sort_by(fn {id, _body, _shapes, {left, _t, _r, _b}} -> {left, id} end)
    |> pairs([], [])
    |> Enum.filter(fn {{_ia, a, _sa, _ba}, {_ib, b, _sb, _bb}} -> worth?(world, a, b) end)
    |> Enum.reduce(%{}, fn {{_, a, shapes_a, _}, {_, b, shapes_b, _}}, arbiters ->
      {a, b, shapes_a, shapes_b} = ordered(a, b, shapes_a, shapes_b)
      margin = @speculative * world.slop

      contacts =
        for sa <- shapes_a,
            sb <- shapes_b,
            contact <- Collide.shapes(sa, sb, margin),
            held?(a, b, contact),
            do: contact

      if contacts == [],
        do: arbiters,
        else:
          Map.put(
            arbiters,
            {a.id, b.id},
            Arbiter.new(a, b, contacts, Map.get(world.arbiters, {a.id, b.id}))
          )
    end)
  end

  defp swept(world, moved) do
    Map.new(moved, fn {id, finish} ->
      start = Map.fetch!(world.bodies, id)

      if finish.kind == :dynamic and not finish.asleep and Sweep.fast?(start, finish),
        do: {id, stopped(world, moved, start, finish)},
        else: {id, finish}
    end)
  end

  defp stopped(world, moved, start, finish) do
    path = around(start, finish)

    moved
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.filter(fn {_id, other} ->
      other.kind != :dynamic and world.meets.(finish.layers, other.layers)
    end)
    |> Enum.flat_map(&impact(world, path, start, finish, &1))
    |> case do
      [] ->
        finish

      times ->
        %{
          Sweep.pose(start, finish, Enum.min(times))
          | velocity: finish.velocity,
            spin: finish.spin
        }
    end
  end

  defp impact(world, path, start, finish, {other_id, other_finish}) do
    other_start = Map.fetch!(world.bodies, other_id)

    with true <- overlap?(path, around(other_start, other_finish)),
         t when is_float(t) <-
           Sweep.impact({start, finish}, {other_start, other_finish}, world.slop),
         true <-
           held_at?(world, Sweep.pose(start, finish, t), Sweep.pose(other_start, other_finish, t)) do
      [t]
    else
      _missed -> []
    end
  end

  defp around(start, finish) do
    case Body.posed(start) ++ Body.posed(finish) do
      [] -> nil
      shapes -> Body.bounds(shapes)
    end
  end

  defp overlap?(nil, _other), do: false
  defp overlap?(_path, nil), do: false

  defp overlap?({l1, t1, r1, b1}, {l2, t2, r2, b2}),
    do: l1 <= r2 and l2 <= r1 and t1 <= b2 and t2 <= b1

  defp held_at?(_world, %Body{one_way: nil}, %Body{one_way: nil}), do: true

  defp held_at?(world, a, b) do
    {first, second} = if a.id <= b.id, do: {a, b}, else: {b, a}

    Enum.any?(
      for sa <- Body.posed(first),
          sb <- Body.posed(second),
          contact <- Collide.shapes(sa, sb, @speculative * world.slop),
          do: held?(first, second, contact)
    )
  end

  defp pairs([], _open, found), do: Enum.reverse(found)

  defp pairs([{_id, _body, _shapes, {left, _t, _r, _b}} = next | rest], open, found) do
    open =
      Enum.filter(open, fn {_id, _body, _shapes, {_l, _t, right, _bottom}} -> right >= left end)

    found =
      Enum.reduce(open, found, fn {_, _, _, {_, top, _, bottom}} = other, found ->
        {_, _, _, {_, next_top, _, next_bottom}} = next
        if top <= next_bottom and bottom >= next_top, do: [{other, next} | found], else: found
      end)

    pairs(rest, [next | open], found)
  end

  defp worth?(world, a, b),
    do: active?(a, b) and (Body.moved?(a) or Body.moved?(b)) and world.meets.(a.layers, b.layers)

  defp active?(a, b), do: awake?(a) or awake?(b) or pushes?(a, b) or pushes?(b, a)

  defp awake?(body), do: Body.moved?(body) and not body.asleep

  defp pushes?(%Body{kind: :kinematic}, %Body{kind: :dynamic}), do: true
  defp pushes?(_a, _b), do: false

  defp held?(%Body{one_way: nil}, %Body{one_way: nil}, _contact), do: true

  defp held?(%Body{one_way: side}, _b, contact) when side != nil,
    do: from_side?(side, contact.normal, contact.separation)

  defp held?(_a, %Body{one_way: side}, contact),
    do: from_side?(side, scale(contact.normal, -1.0), contact.separation)

  defp from_side?({sx, sy}, {nx, ny}, separation),
    do: sx * nx + sy * ny > 0.7 and separation > -0.25

  defp scale({x, y}, s), do: {x * s, y * s}

  defp ordered(a, b, sa, sb), do: if(a.id <= b.id, do: {a, b, sa, sb}, else: {b, a, sb, sa})

  defp forced(%Body{kind: :dynamic, asleep: false} = body, {gx, gy}, dt) do
    {fx, fy} = body.force
    {vx, vy} = body.velocity
    linear = 1.0 / (1.0 + dt * body.damping)
    turning = 1.0 / (1.0 + dt * body.spin_damping)

    %{
      body
      | velocity:
          {(vx + dt * (gx * body.gravity_scale + fx * body.inverse_mass)) * linear,
           (vy + dt * (gy * body.gravity_scale + fy * body.inverse_mass)) * linear},
        spin: (body.spin + dt * body.inverse_inertia * body.torque) * turning
    }
  end

  defp forced(body, _gravity, _dt), do: body

  defp solve(world, velocities, inverse_dt) do
    arbiter_keys = world.arbiters |> Map.keys() |> Enum.sort()
    joint_keys = world.joints |> Map.keys() |> Enum.sort()

    {arbiters, velocities} =
      Enum.reduce(arbiter_keys, {world.arbiters, velocities}, fn key, {arbiters, velocities} ->
        {arbiter, velocities} =
          Arbiter.prepare(arbiters[key], world.bodies, velocities, inverse_dt, world.slop)

        {Map.put(arbiters, key, arbiter), velocities}
      end)

    {joints, velocities} =
      Enum.reduce(joint_keys, {world.joints, velocities}, fn key, {joints, velocities} ->
        {joint, velocities} = Joint.prepare(joints[key], world.bodies, velocities, inverse_dt)
        {Map.put(joints, key, joint), velocities}
      end)

    {arbiters, joints, velocities} =
      Enum.reduce(1..world.iterations, {arbiters, joints, velocities}, fn _pass,
                                                                          {arbiters, joints,
                                                                           velocities} ->
        {arbiters, velocities} =
          pass(arbiter_keys, arbiters, velocities, &Arbiter.apply_impulses(&1, world.bodies, &2))

        {joints, velocities} =
          pass(joint_keys, joints, velocities, &Joint.apply_impulse(&1, world.bodies, &2))

        {arbiters, joints, velocities}
      end)

    {arbiters, velocities} =
      pass(arbiter_keys, arbiters, velocities, &Arbiter.bounce(&1, world.bodies, &2))

    still = Map.new(world.bodies, fn {id, _body} -> {id, {{0.0, 0.0}, 0.0}} end)

    {arbiters, corrections} =
      Enum.reduce(1..world.iterations, {arbiters, still}, fn _pass, {arbiters, corrections} ->
        pass(arbiter_keys, arbiters, corrections, &Arbiter.separate(&1, world.bodies, &2))
      end)

    {%{world | arbiters: arbiters, joints: joints}, velocities, corrections}
  end

  defp pass(keys, items, velocities, fun) do
    Enum.reduce(keys, {items, velocities}, fn key, {items, velocities} ->
      {item, velocities} = fun.(items[key], velocities)
      {Map.put(items, key, item), velocities}
    end)
  end

  defp moved(%Body{kind: :static} = body, _velocity, _correction, _dt), do: body
  defp moved(%Body{kind: :dynamic, asleep: true} = body, _velocity, _correction, _dt), do: body

  defp moved(body, {{vx, vy} = velocity, spin}, {{cx, cy}, turn}, dt) do
    {x, y} = body.position

    %{
      body
      | velocity: velocity,
        spin: spin,
        position: {x + (vx + cx) * dt, y + (vy + cy) * dt},
        angle: body.angle + (spin + turn) * dt,
        force: {0.0, 0.0},
        torque: 0.0
    }
  end

  defp rest(world, dt) do
    bodies =
      Map.new(world.bodies, fn {id, body} ->
        still? = speed(body.velocity) < @sleep_speed and abs(body.spin) < @sleep_spin
        {id, %{body | rest: if(still? and body.kind == :dynamic, do: body.rest + dt, else: 0.0)}}
      end)

    islands = islands(world, bodies)

    bodies =
      Map.new(bodies, fn {id, body} ->
        sleepy =
          islands
          |> Map.get(id, [id])
          |> Enum.all?(&(bodies[&1].kind != :dynamic or bodies[&1].rest >= @sleep_after))

        cond do
          body.kind != :dynamic -> {id, body}
          sleepy -> {id, %{body | asleep: true, velocity: {0.0, 0.0}, spin: 0.0}}
          true -> {id, %{body | asleep: false}}
        end
      end)

    %{world | bodies: bodies}
  end

  defp islands(world, bodies) do
    links =
      Enum.map(Map.keys(world.arbiters), & &1) ++
        Enum.map(Map.values(world.joints), &{&1.a, &1.b})

    dynamic? = fn id -> match?(%Body{kind: :dynamic}, bodies[id]) end

    parents =
      links
      |> Enum.filter(fn {a, b} -> dynamic?.(a) and dynamic?.(b) end)
      |> Enum.reduce(%{}, fn {a, b}, parents -> union(parents, a, b) end)

    parents
    |> Map.keys()
    |> Enum.group_by(&root(parents, &1))
    |> Enum.flat_map(fn {_root, members} -> Enum.map(members, &{&1, members}) end)
    |> Map.new()
  end

  defp union(parents, a, b) do
    parents = parents |> Map.put_new(a, a) |> Map.put_new(b, b)
    ra = root(parents, a)
    rb = root(parents, b)
    if ra == rb, do: parents, else: Map.put(parents, max(ra, rb), min(ra, rb))
  end

  defp root(parents, id) do
    case Map.fetch!(parents, id) do
      ^id -> id
      parent -> root(parents, parent)
    end
  end

  defp speed({x, y}), do: :math.sqrt(x * x + y * y)
  defp add({a, b}, {c, d}), do: {a + c, b + d}
  defp sub({a, b}, {c, d}), do: {a - c, b - d}
end
