defmodule Cauldron.Abilities do
  @moduledoc """
  The built-in abilities (`Cauldron.Ability`), named for what they do, and what they
  share: the input a thing answers to, and where a setting that names a target points.

  | Ability | What it does |
  | --- | --- |
  | `MovesStraight` | a speed and heading, optional gravity, stopping, bouncing or going at solids |
  | `Walks` | four or eight directions from held actions, a stick's strength, sliding along walls |
  | `PlatformBody` | runs and jumps, coyote time, a jump buffer, one-way platforms |
  | `GridStep` | one cell per `step`, eased between cells |
  | `Wraps` | leaves one edge of the scene and enters at the other |
  | `Carried` | moves with the solid thing under it |
  | `Steers` | seeks, arrives at, flees, pursues or wanders |
  | `FollowsRoute` | a path found over the tiles, or a scene path |
  | `Shoots` | aimed, ring, fan, spiral and rain volleys of a shot kind |
  | `Strikes` | wind-up, active and recovery times, a reach per facing, hitting once |
  | `Sees` | line of sight and a field of view over the tiles |
  | `CameraFollows` | the camera trails it, with a deadzone, a lag and the scene's bounds |
  | `Sways`, `Orbits`, `Fades`, `Flashes` | periodic turning, circling, fading and flashing |
  | `Thinks` | a computer player's thing, its held actions chosen by a brain at a cadence |
  """

  alias Cauldron.Project.{Scenes, Sequences, World}
  alias Cauldron.Rules.Values

  @all [
    Cauldron.Abilities.MovesStraight,
    Cauldron.Abilities.Walks,
    Cauldron.Abilities.PlatformBody,
    Cauldron.Abilities.GridStep,
    Cauldron.Abilities.Wraps,
    Cauldron.Abilities.Carried,
    Cauldron.Abilities.Steers,
    Cauldron.Abilities.FollowsRoute,
    Cauldron.Abilities.Shoots,
    Cauldron.Abilities.Strikes,
    Cauldron.Abilities.Sees,
    Cauldron.Abilities.CameraFollows,
    Cauldron.Abilities.Sways,
    Cauldron.Abilities.Orbits,
    Cauldron.Abilities.Fades,
    Cauldron.Abilities.Flashes,
    Cauldron.Abilities.Thinks,
    Cauldron.Abilities.HasMass
  ]

  @palettes [
    Cauldron.Abilities.PlatformBody,
    Cauldron.Abilities.GridStep,
    Cauldron.Abilities.Strikes,
    Cauldron.Abilities.Sees,
    Cauldron.Abilities.HasMass
  ]

  @doc "Every built-in ability."
  @spec all() :: [module()]
  def all, do: @all

  @doc "The built-in abilities whose palette entries every rule sees."
  @spec palettes() :: [module()]
  def palettes, do: @palettes

  @doc """
  The input `thing` answers to: its player's, or the first player's when it has none;
  nothing held while a sequence holds the players.
  """
  @spec input(World.t(), map()) :: %{
          held: MapSet.t(atom()),
          strength: map(),
          pressed: MapSet.t(atom()),
          heading: float() | nil,
          looking: boolean()
        }
  def input(world, thing) do
    player = (thing.player && Map.get(world.players, thing.player)) || World.first_player(world)

    cond do
      player == nil ->
        idle()

      Sequences.holding?(world) ->
        idle()

      true ->
        %{
          held: player.held,
          strength: player.strength,
          pressed: player.pressed,
          heading: player.heading,
          looking: player.looking
        }
    end
  end

  @doc "Where a setting naming a target points, `{x, y}` in tiles: a kind's nearest live thing, a scene point or zone, a thing, a point; `nil` for none."
  @spec target(World.t(), map(), term()) :: {number(), number()} | nil
  def target(_world, _thing, nil), do: nil
  def target(_world, _thing, {x, y}) when is_number(x) and is_number(y), do: {x, y}
  def target(_world, _thing, %{at: at}), do: at

  def target(world, thing, name) when is_atom(name) do
    if function_exported?(name, :__cauldron__, 1) do
      case Values.nearest(world, name, thing) do
        nil -> nil
        found -> found.at
      end
    else
      Scenes.point(world, name)
    end
  end

  defp idle,
    do: %{held: MapSet.new(), strength: %{}, pressed: MapSet.new(), heading: nil, looking: false}
end
