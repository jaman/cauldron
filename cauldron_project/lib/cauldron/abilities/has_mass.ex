defmodule Cauldron.Abilities.HasMass do
  @moduledoc """
  A thing that moves as a rigid body: it falls under the project's gravity (`physics
  gravity: {x, y}`), is pushed and pushes back, bounces, rubs, turns, rests and
  stacks, against the scene's solid tiles, other solid things and other things with mass
  (`Cauldron.Project.Physics`, through `Cauldron2D.Physics`).

      ability Cauldron.Abilities.HasMass, density: 2.0, restitution: 0.3

  Its body is the solid shapes of the frame it shows when it is made (a circle of 0.4
  tiles when it has none). A rule that moves it (`set crate, at: {4.0, 2.0}`) puts the
  body there.

  ## Settings

    * `:density` — mass per square tile. Default `1.0`
    * `:friction` — default `0.4`
    * `:restitution` — how much of its speed it keeps in a bounce, 0 to 1. Default `0.0`
    * `:gravity_scale` — how much of the project's gravity pulls it. Default `1.0`
    * `:damping` and `:spin_damping` — the share of its speed and its turning lost a
      second. Default `0.0`
    * `:fixed_rotation` — `true` for a body that never turns. Default `false`
    * `:kinematic` — `true` for a body moved only by its own velocity and by rules,
      pushing others without being pushed. Default `false`

  Rules push it with `push crate, {0.0, -8.0}` (an impulse, tiles a second for each unit
  of mass), turn it with `spin crate, 3.0`, and read `velocity_of(crate)` and
  `resting?(crate)`.
  """

  @behaviour Cauldron.Ability
  use Cauldron.Rules.Palette

  alias Cauldron.Project.World

  @impl true
  def settings do
    [
      {:density, :number, 1.0},
      {:friction, :number, 0.4},
      {:restitution, :number, 0.0},
      {:gravity_scale, :number, 1.0},
      {:damping, :number, 0.0},
      {:spin_damping, :number, 0.0},
      {:fixed_rotation, :boolean, false},
      {:kinematic, :boolean, false}
    ]
  end

  @impl true
  def start(_thing, settings),
    do: %{
      settings: settings,
      velocity: {0.0, 0.0},
      spin: 0.0,
      asleep: false,
      pushes: [],
      spins: [],
      placed: nil
    }

  @impl true
  def step(thing, state, _dt, _world), do: {thing, state}

  @doc "Pushes `thing` by `impulse`, `{x, y}`: its velocity changes by the impulse over its mass."
  @palette :action
  @spec push(World.t(), map(), {number(), number()}) :: World.t()
  def push(world, thing, {x, y}), do: queue(world, thing, :pushes, {x / 1, y / 1})

  @doc "Turns `thing` faster by `amount` radians a second."
  @palette :action
  @spec spin(World.t(), map(), number()) :: World.t()
  def spin(world, thing, amount), do: queue(world, thing, :spins, amount / 1)

  @doc "`thing`'s velocity, `{x, y}` tiles a second; `{0.0, 0.0}` for a thing without mass."
  @palette :value
  @spec velocity_of(World.t(), map()) :: {float(), float()}
  def velocity_of(_world, thing),
    do: get_in(thing, [:abilities, :has_mass, :velocity]) || {0.0, 0.0}

  @doc "Whether `thing` has come to rest."
  @palette :condition
  @spec resting?(World.t(), map()) :: boolean()
  def resting?(_world, thing), do: get_in(thing, [:abilities, :has_mass, :asleep]) == true

  defp queue(world, thing, key, value) do
    world =
      World.update_thing(world, thing.id, fn current ->
        case get_in(current, [:abilities, :has_mass]) do
          nil ->
            current

          state ->
            put_in(current, [:abilities, :has_mass], Map.update!(state, key, &(&1 ++ [value])))
        end
      end)

    %{world | result: nil}
  end
end
