defmodule Cauldron.Abilities.Shoots do
  @moduledoc """
  Firing volleys of a shot kind every so often, in a pattern
  (`Cauldron2D.Projectiles.Pattern`): aimed at a target, a fan along its heading, a
  ring, a spiral or rain. Each shot is made as a thing of the shot kind, heading the way
  the pattern sends it, so a shot kind with `MovesStraight` flies.

      ability Cauldron.Abilities.Shoots, shot: Emberwick.Spark, pattern: {:ring, 8}, every: 1.5

  ## Settings

    * `:shot` — the kind each shot is made as. Required
    * `:pattern` — `{:aimed, n, arc}`, `{:fan, n, arc}`, `{:ring, n}` or `{:rain, n}`.
      Default `{:aimed, 1, 0.0}`
    * `:at` — what an aimed volley aims at: a kind (its nearest thing), a point. Default `nil`
    * `:every` — seconds between volleys. Default `1.0`
    * `:spin` — radians a second a ring turns by, for a spiral. Default `0.0`
    * `:held` — an action its player holds to fire, in place of firing on its own. Default `nil`
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Abilities
  alias Cauldron.Project.Things
  alias Cauldron2D.Projectiles.Pattern

  @impl true
  def settings do
    [
      {:shot, :kind, nil},
      {:pattern, :any, {:aimed, 1, 0.0}},
      {:at, :any, nil},
      {:every, :number, 1.0},
      {:spin, :number, 0.0},
      {:held, :atom, nil}
    ]
  end

  @impl true
  def start(_thing, settings),
    do: settings |> Map.new() |> Map.merge(%{left: settings[:every], clock: 0.0, fire: false})

  @impl true
  def step(thing, state, dt, world) do
    clock = state.clock + dt
    left = state.left - dt
    wants? = state.held == nil or MapSet.member?(Abilities.input(world, thing).held, state.held)

    if left <= 0 and wants?,
      do: {thing, %{state | left: state.every + left, clock: clock, fire: true}},
      else: {thing, %{state | left: max(left, 0.0), clock: clock, fire: false}}
  end

  @impl true
  def act(world, thing, %{fire: true, shot: shot} = state) when shot != nil do
    target = Abilities.target(world, thing, state.at)

    shots =
      Pattern.fire(state.pattern, thing.at, target, 1.0,
        heading: thing.heading,
        phase: state.clock * state.spin
      )

    Enum.reduce(shots, world, fn %{x: x, y: y, vx: vx, vy: vy}, world ->
      {_shot, world} =
        Things.make(world, shot, %{
          at: {x, y},
          heading: Cauldron.Math.atan2(vy, vx),
          layer: thing.layer
        })

      world
    end)
  end

  def act(world, _thing, _state), do: world
end
