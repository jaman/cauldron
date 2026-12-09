defmodule Cauldron.Project.Saving do
  @moduledoc """
  Saved games and the score board of a project, kept on disk under the project's home
  (its short name, `Cauldron.Paths`) through `Cauldron.Save` and `Cauldron.Scores`.

  A save keeps the globals marked saved, the scene and its things, the timers and
  pending delays, the running sequences and motions, the music and the random numbers.
  A load asked for during a tick happens at its end; a slot with nothing saved in it
  leaves the world as it was.
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Project.World

  @kept [
    :scene,
    :things,
    :next_id,
    :rng,
    :timers,
    :every,
    :later,
    :groups_off,
    :sequences,
    :motions,
    :music,
    :camera,
    :effects,
    :tick,
    :time
  ]

  @doc "`world` saved in `slot`."
  @spec save(World.t(), atom() | String.t()) :: World.t()
  def save(world, slot) do
    :ok = Cauldron.Save.write(home(world), to_string(slot), saved(world))
    %{world | saving: %{world.saving | saves: Map.put(world.saving.saves, slot, world.tick)}}
  end

  @doc "`world` with a load from `slot` asked for at the end of the tick."
  @spec load(World.t(), atom() | String.t()) :: World.t()
  def load(world, slot), do: %{world | saving: %{world.saving | load: slot}}

  @doc "`world` with any load asked for done."
  @spec pending(World.t()) :: World.t()
  def pending(%World{saving: %{load: nil}} = world), do: world

  def pending(%World{saving: %{load: slot}} = world) do
    world = %{world | saving: %{world.saving | load: nil}}

    case Cauldron.Save.read(home(world), to_string(slot)) do
      {:ok, %{game: game} = saved} ->
        world
        |> Map.merge(Map.take(saved, @kept))
        |> Map.put(:game, Map.merge(world.game, game))
        |> Map.put(:touching, MapSet.new())

      _nothing ->
        world
    end
  end

  @doc "`world` with `score` recorded on the project's board for `player` (the first player when `nil`), the board kept best first."
  @spec record_score(World.t(), number(), map() | nil) :: World.t()
  def record_score(world, score, player) do
    player = player || World.first_player(world)
    table = Cauldron.Scores.read(home(world))
    entry = %{score: score, name: (player && player.name) || "", scene: inspect(world.scene)}

    table =
      if Cauldron.Scores.qualifies?(table, score) do
        table = Cauldron.Scores.add(table, entry)
        :ok = Cauldron.Scores.write(home(world), table)
        table
      else
        table
      end

    %{world | saving: Map.put(world.saving, :scores, table)}
  end

  @doc "The board as it was last read or written."
  @spec board(World.t()) :: [map()]
  def board(world), do: Map.get(world.saving, :scores, [])

  defp saved(world) do
    saved_globals =
      for global <- world.project.__cauldron__(:project).globals, global.saved, do: global.name

    world |> Map.take(@kept) |> Map.put(:game, Map.take(world.game, saved_globals))
  end

  defp home(world), do: Declare.short_name(world.project)
end
