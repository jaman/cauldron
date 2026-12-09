defmodule Cauldron.Abilities.Flashes do
  @moduledoc """
  Flashing: shown and hidden in turn, every so often, for a time or for good.

      ability Cauldron.Abilities.Flashes, every: 0.1, seconds: 1.0

  ## Settings

    * `:every` — seconds each half of a flash lasts. Default `0.1`
    * `:seconds` — how long it flashes before it is left shown; `nil` for ever.
      Default `nil`
  """

  @behaviour Cauldron.Ability

  @impl true
  def settings, do: [{:every, :number, 0.1}, {:seconds, :number, nil}]

  @impl true
  def start(_thing, settings), do: settings |> Map.new() |> Map.put(:t, 0.0)

  @impl true
  def step(thing, state, dt, _world) do
    t = state.t + dt

    visible =
      if state.seconds != nil and t >= state.seconds,
        do: true,
        else: rem(trunc(t / state.every), 2) == 0

    {%{thing | visible: visible}, %{state | t: t}}
  end
end
