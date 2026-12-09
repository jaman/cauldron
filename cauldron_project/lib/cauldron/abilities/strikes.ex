defmodule Cauldron.Abilities.Strikes do
  @moduledoc """
  A strike's timing as frame data (`Cauldron.Moves`): when its player presses the
  action it winds up, is active, then recovers, and while active it reaches a box ahead
  of it the way it faces, hitting each thing of the target kind once a strike.

      ability Cauldron.Abilities.Strikes, action: :use, hits: Emberwick.Brambling, reach: 1.0

  ## Settings

    * `:action` — the action that starts a strike. Default `:use`
    * `:windup`, `:active`, `:recover` — seconds. Defaults `0.08`, `0.12`, `0.2`
    * `:hits` — the kind or family it hits. Default `nil`
    * `:reach` — tiles ahead the box reaches. Default `1.0`
    * `:width` — tiles across the box is. Default `0.8`

  A hit raises `signal(:struck)`, with the things it struck in `thing.abilities.strikes.struck`
  for that tick. Palette entries: `striking?/2` (it is mid-strike) and `struck?/3` (it
  struck a given thing this strike).
  """

  @behaviour Cauldron.Ability
  use Cauldron.Rules.Palette

  alias Cauldron.Abilities
  alias Cauldron.Project.World

  @impl true
  def settings do
    [
      {:action, :atom, :use},
      {:windup, :number, 0.08},
      {:active, :number, 0.12},
      {:recover, :number, 0.2},
      {:hits, :kind, nil},
      {:reach, :number, 1.0},
      {:width, :number, 0.8}
    ]
  end

  @impl true
  def start(_thing, settings),
    do: settings |> Map.new() |> Map.merge(%{since: nil, hit: [], struck: []})

  @impl true
  def step(thing, %{since: nil} = state, _dt, world) do
    if MapSet.member?(Abilities.input(world, thing).pressed, state.action),
      do: {thing, %{state | since: 0.0, hit: [], struck: []}},
      else: {thing, %{state | struck: []}}
  end

  def step(thing, state, dt, world) do
    since = state.since + dt
    move = %{windup: state.windup, active: state.active, recover: state.recover}

    case Cauldron.Moves.part(move, since) do
      :done -> {thing, %{state | since: nil, struck: []}}
      :active -> {thing, strike(world, thing, %{state | since: since})}
      _part -> {thing, %{state | since: since, struck: []}}
    end
  end

  @impl true
  def act(world, _thing, %{struck: [_ | _]}), do: %{world | signals: world.signals ++ [:struck]}
  def act(world, _thing, _state), do: world

  @doc "Whether `thing` is mid-strike."
  @palette :condition
  @spec striking?(World.t(), map()) :: boolean()
  def striking?(_world, thing), do: get_in(thing, [:abilities, :strikes, :since]) != nil

  @doc "Whether `thing`'s strike reached `other` this strike."
  @palette :condition
  @spec struck?(World.t(), map(), map()) :: boolean()
  def struck?(_world, thing, other),
    do: other.id in (get_in(thing, [:abilities, :strikes, :hit]) || [])

  defp strike(_world, _thing, %{hits: nil} = state), do: %{state | struck: []}

  defp strike(world, thing, state) do
    box = reach_box(thing, state)

    struck =
      for other <- World.of_kind(world, state.hits),
          other.id != thing.id,
          other.id not in state.hit,
          inside?(box, other.at),
          do: other.id

    %{state | hit: state.hit ++ struck, struck: struck}
  end

  defp reach_box(thing, state) do
    {x, y} = thing.at
    {sine, cosine} = Cauldron.Math.sin_cos(thing.heading)
    {cx, cy} = {x + cosine * state.reach / 2, y + sine * state.reach / 2}
    half = max(state.reach, state.width) / 2
    {cx - half, cy - half, cx + half, cy + half}
  end

  defp inside?({left, top, right, bottom}, {x, y}),
    do: x >= left and x <= right and y >= top and y <= bottom
end
