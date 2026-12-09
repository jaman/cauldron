defmodule Cauldron.Abilities.FollowsRoute do
  @moduledoc """
  Walking a route: a scene path, or a way found over the tiles to a target
  (`Cauldron2D.Route`), at a speed, again from its start when it loops.

      ability Cauldron.Abilities.FollowsRoute, path: :round, speed: 1.2, loop: true

  ## Settings

    * `:path` — a scene path's name to walk from the start. Default `nil`
    * `:to` — a target to find a way to over the tiles instead: a point, a scene point or
      a kind. Default `nil`
    * `:speed` — tiles a second. Default `2.0`
    * `:loop` — start the path again at its end. Default `false`

  A rule sends it elsewhere with `follow_path thing, :name, speed`.
  """

  @behaviour Cauldron.Ability

  alias Cauldron.Abilities
  alias Cauldron.Project.{Scenes, World}
  alias Cauldron2D.Route

  @impl true
  def settings,
    do: [{:path, :atom, nil}, {:to, :any, nil}, {:speed, :number, 2.0}, {:loop, :boolean, false}]

  @impl true
  def start(_thing, settings), do: settings |> Map.new() |> Map.merge(%{route: nil, points: nil})

  @doc "`world` with `thing` sent along `points` at `speed`."
  @spec send(World.t(), map(), [{number(), number()}], number()) :: World.t()
  def send(world, thing, points, speed) do
    World.update_thing(world, thing.id, fn current ->
      update_in(
        current,
        [:abilities, :follows_route],
        &%{&1 | route: points, points: points, speed: speed}
      )
    end)
  end

  @impl true
  def step(thing, %{route: nil} = state, _dt, world) do
    points =
      cond do
        state.path -> Scenes.path(world, state.path)
        state.to -> way(world, thing, state.to)
        true -> nil
      end

    {thing, %{state | route: points, points: points}}
  end

  def step(thing, %{route: []} = state, _dt, _world) do
    if state.loop and state.points not in [nil, []],
      do: {thing, %{state | route: state.points}},
      else: {thing, state}
  end

  def step(thing, state, dt, _world) do
    {at, route} = Route.advance(state.route, thing.at, state.speed * dt)
    heading = Route.heading(state.route, thing.at) || thing.heading
    {%{thing | at: at, heading: heading}, %{state | route: route}}
  end

  defp way(world, thing, to) do
    target = Abilities.target(world, thing, to)
    {columns, rows} = world.scene.__cauldron__(:size)

    passable? = fn {x, y} ->
      x >= 0 and y >= 0 and x < columns and y < rows and
        Scenes.tile_rule(world.scene, {x, y}) == nil
    end

    case target && Route.to(passable?, thing.at, target, size: {columns, rows}) do
      {:ok, points} -> points
      _none -> []
    end
  end
end
