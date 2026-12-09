defmodule Cauldron.Project.Physics do
  @moduledoc """
  The rigid bodies of a scene's things with mass (`Cauldron.Abilities.HasMass`), kept as
  a `Cauldron2D.Physics` world in the world (`world.physics`) and stepped once a tick,
  after the abilities.

  The bodies:

    * each thing with mass: a dynamic body (kinematic with `kinematic: true`) of the solid
      shapes of the frame it showed when it was made, turning about its place
    * every solid tile within three tiles of a thing with mass: a static body; a tile
      solid on its top side only holds things landing on it, as a platform does, and so
      for the other sides
    * every other thing with solid shapes near one with mass: a kinematic body at its
      place, moved with it

  Bodies meet as their things' collision layers meet (`Cauldron.Project.Shapes.meet?/3`).
  After the step, each thing with mass takes its body's place and turn, and its ability's
  state its velocity, spin and whether it rests. The world is dropped when a scene ends
  or no thing has mass.
  """

  alias Cauldron.Project.{Assets, Scenes, Shapes, World}
  alias Cauldron2D.Physics, as: Bodies
  alias Cauldron2D.Shape.Fit

  @near 3
  @every_side [:top, :bottom, :left, :right]

  @doc "`world` with its things with mass moved `dt` seconds on."
  @spec step(World.t(), float()) :: World.t()
  def step(%World{} = world, dt) do
    case for(thing <- World.things(world), Map.has_key?(thing.abilities, :has_mass), do: thing) do
      [] ->
        %{world | physics: nil}

      massive ->
        bodies =
          (world.physics || new(world))
          |> with_massive(world, massive)
          |> with_others(world, massive, dt)
          |> with_tiles(world, massive)
          |> pushed(massive)
          |> Bodies.step(dt)

        Enum.reduce(massive, %{world | physics: bodies}, &placed(&2, &1, bodies))
    end
  end

  defp new(world) do
    declared = world.project.__cauldron__(:project).physics

    Bodies.new(
      gravity: declared.gravity,
      iterations: declared.iterations,
      meets: &Shapes.meet?(world, &1, &2)
    )
  end

  defp with_massive(bodies, world, massive) do
    kept = MapSet.new(massive, &{:thing, &1.id})

    bodies =
      bodies.bodies
      |> Map.keys()
      |> Enum.filter(&match?({:thing, _}, &1))
      |> Enum.reject(&MapSet.member?(kept, &1))
      |> Enum.reduce(bodies, &Bodies.remove(&2, &1))

    Enum.reduce(massive, bodies, fn thing, bodies ->
      id = {:thing, thing.id}
      state = thing.abilities.has_mass

      cond do
        Bodies.body(bodies, id) == nil ->
          Bodies.add(bodies, id, body_options(world, thing, state.settings))

        state.placed != thing.at ->
          Bodies.set(bodies, id, position: thing.at)

        true ->
          bodies
      end
    end)
  end

  defp body_options(world, thing, settings) do
    [
      kind: if(settings[:kinematic], do: :kinematic, else: :dynamic),
      shapes: shapes_of(world, thing),
      position: thing.at,
      angle: thing.angle,
      density: settings[:density],
      friction: settings[:friction],
      restitution: settings[:restitution],
      gravity_scale: settings[:gravity_scale],
      damping: settings[:damping],
      spin_damping: settings[:spin_damping],
      fixed_rotation: settings[:fixed_rotation],
      layers: Shapes.layers(thing)
    ]
  end

  defp with_others(bodies, world, massive, dt) do
    area = area(massive, @near + 1)

    World.things(world)
    |> Enum.reject(&Map.has_key?(&1.abilities, :has_mass))
    |> Enum.filter(&(inside?(&1.at, area) and Shapes.solids(world, &1) != []))
    |> Enum.reduce(bodies, fn thing, bodies ->
      id = {:other, thing.id}

      case Bodies.body(bodies, id) do
        nil ->
          Bodies.add(bodies, id,
            kind: :kinematic,
            shapes: shapes_of(world, thing),
            position: thing.at,
            angle: thing.angle,
            layers: Shapes.layers(thing)
          )

        body ->
          {x, y} = thing.at
          {bx, by} = body.position
          Bodies.set(bodies, id, position: thing.at, velocity: {(x - bx) / dt, (y - by) / dt})
      end
    end)
  end

  defp with_tiles(bodies, world, massive) do
    {left, top, right, bottom} = area(massive, @near)

    for x <- floor(left)..floor(right), y <- floor(top)..floor(bottom), reduce: bodies do
      bodies ->
        id = {:tile, x, y}

        case Bodies.body(bodies, id) == nil && Scenes.tile_rule(world.scene, {x, y}) do
          rule when is_map(rule) -> tile_bodies(bodies, world, id, {x, y}, rule)
          _known_or_open -> bodies
        end
    end
  end

  defp tile_bodies(bodies, _world, id, at, %{shapes: [], sides: sides}) do
    Bodies.add(bodies, id,
      kind: :static,
      shapes: [{:polygon, [{0.0, 0.0}, {1.0, 0.0}, {1.0, 1.0}, {0.0, 1.0}]}],
      position: at,
      one_way: one_way(sides),
      layers: []
    )
  end

  defp tile_bodies(bodies, world, id, at, %{shapes: shapes}) do
    tile = Assets.tile(world.project)

    shapes
    |> Enum.with_index()
    |> Enum.reduce(bodies, fn {{shape, side}, index}, bodies ->
      Bodies.add(bodies, Tuple.insert_at(id, tuple_size(id), index),
        kind: :static,
        shapes: converted(shape.form, {0, 0}, tile),
        position: at,
        one_way: side && one_way([side]),
        layers: []
      )
    end)
    |> Bodies.add(id, kind: :static, shapes: [])
  end

  defp one_way(sides) do
    case sides -- @every_side do
      [] when length(sides) == 4 -> nil
      _partial -> sides |> Enum.map(&side/1) |> hd()
    end
  end

  defp side(:top), do: {0.0, -1.0}
  defp side(:bottom), do: {0.0, 1.0}
  defp side(:left), do: {-1.0, 0.0}
  defp side(:right), do: {1.0, 0.0}

  defp pushed(bodies, massive) do
    Enum.reduce(massive, bodies, fn thing, bodies ->
      id = {:thing, thing.id}
      state = thing.abilities.has_mass
      bodies = Enum.reduce(state.pushes, bodies, &Bodies.impulse(&2, id, &1))

      case state.spins do
        [] -> bodies
        spins -> Bodies.set(bodies, id, spin: Bodies.body(bodies, id).spin + Enum.sum(spins))
      end
    end)
  end

  defp placed(world, thing, bodies) do
    body = Bodies.body(bodies, {:thing, thing.id})

    World.update_thing(world, thing.id, fn current ->
      state = %{
        current.abilities.has_mass
        | velocity: body.velocity,
          spin: body.spin,
          asleep: body.asleep,
          pushes: [],
          spins: [],
          placed: body.position
      }

      %{
        current
        | at: body.position,
          angle: body.angle,
          abilities: Map.put(current.abilities, :has_mass, state)
      }
    end)
  end

  defp shapes_of(world, thing) do
    tile = Assets.tile(world.project)

    case Shapes.frame(world, thing) do
      nil ->
        [{:circle, {0.0, 0.0}, 0.4}]

      frame ->
        origin = Map.get(frame, :origin, {0, 0})
        solids = for %{role: :solid, form: form} <- Map.get(frame, :shapes, []), do: form
        solids |> Enum.flat_map(&converted(&1, origin, tile)) |> or_round()
    end
  end

  defp or_round([]), do: [{:circle, {0.0, 0.0}, 0.4}]
  defp or_round(shapes), do: shapes

  defp converted({:rectangle, w, h}, origin, tile),
    do: [{:polygon, Enum.map([{0, 0}, {w, 0}, {w, h}, {0, h}], &local(&1, origin, tile))}]

  defp converted({:circle, center, r}, origin, tile),
    do: [{:circle, local(center, origin, tile), r / tile}]

  defp converted({:polygon, _corners, parts}, origin, tile),
    do: Enum.map(parts, &{:polygon, Enum.map(&1, fn point -> local(point, origin, tile) end)})

  defp converted({:capsule, a, b, r}, origin, tile) do
    {ax, ay} = local(a, origin, tile)
    {bx, by} = local(b, origin, tile)
    radius = r / tile
    length = :math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
    ends = [{:circle, {ax, ay}, radius}, {:circle, {bx, by}, radius}]

    if length < 1.0e-9 do
      ends
    else
      {nx, ny} = {-(by - ay) / length * radius, (bx - ax) / length * radius}

      [
        {:polygon,
         [{ax + nx, ay + ny}, {bx + nx, by + ny}, {bx - nx, by - ny}, {ax - nx, ay - ny}]}
        | ends
      ]
    end
  end

  defp converted({:mask, mask}, origin, tile) do
    case Fit.box(mask) do
      {:ok, form} -> converted(form, origin, tile)
      _none -> []
    end
  end

  defp local({x, y}, {ox, oy}, tile), do: {(x - ox) / tile, (y - oy) / tile}

  defp area(massive, margin) do
    massive
    |> Enum.map(& &1.at)
    |> Enum.reduce(nil, fn
      {x, y}, nil -> {x, y, x, y}
      {x, y}, {l, t, r, b} -> {min(l, x), min(t, y), max(r, x), max(b, y)}
    end)
    |> then(fn {l, t, r, b} -> {l - margin, t - margin, r + margin, b + margin} end)
  end

  defp inside?({x, y}, {l, t, r, b}), do: x >= l and x <= r and y >= t and y <= b
end
