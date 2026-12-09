defmodule Cauldron.Abilities.GridStep do
  @moduledoc """
  Moving one cell at a time, eased between cells, when a rule says `step thing,
  :left` or a held action does; a cell whose tile blocks entering is not stepped into.

      ability Cauldron.Abilities.GridStep, seconds: 0.15, held: true

  ## Settings

    * `:seconds` — how long a step takes. Default `0.15`
    * `:ease` — the `Cauldron.Ease` curve between cells. Default `:out_quad`
    * `:held` — `true` to step while the thing's player holds a direction's action.
      Default `false`
    * `:actions` — the actions for each way, `[up: :up, down: :down, left: :left, right: :right]`

  Its palette entry `stepping?/2` tells a rule whether the thing is between cells.
  """

  @behaviour Cauldron.Ability
  use Cauldron.Rules.Palette

  alias Cauldron.Abilities
  alias Cauldron.Project.{Scenes, World}

  @ways %{up: {0, -1}, down: {0, 1}, left: {-1, 0}, right: {1, 0}}

  @impl true
  def settings,
    do: [
      {:seconds, :number, 0.15},
      {:ease, :atom, :out_quad},
      {:held, :boolean, false},
      {:actions, :any, [up: :up, down: :down, left: :left, right: :right]}
    ]

  @impl true
  def start(_thing, settings),
    do: settings |> Map.new() |> Map.merge(%{from: nil, to: nil, t: 0.0, queued: nil})

  @doc "`world` with `thing` told to step one cell `direction` (`:up`, `:down`, `:left`, `:right`) when it is between none."
  @spec order(World.t(), map(), atom()) :: World.t()
  def order(world, thing, direction) do
    World.update_thing(world, thing.id, &put_in(&1, [:abilities, :grid_step, :queued], direction))
  end

  @impl true
  def step(thing, %{to: nil} = state, _dt, world) do
    direction = state.queued || held_direction(world, thing, state)

    case direction && Map.get(@ways, direction) do
      nil ->
        {thing, %{state | queued: nil}}

      {dx, dy} ->
        {x, y} = thing.at
        target = {x + dx, y + dy}
        blocked? = Scenes.tile_rule(world.scene, {floor(x + dx), floor(y + dy)}) != nil

        if blocked?,
          do: {thing, %{state | queued: nil}},
          else:
            {%{thing | heading: Cauldron.Math.atan2(dy, dx)},
             %{state | from: thing.at, to: target, t: 0.0, queued: nil}}
    end
  end

  def step(thing, state, dt, _world) do
    t = min(1.0, state.t + dt / state.seconds)
    share = Cauldron.Ease.apply(state.ease, t)
    {fx, fy} = state.from
    {tx, ty} = state.to
    at = {fx + (tx - fx) * share, fy + (ty - fy) * share}

    if t >= 1.0,
      do: {%{thing | at: state.to}, %{state | from: nil, to: nil, t: 0.0}},
      else: {%{thing | at: at}, %{state | t: t}}
  end

  @doc "Whether `thing` is between cells."
  @palette :condition
  @spec stepping?(World.t(), map()) :: boolean()
  def stepping?(_world, thing), do: get_in(thing, [:abilities, :grid_step, :to]) != nil

  defp held_direction(_world, _thing, %{held: false}), do: nil

  defp held_direction(world, thing, state) do
    held = Abilities.input(world, thing).held

    Enum.find_value(state.actions, fn {way, action} ->
      if MapSet.member?(held, action), do: way
    end)
  end
end
