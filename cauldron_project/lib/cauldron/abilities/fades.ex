defmodule Cauldron.Abilities.Fades do
  @moduledoc """
  Fading: drawn in each of a run of named tints (`Cauldron.Project.Tints`) in turn over
  a time, then staying, going back, or being destroyed — a wisp thinning to nothing, an
  ember cooling.

      ability Cauldron.Abilities.Fades, steps: [:pale, :dim, :dark], seconds: 1.5, then: :destroy

  ## Settings

    * `:steps` — the tints, first to last; `nil` in the list is the thing's own colors.
      Default `[nil, :dim, :dark]`
    * `:seconds` — how long the run takes. Default `1.0`
    * `:then` — `:stay` on the last, `:back` (to and fro) or `:destroy`. Default `:stay`
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Project.Things

  @impl true
  def settings,
    do: [
      {:steps, {:list, :atom}, [nil, :dim, :dark]},
      {:seconds, :number, 1.0},
      {:then, {:choice, [:stay, :back, :destroy]}, :stay}
    ]

  @impl true
  def start(_thing, settings), do: settings |> Map.new() |> Map.merge(%{t: 0.0, gone: false})

  @impl true
  def step(thing, state, dt, _world) do
    t = state.t + dt / state.seconds
    count = length(state.steps)

    {share, gone} =
      case state.then do
        :back -> {1 - abs(1 - :math.fmod(t, 2.0)), false}
        :destroy -> {min(t, 1.0), t >= 1.0}
        :stay -> {min(t, 1.0), false}
      end

    index = min(count - 1, trunc(share * count))
    {%{thing | tint: Enum.at(state.steps, index)}, %{state | t: t, gone: gone}}
  end

  @impl true
  def act(world, thing, %{gone: true}), do: Things.destroy(world, thing)
  def act(world, _thing, _state), do: world
end
