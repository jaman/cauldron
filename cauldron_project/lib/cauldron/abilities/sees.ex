defmodule Cauldron.Abilities.Sees do
  @moduledoc """
  What a thing sees: the things of a kind within its range and field of view, with a
  clear line of sight over the scene's tiles (`Cauldron2D.Grid.Ray`) — a tile that blocks
  entering from any side blocks sight.

      ability Cauldron.Abilities.Sees, sees: Emberwick.Keeper, range: 5.0, view: 120

  ## Settings

    * `:sees` — the kind or family it looks for. Required
    * `:range` — tiles. Default `6.0`
    * `:view` — degrees of its field of view, centered on its heading; `360` all round.
      Default `120`

  It keeps the ids it sees in its state each tick. Palette entries: `sees?/3` (it sees a
  given thing, or any thing of a kind) and `seen/2`, a generator of the things it sees.
  """

  @behaviour Cauldron.Ability
  use Cauldron.Rules.Palette

  alias Cauldron.Project.{Scenes, World}
  alias Cauldron2D.Grid.Ray

  @impl true
  def settings, do: [{:sees, :kind, nil}, {:range, :number, 6.0}, {:view, :number, 120}]

  @impl true
  def start(_thing, settings), do: settings |> Map.new() |> Map.put(:seen, [])

  @impl true
  def step(thing, %{sees: nil} = state, _dt, _world), do: {thing, state}

  def step(thing, state, _dt, world) do
    seen =
      for other <- World.of_kind(world, state.sees),
          other.id != thing.id,
          in_view?(thing, other.at, state),
          clear?(world, thing.at, other.at),
          do: other.id

    {thing, %{state | seen: seen}}
  end

  @doc "Whether `thing` sees `other`: a thing, or any live thing of a kind."
  @palette :condition
  @spec sees?(World.t(), map(), map() | module()) :: boolean()
  def sees?(_world, thing, %{id: id}), do: id in seen_ids(thing)
  def sees?(world, thing, kind), do: Enum.any?(seen(world, thing), &World.member?(&1, kind))

  @doc "The live things `thing` sees: a generator, `keeper <- seen(wisp)`."
  @palette :generator
  @spec seen(World.t(), map()) :: [map()]
  def seen(world, thing),
    do: thing |> seen_ids() |> Enum.map(&World.thing(world, &1)) |> Enum.reject(&is_nil/1)

  defp seen_ids(thing), do: get_in(thing, [:abilities, :sees, :seen]) || []

  defp in_view?(thing, {tx, ty}, state) do
    {x, y} = thing.at
    {dx, dy} = {tx - x, ty - y}
    distance = :math.sqrt(dx * dx + dy * dy)

    distance <= state.range and
      (state.view >= 360 or
         abs(turn(Cauldron.Math.atan2(dy, dx) - thing.heading)) <=
           state.view * Cauldron.Math.pi() / 360)
  end

  defp turn(angle) do
    pi = Cauldron.Math.pi()

    angle
    |> Kernel.+(pi)
    |> :math.fmod(2 * pi)
    |> then(&if(&1 < 0, do: &1 + 2 * pi, else: &1))
    |> Kernel.-(pi)
  end

  defp clear?(world, from, to) do
    blocked? = fn tile ->
      case Scenes.tile_rule(world.scene, tile) do
        %{sides: sides} -> length(sides) == 4
        nil -> false
      end
    end

    Ray.clear?(from, to, blocked?)
  end
end
