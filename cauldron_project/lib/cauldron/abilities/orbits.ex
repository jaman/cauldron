defmodule Cauldron.Abilities.Orbits do
  @moduledoc """
  Circling a point, a scene point or a thing, at a radius, once every so many seconds.

      ability Cauldron.Abilities.Orbits, around: Emberwick.Hearth, radius: 1.5, seconds: 4.0

  ## Settings

    * `:around` — a point, a scene point, or a kind (its nearest thing); `nil` for where
      the thing was made. Default `nil`
    * `:radius` — tiles. Default `1.0`
    * `:seconds` — one way round; negative goes the other way. Default `3.0`
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Abilities

  @impl true
  def settings, do: [{:around, :any, nil}, {:radius, :number, 1.0}, {:seconds, :number, 3.0}]

  @impl true
  def start(thing, settings),
    do: settings |> Map.new() |> Map.merge(%{angle: 0.0, home: thing.at})

  @impl true
  def step(thing, state, dt, world) do
    {cx, cy} = Abilities.target(world, thing, state.around) || state.home
    angle = state.angle + 2 * Cauldron.Math.pi() * dt / state.seconds
    {sine, cosine} = Cauldron.Math.sin_cos(angle)

    {%{
       thing
       | at: {cx + cosine * state.radius, cy + sine * state.radius},
         heading: angle + Cauldron.Math.pi() / 2
     }, %{state | angle: angle}}
  end
end
