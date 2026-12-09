defmodule Cauldron.Project.Touches do
  @moduledoc """
  Finding which things touch, tick by tick: each pair of things with shapes on layers
  that meet, whose shapes overlap now and did not last tick, fires `touch_starts`, and
  each pair that stopped fires `touch_ends`. A pair is counted once for the things and
  once more for each pair of shapes where one is named. Solid shapes and sensors both
  touch.

  Candidates are found by sorting shapes into buckets two tiles across, so only
  neighbors are compared. Pairs fire in order of their ids. A pair that ends because
  one of its things was destroyed does not fire `touch_ends`: `destroyed` fired then.
  """

  alias Cauldron.Project.{Assets, Fire, Shapes, World}
  alias Cauldron2D.{Overlap, Shape}

  @doc "`world` with this tick's touches found and their triggers fired."
  @spec step(World.t()) :: World.t()
  def step(%World{scene: nil} = world), do: world

  def step(%World{} = world) do
    now = touching(world)
    before = world.touching
    world = %{world | touching: now}
    started = now |> MapSet.difference(before) |> Enum.sort_by(&order/1)
    ended = before |> MapSet.difference(now) |> Enum.sort_by(&order/1)
    world = Enum.reduce(started, world, &fire(&2, :touch_starts, &1))
    Enum.reduce(ended, world, &fire(&2, :touch_ends, &1))
  end

  @doc "The pairs touching in `world` now: `{a_id, b_id, nil}` for the things, `{a_id, b_id, {name_a, name_b}}` for named shapes, `a_id < b_id`."
  @spec touching(World.t()) :: MapSet.t()
  def touching(world) do
    size = Assets.tile(world.project) * 2

    entries =
      for thing <- World.things(world),
          placed <- Shapes.placed(world, thing),
          bounds = Shape.bounds(placed.shape),
          bounds != nil,
          do: {thing.id, placed, bounds}

    entries
    |> buckets(size)
    |> candidates()
    |> Enum.flat_map(fn {{id_a, placed_a, _}, {id_b, placed_b, _}} ->
      pair(world, id_a, placed_a, id_b, placed_b)
    end)
    |> MapSet.new()
  end

  defp buckets(entries, size) do
    Enum.reduce(entries, %{}, fn {_id, _placed, {left, top, right, bottom}} = entry, buckets ->
      for bx <- floor(left / size)..floor(right / size)//1,
          by <- floor(top / size)..floor(bottom / size)//1,
          reduce: buckets do
        acc -> Map.update(acc, {bx, by}, [entry], &[entry | &1])
      end
    end)
  end

  defp candidates(buckets) do
    for {_key, entries} <- buckets,
        {id_a, _, bounds_a} = a <- entries,
        {id_b, _, bounds_b} = b <- entries,
        id_a < id_b,
        meet?(bounds_a, bounds_b),
        uniq: true,
        do: {a, b}
  end

  defp meet?({l1, t1, r1, b1}, {l2, t2, r2, b2}), do: l1 < r2 and l2 < r1 and t1 < b2 and t2 < b1

  defp pair(world, id_a, placed_a, id_b, placed_b) do
    if Shapes.meet?(world, placed_a.layers, placed_b.layers) and
         Overlap.shapes?(placed_a.shape, placed_b.shape) do
      named =
        if placed_a.name || placed_b.name,
          do: [{id_a, id_b, {placed_a.name, placed_b.name}}],
          else: []

      [{id_a, id_b, nil} | named]
    else
      []
    end
  end

  defp order({a, b, names}), do: {a, b, names != nil, inspect(names)}

  defp fire(world, touch, {id_a, id_b, names}) do
    with %{} = a <- World.thing(world, id_a),
         %{} = b <- World.thing(world, id_b) do
      Fire.fire(world, {touch, a, b, names})
    else
      _gone -> world
    end
  end
end
