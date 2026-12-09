defmodule Cauldron.Abilities.Thinks do
  @moduledoc """
  A computer player's thing: a brain chooses the actions its player holds, at a skill
  and a cadence, so a robot plays through the same abilities and rules a person does.

      ability Cauldron.Abilities.Thinks, brain: Emberwick.Brain, skill: 0.6

  A brain is a module with `think(world, thing, skill) :: [action]`, the actions to hold
  until it thinks again. A thing that belongs to no robot player thinks for nobody.

  ## Settings

    * `:brain` — the brain module. Required
    * `:skill` — `0.0..1.0`, passed to the brain; a less skilled brain thinks less often.
      Default `0.5`
    * `:every` — seconds between thoughts at full skill. Default `0.2`
  """

  @behaviour Cauldron.Ability

  @impl true
  def settings, do: [{:brain, :atom, nil}, {:skill, :number, 0.5}, {:every, :number, 0.2}]

  @impl true
  def start(_thing, settings), do: settings |> Map.new() |> Map.merge(%{left: 0.0, held: []})

  @impl true
  def step(thing, state, dt, world) do
    left = state.left - dt

    if left <= 0 and state.brain != nil do
      held = state.brain.think(world, thing, state.skill)
      {thing, %{state | left: state.every / max(state.skill, 0.1), held: held}}
    else
      {thing, %{state | left: left}}
    end
  end

  @impl true
  def act(world, %{player: player_id}, state) when player_id != nil do
    case Map.fetch(world.players, player_id) do
      {:ok, %{robot: robot} = player} when robot != nil ->
        %{
          world
          | players: Map.put(world.players, player_id, %{player | held: MapSet.new(state.held)})
        }

      _human ->
        world
    end
  end

  def act(world, _thing, _state), do: world
end
