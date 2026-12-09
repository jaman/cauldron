defmodule Cauldron.Abilities.Sways do
  @moduledoc """
  Turning to and fro: its `:angle` swinging either side of where it started, as a
  lantern on its hook or a sign in the wind.

      ability Cauldron.Abilities.Sways, degrees: 8, seconds: 2.0

  ## Settings

    * `:degrees` — how far either side. Default `10`
    * `:seconds` — one swing there and back. Default `2.0`
    * `:ease` — the `Cauldron.Ease` curve of each half-swing. Default `:in_out_sine`
  """

  @behaviour Cauldron.Ability

  @impl true
  def settings,
    do: [{:degrees, :number, 10}, {:seconds, :number, 2.0}, {:ease, :atom, :in_out_sine}]

  @impl true
  def start(thing, settings), do: settings |> Map.new() |> Map.merge(%{t: 0.0, rest: thing.angle})

  @impl true
  def step(thing, state, dt, _world) do
    t = :math.fmod(state.t + dt, state.seconds)
    half = state.seconds / 2

    share =
      if t < half,
        do: Cauldron.Ease.apply(state.ease, t / half),
        else: 1 - Cauldron.Ease.apply(state.ease, (t - half) / half)

    {%{thing | angle: state.rest + state.degrees * (2 * share - 1)}, %{state | t: t}}
  end
end
