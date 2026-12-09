defmodule Cauldron2D.PhysicsTest do
  use ExUnit.Case, async: true

  alias Cauldron2D.Physics

  defp run(world, steps),
    do: Enum.reduce(1..steps, world, fn _, world -> Physics.step(world, 1 / 60) end)

  defp floor_world,
    do:
      Physics.new()
      |> Physics.add(:floor, kind: :static, shapes: [{:box, 10.0, 0.5}], position: {0.0, 10.0})

  test "a box dropped on the floor comes to rest on it, flat, and sleeps" do
    world =
      floor_world()
      |> Physics.add(:crate, shapes: [{:box, 0.5, 0.5}], position: {0.0, 2.0}, angle: 0.3)
      |> run(300)

    crate = Physics.body(world, :crate)
    {_x, y} = crate.position
    assert_in_delta y, 9.0, 0.02
    assert_in_delta crate.angle, 0.0, 0.01
    assert crate.asleep
  end

  test "a ball meeting an equal ball head on with full restitution hands over its speed" do
    world =
      Physics.new(gravity: {0.0, 0.0})
      |> Physics.add(:a,
        shapes: [{:circle, {0.0, 0.0}, 0.5}],
        position: {0.0, 0.0},
        velocity: {5.0, 0.0},
        restitution: 1.0,
        friction: 0.0
      )
      |> Physics.add(:b,
        shapes: [{:circle, {0.0, 0.0}, 0.5}],
        position: {2.0, 0.0},
        restitution: 1.0,
        friction: 0.0
      )
      |> run(30)

    {va, _} = Physics.body(world, :a).velocity
    {vb, _} = Physics.body(world, :b).velocity
    assert_in_delta va, 0.0, 0.25
    assert_in_delta vb, 5.0, 0.25
  end

  test "a weight on a rope hangs no further than the rope's length" do
    world =
      Physics.new()
      |> Physics.add(:hook,
        kind: :static,
        shapes: [{:circle, {0.0, 0.0}, 0.1}],
        position: {0.0, 0.0}
      )
      |> Physics.add(:weight, shapes: [{:circle, {0.0, 0.0}, 0.25}], position: {1.0, 0.0})
      |> Physics.join(:rope, {:rope, :hook, :weight, {0.0, 0.0}, {1.0, 0.0}, 2.0})
      |> run(240)

    {x, y} = Physics.body(world, :weight).position
    assert_in_delta :math.sqrt(x * x + y * y), 2.0, 0.05
  end

  test "a pendulum on a hinge keeps its distance from the hinge" do
    world =
      Physics.new()
      |> Physics.add(:pivot,
        kind: :static,
        shapes: [{:circle, {0.0, 0.0}, 0.1}],
        position: {0.0, 0.0}
      )
      |> Physics.add(:bob, shapes: [{:box, 0.2, 0.2}], position: {1.5, 0.0})
      |> Physics.join(:hinge, {:rod, :pivot, :bob, {0.0, 0.0}, {1.5, 0.0}})
      |> run(120)

    {x, y} = Physics.body(world, :bob).position
    assert_in_delta :math.sqrt(x * x + y * y), 1.5, 0.05
  end

  test "a one-way platform holds a body landing on it and lets one rise through it" do
    platform = fn world ->
      Physics.add(world, :platform,
        kind: :static,
        shapes: [{:box, 2.0, 0.1}],
        position: {0.0, 5.0},
        one_way: {0.0, -1.0}
      )
    end

    landed =
      Physics.new()
      |> platform.()
      |> Physics.add(:ball, shapes: [{:circle, {0.0, 0.0}, 0.3}], position: {0.0, 3.0})
      |> run(120)

    {_x, y} = Physics.body(landed, :ball).position
    assert_in_delta y, 4.6, 0.03

    rising =
      Physics.new()
      |> platform.()
      |> Physics.add(:ball,
        shapes: [{:circle, {0.0, 0.0}, 0.3}],
        position: {0.0, 6.0},
        velocity: {0.0, -12.0}
      )
      |> run(30)

    {_x, y} = Physics.body(rising, :ball).position
    assert y < 4.6
  end

  test "two worlds stepped alike stay alike" do
    world =
      floor_world()
      |> Physics.add(:a, shapes: [{:box, 0.5, 0.3}], position: {0.2, 2.0}, angle: 0.4)
      |> Physics.add(:b, shapes: [{:circle, {0.0, 0.0}, 0.4}], position: {0.0, 0.0})

    assert run(world, 200) == run(world, 200)
  end

  defp wall_world,
    do:
      Physics.new(gravity: {0.0, 0.0})
      |> Physics.add(:wall, kind: :static, shapes: [{:box, 0.5, 0.5}], position: {9.5, 0.5})

  test "a ball pushed into a wall with no gravity stops against it and stays" do
    world =
      wall_world()
      |> Physics.add(:ball,
        shapes: [{:circle, {0.0, 0.0}, 0.4}],
        position: {6.5, 0.5},
        velocity: {12.0, 0.0}
      )
      |> run(240)

    ball = Physics.body(world, :ball)
    {x, _y} = ball.position
    {vx, _vy} = ball.velocity
    assert_in_delta x, 8.6, 0.02
    assert_in_delta vx, 0.0, 0.001
  end

  test "a ball faster than the wall is thick a step stops at the wall instead of passing it" do
    world =
      wall_world()
      |> Physics.add(:ball,
        shapes: [{:circle, {0.0, 0.0}, 0.2}],
        position: {4.0, 0.5},
        velocity: {150.0, 0.0}
      )
      |> run(30)

    {x, _y} = Physics.body(world, :ball).position
    assert_in_delta x, 8.8, 0.02
  end
end
