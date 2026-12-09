defmodule Cauldron.Abilities.Steers do
  @moduledoc """
  Moving freely after Reynolds' steering behaviors (`Cauldron2D.Steering`): seeking,
  arriving at, fleeing, pursuing or wandering, its velocity turned toward the one it
  wants no faster than its force allows, stopped by what it may not enter.

      ability Cauldron.Abilities.Steers, mode: :seek, toward: Emberwick.Hearth, speed: 1.2

  ## Settings

    * `:mode` — `:seek`, `:arrive`, `:flee`, `:pursue` or `:wander`. Default `:seek`
    * `:toward` — what it seeks, arrives at, flees or pursues: a kind (its nearest
      thing), a scene point or zone, or a point. Default `nil`
    * `:speed` — tiles a second it wants. Default `2.0`
    * `:force` — how hard it turns, tiles a second squared. Default `8.0`
    * `:slowing` — for `:arrive`, the distance it starts slowing at. Default `2.0`
    * `:jitter` — for `:wander`, how much its way changes, radians a second. Default `2.0`
    * `:away` — a kind it keeps away from within `:reach` tiles, as well. Default `nil`
    * `:reach` — Default `2.0`

  A wandering thing draws its turns from the world's tick and its id, so it wanders the
  same way on every machine.
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Abilities
  alias Cauldron.Project.{Movement, World}
  alias Cauldron2D.Steering

  @impl true
  def settings do
    [
      {:mode, {:choice, [:seek, :arrive, :flee, :pursue, :wander]}, :seek},
      {:toward, :any, nil},
      {:speed, :number, 2.0},
      {:force, :number, 8.0},
      {:slowing, :number, 2.0},
      {:jitter, :number, 2.0},
      {:away, :kind, nil},
      {:reach, :number, 2.0}
    ]
  end

  @impl true
  def start(thing, settings),
    do: settings |> Map.new() |> Map.merge(%{vx: 0.0, vy: 0.0, angle: thing.heading})

  @impl true
  def step(thing, state, dt, world) do
    {x, y} = thing.at
    agent = %{x: x, y: y, vx: state.vx, vy: state.vy}
    {wanted, state} = wanted(world, thing, agent, state, dt)
    wanted = avoid(world, thing, agent, wanted, state)
    agent = Steering.steer(agent, wanted, state.force, dt)
    {moved, blocked} = Movement.move(world, thing, {agent.vx * dt, agent.vy * dt})
    vx = if blocked.x, do: 0.0, else: agent.vx
    vy = if blocked.y, do: 0.0, else: agent.vy
    heading = if vx == 0.0 and vy == 0.0, do: thing.heading, else: Cauldron.Math.atan2(vy, vx)
    {%{moved | heading: heading}, %{state | vx: vx, vy: vy}}
  end

  defp wanted(world, thing, _agent, %{mode: :wander} = state, dt) do
    seed = :erlang.phash2({world.tick, thing.id})

    {wanted, angle, _rng} =
      Steering.wander(state.angle, state.speed, state.jitter * dt, Cauldron.Rng.new(seed))

    {wanted, %{state | angle: angle}}
  end

  defp wanted(world, thing, agent, state, _dt) do
    case Abilities.target(world, thing, state.toward) do
      nil -> {{0.0, 0.0}, state}
      point -> {behave(state.mode, agent, point, state), state}
    end
  end

  defp behave(:seek, agent, point, state), do: Steering.seek(agent, point, state.speed)

  defp behave(:arrive, agent, point, state),
    do: Steering.arrive(agent, point, state.speed, state.slowing)

  defp behave(:flee, agent, point, state), do: Steering.flee(agent, point, state.speed)
  defp behave(:pursue, agent, point, state), do: Steering.seek(agent, point, state.speed)

  defp avoid(_world, _thing, _agent, wanted, %{away: nil}), do: wanted

  defp avoid(world, thing, agent, wanted, state) do
    near = for other <- World.of_kind(world, state.away), other.id != thing.id, do: other.at

    Steering.blend([
      {wanted, 1.0},
      {Steering.separation(agent, near, state.reach, state.speed), 1.5}
    ])
  end
end
