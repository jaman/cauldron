defmodule Cauldron.Abilities.MovesStraight do
  @moduledoc """
  Moving at a speed along a heading, with gravity if given, and what it does at a solid:
  stops, bounces, is destroyed, or passes through.

      ability Cauldron.Abilities.MovesStraight, speed: 6.0, on_solid: :destroy

  ## Settings

    * `:speed` — tiles a second. Default `4.0`
    * `:heading` — radians, `0` along `+x`; `nil` for the thing's own heading when made.
      Default `nil`
    * `:gravity` — tiles a second squared drawing it down. Default `0.0`
    * `:on_solid` — `:stop`, `:bounce`, `:destroy` or `:pass`. Default `:stop`
    * `:seconds` — destroyed after this long, `nil` for never. Default `nil`
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Project.{Movement, Things}

  @impl true
  def settings do
    [
      {:speed, :number, 4.0},
      {:heading, :number, nil},
      {:gravity, :number, 0.0},
      {:on_solid, {:choice, [:stop, :bounce, :destroy, :pass]}, :stop},
      {:seconds, :number, nil}
    ]
  end

  @impl true
  def start(thing, settings) do
    heading = settings[:heading] || thing.heading
    {sine, cosine} = Cauldron.Math.sin_cos(heading)
    speed = settings[:speed]

    %{
      velocity: {cosine * speed, sine * speed},
      gravity: settings[:gravity] / 1,
      on_solid: settings[:on_solid],
      left: settings[:seconds],
      gone: false
    }
  end

  @impl true
  def step(thing, state, dt, world) do
    {vx, vy} = state.velocity
    vy = vy + state.gravity * dt
    left = if state.left, do: state.left - dt

    {moved, blocked} =
      if state.on_solid == :pass,
        do: {%{thing | at: add(thing.at, {vx * dt, vy * dt})}, %{x: nil, y: nil}},
        else: Movement.move(world, thing, {vx * dt, vy * dt})

    {vx, vy} = after_hit({vx, vy}, blocked, state.on_solid)
    hit = blocked.x != nil or blocked.y != nil
    gone = (hit and state.on_solid == :destroy) or (left != nil and left <= 0)

    {%{
       moved
       | heading: if({vx, vy} == {0.0, 0.0}, do: moved.heading, else: Cauldron.Math.atan2(vy, vx))
     }, %{state | velocity: {vx, vy}, left: left, gone: gone}}
  end

  @impl true
  def act(world, thing, %{gone: true}), do: Things.destroy(world, thing)
  def act(world, _thing, _state), do: world

  defp after_hit({vx, vy}, %{x: x, y: y}, :bounce),
    do: {if(x, do: -vx, else: vx), if(y, do: -vy, else: vy)}

  defp after_hit({vx, vy}, %{x: x, y: y}, :stop),
    do: {if(x, do: 0.0, else: vx), if(y, do: 0.0, else: vy)}

  defp after_hit(velocity, _blocked, _on_solid), do: velocity

  defp add({x, y}, {dx, dy}), do: {x + dx, y + dy}
end
