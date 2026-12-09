defmodule Cauldron.Abilities.Wraps do
  @moduledoc """
  Leaving one edge of the scene and coming in at the other.

      ability Cauldron.Abilities.Wraps

  ## Settings

    * `:axes` — `:both`, `:x` or `:y`. Default `:both`
  """

  @behaviour Cauldron.Ability

  @impl true
  def settings, do: [{:axes, {:choice, [:both, :x, :y]}, :both}]

  @impl true
  def start(_thing, settings), do: Map.new(settings)

  @impl true
  def step(thing, state, _dt, world) do
    {columns, rows} = world.scene.__cauldron__(:size) || {0, 0}
    {x, y} = thing.at
    x = if state.axes in [:both, :x] and columns > 0, do: wrap(x, columns), else: x
    y = if state.axes in [:both, :y] and rows > 0, do: wrap(y, rows), else: y
    {%{thing | at: {x, y}}, state}
  end

  defp wrap(value, size) when value < 0, do: value + size
  defp wrap(value, size) when value >= size, do: value - size
  defp wrap(value, _size), do: value
end
