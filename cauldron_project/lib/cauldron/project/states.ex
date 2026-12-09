defmodule Cauldron.Project.States do
  @moduledoc """
  Kinds' state graphs at run time (`Cauldron.Kind`'s `state`): entering the first
  state, stepping the time in a state, taking transitions, and the lines run on
  entering and leaving. A state with an animation plays it on entering.

      world = Cauldron.Project.States.step(world, dt)
  """

  alias Cauldron.Project.{Things, World}

  @doc "`world` with `thing` in the first state of `graph`, its entering lines run."
  @spec enter_first(World.t(), map(), map()) :: World.t()
  def enter_first(world, thing, graph), do: enter(world, thing, graph.first, graph)

  @doc "`world` with `thing` gone to `state`: the old state's leaving lines, then the new one's entering lines. A `nil` state destroys it."
  @spec go(World.t(), map(), atom() | nil) :: World.t()
  def go(world, thing, nil), do: Things.destroy(world, thing)

  def go(world, thing, state) do
    graph = thing.kind.__cauldron__(:kind).states
    world = leave(world, World.reread(world, thing), graph)

    case World.thing(world, thing.id) do
      nil -> world
      current -> enter(world, current, state, graph)
    end
  end

  @doc "`world` after every thing with a state graph has spent `dt` more seconds in its state and taken the first transition that holds, or its time limit's."
  @spec step(World.t(), float()) :: World.t()
  def step(world, dt) do
    world
    |> World.things()
    |> Enum.filter(&(&1.kind != nil and &1.state != nil))
    |> Enum.reduce(world, fn thing, world ->
      case World.thing(world, thing.id) do
        nil -> world
        current -> advance(world, current, dt)
      end
    end)
  end

  defp advance(world, thing, dt) do
    graph = thing.kind.__cauldron__(:kind).states
    state = Map.fetch!(graph.states, thing.state)
    since = thing.state_since + dt
    world = World.update_thing(world, thing.id, &%{&1 | state_since: since})
    thing = World.thing(world, thing.id)

    if state.seconds != nil and since >= state.seconds do
      go(world, thing, state.next)
    else
      transition(world, thing, state.transitions)
    end
  end

  defp transition(world, _thing, []), do: world

  defp transition(world, thing, [{target, index} | rest]) do
    {holds, world} =
      thing.kind.__cauldron_value__(index, world, %{self: World.reread(world, thing)})

    if holds == true, do: go(world, thing, target), else: transition(world, thing, rest)
  end

  defp enter(world, thing, name, graph) do
    state =
      Map.get(graph.states, name) ||
        raise ArgumentError, "#{inspect(thing.kind)} has no state #{inspect(name)}"

    world =
      World.update_thing(world, thing.id, fn current ->
        current = %{current | state: name, state_since: 0.0}

        if state.animation,
          do: %{current | animation: state.animation, frame: 0, since: 0.0, playing: true},
          else: current
      end)

    lines(world, thing, state.entering)
  end

  defp leave(world, %{state: nil}, _graph), do: world

  defp leave(world, thing, graph) do
    case Map.fetch(graph.states, thing.state) do
      {:ok, state} -> lines(world, thing, state.leaving)
      :error -> world
    end
  end

  defp lines(world, _thing, nil), do: world

  defp lines(world, thing, index) do
    case World.thing(world, thing.id) do
      nil ->
        world

      current ->
        {world, _matched} = thing.kind.__cauldron_rule__(index, world, %{self: current})
        world
    end
  end
end
