defmodule Cauldron.Abilities.Carried do
  @moduledoc """
  Moving with the thing under it — a raft, a lift, a log on the stream — while its
  shapes touch that thing's solid shapes: each tick it moves as far as what carries it
  moved.

      ability Cauldron.Abilities.Carried, by: Emberwick.Raft

  ## Settings

    * `:by` — the kind or family that carries it; `nil` for any thing with a solid shape.
      Default `nil`
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Project.{Shapes, World}
  alias Cauldron2D.Overlap

  @impl true
  def settings, do: [{:by, :kind, nil}]

  @impl true
  def start(_thing, settings), do: %{by: settings[:by], carrier: nil, was: nil}

  @impl true
  def step(thing, state, _dt, world) do
    thing =
      case {state.carrier && World.thing(world, state.carrier), state.was} do
        {%{at: {cx, cy}}, {wx, wy}} -> %{thing | at: add(thing.at, {cx - wx, cy - wy})}
        _none -> thing
      end

    case carrier(world, thing, state.by) do
      nil -> {thing, %{state | carrier: nil, was: nil}}
      found -> {thing, %{state | carrier: found.id, was: found.at}}
    end
  end

  defp carrier(world, thing, by) do
    mine = Shapes.placed(world, thing)

    world
    |> World.things()
    |> Enum.filter(&(&1.id != thing.id and (by == nil or World.member?(&1, by))))
    |> Enum.find(fn other ->
      solids = Shapes.solids(world, other)
      Enum.any?(mine, fn a -> Enum.any?(solids, &Overlap.shapes?(a.shape, &1.shape)) end)
    end)
  end

  defp add({x, y}, {dx, dy}), do: {x + dx, y + dy}
end
