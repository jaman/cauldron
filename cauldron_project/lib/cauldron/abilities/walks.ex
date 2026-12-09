defmodule Cauldron.Abilities.Walks do
  @moduledoc """
  Walking from held actions, in four or eight directions, as fast as a stick is pushed,
  sliding along what stops it (`Cauldron.Project.Movement`).

      ability Cauldron.Abilities.Walks, speed: 4.0

  ## Settings

    * `:speed` — tiles a second, `0` to `20`. Default `4.0`
    * `:stride` — tiles one cycle of the walking animation covers, `0` to `8`: the
      animation then plays as fast as the thing covers ground, so its feet keep pace and
      it stops stepping when a wall stops it. Default `0.0`, the animation's own speed
    * `:directions` — `4` or `8`. Default `8`; with `4`, the direction pressed last wins
    * `:actions` — the actions for each way, `[up: :up, down: :down, left: :left, right: :right]`
    * `:walking`, `:standing` — animations it plays while it moves and while it stands
      still, when its look has them. Default `:walk` and `:stand`
    * `:eye` — `true` to walk relative to the player's eye in first person and mode 7,
      as every client sends it: up walks where the player looks, down away, left and
      right sidestep. Default `true`

  It turns the thing's `:heading` the way it walks, which chooses an art's pose; walking
  by the eye where the player looks, it turns the thing to face where the player looks,
  standing or walking.
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Abilities
  alias Cauldron.Project.{Movement, Shapes}
  alias Cauldron2D.Walk

  @impl true
  def settings do
    [
      {:speed, {:number, 0.0, 20.0}, 4.0},
      {:stride, {:number, 0.0, 8.0}, 0.0},
      {:directions, {:choice, [4, 8]}, 8},
      {:actions, :any, [up: :up, down: :down, left: :left, right: :right]},
      {:walking, :atom, :walk},
      {:standing, :atom, :stand},
      {:eye, :boolean, true}
    ]
  end

  @impl true
  def start(_thing, settings) do
    settings
    |> Map.new()
    |> Map.merge(%{moving: false, last: nil})
  end

  @impl true
  def step(thing, state, dt, world) do
    input = Abilities.input(world, thing)
    ways = Map.new(state.actions, fn {way, action} -> {action, step_of(way)} end)
    held = MapSet.filter(input.held, &Map.has_key?(ways, &1))
    last = newest(state, held)
    held = if state.directions == 4 and last, do: MapSet.new([last]), else: held
    {dx, dy} = Walk.direction(held, ways)

    if {dx, dy} == {0, 0} do
      {world |> animate(thing, state.standing) |> paced(nil, state, dt) |> looked(state, input),
       %{state | moving: false, last: last}}
    else
      {dx, dy} =
        if state.eye and input.heading,
          do: Walk.relative({dx, dy}, input.heading),
          else: {dx / 1, dy / 1}

      length = :math.sqrt(dx * dx + dy * dy)
      push = Walk.strength(%{held: held, strength: input.strength}, ways)
      reach = state.speed * push * dt
      {moved, _blocked} = Movement.move(world, thing, {dx / length * reach, dy / length * reach})
      moved = %{moved | heading: Cauldron.Math.atan2(dy, dx)}

      {world
       |> animate(moved, state.walking)
       |> paced({world, thing.at}, state, dt)
       |> looked(state, input), %{state | moving: true, last: last}}
    end
  end

  defp paced(thing, {world, from}, %{stride: stride, walking: walking}, dt) when stride > 0 do
    case Shapes.look_art(world, thing) do
      %{animations: %{^walking => animation}} ->
        {x0, y0} = from
        {x1, y1} = thing.at
        covered = :math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0))
        cycle = Cauldron2D.Art.length_ms(animation) / 1000
        Map.put(thing, :animation_rate, covered / dt / stride * cycle)

      _other ->
        thing
    end
  end

  defp paced(thing, _walked, _state, _dt), do: Map.put(thing, :animation_rate, 1.0)

  defp looked(thing, %{eye: true}, %{looking: true, heading: heading}) when is_number(heading),
    do: %{thing | heading: heading / 1}

  defp looked(thing, _state, _input), do: thing

  defp step_of(:up), do: {0, -1}
  defp step_of(:down), do: {0, 1}
  defp step_of(:left), do: {-1, 0}
  defp step_of(:right), do: {1, 0}

  defp newest(%{last: last}, held) do
    cond do
      MapSet.size(held) == 0 -> nil
      last != nil and MapSet.size(held) == 1 -> held |> MapSet.to_list() |> hd()
      last in held -> pressed_after(held, last)
      true -> held |> MapSet.to_list() |> hd()
    end
  end

  defp pressed_after(held, last) do
    case held |> MapSet.delete(last) |> MapSet.to_list() do
      [] -> last
      [other | _] -> other
    end
  end

  defp animate(_world, thing, nil), do: thing
  defp animate(_world, %{animation: animation} = thing, animation), do: thing

  defp animate(world, thing, animation) do
    case Shapes.look_art(world, thing) do
      %{animations: %{^animation => _}} ->
        %{thing | animation: animation, frame: 0, since: 0.0, playing: true}

      _other ->
        thing
    end
  end
end
