defmodule Emberwick.Palette do
  @moduledoc "Emberwick's own actions and values, offered to its rules, dialogue and sequences."

  use Cauldron.Rules.Palette

  alias Cauldron.Project.World
  alias Cauldron.Rules.Actions
  alias Emberwick.{Keeper, Lantern}

  @doc "Puts `fuel` in the hands of the keeper nearest the speaker, or the first keeper."
  @palette :action
  @spec give_fuel(World.t(), atom()) :: World.t()
  def give_fuel(world, fuel) do
    case keeper(world) do
      nil -> world
      keeper -> Actions.set(world, keeper, carrying: true, fuel: fuel)
    end
  end

  @doc "Gives the first keeper without one a lantern to carry, lit, held beside them."
  @palette :action
  @spec give_lantern(World.t()) :: World.t()
  def give_lantern(world) do
    case Enum.find(World.of_kind(world, Keeper), &(not &1.lantern)) do
      nil ->
        world

      keeper ->
        world = Actions.set(world, keeper, lantern: true, items: [:lantern | keeper.items])

        world =
          Actions.make(world, Lantern,
            at: keeper.at,
            lit: true,
            carried: true,
            parent: keeper.id,
            offset: {0.35, -0.3}
          )

        Actions.show_frame(world, world.result, 1)
    end
  end

  @doc "Whether the first keeper is carrying an ember."
  @palette :condition
  @spec carrying_ember?(World.t()) :: boolean()
  def carrying_ember?(world) do
    case keeper(world) do
      nil -> false
      keeper -> keeper.carrying and keeper.fuel == :ember
    end
  end

  @doc "How many of the four lanes no bramble has closed."
  @palette :value
  @spec lanes_open(World.t()) :: non_neg_integer()
  def lanes_open(world) do
    closed = world |> World.of_kind(Emberwick.Brambling) |> Enum.count(&(&1.frame >= 2))
    max(0, 4 - closed)
  end

  @doc "The night's score: the warmth left and two for every lane kept open."
  @palette :value
  @spec score(World.t()) :: integer()
  def score(world), do: world.game.warmth + 2 * lanes_open(world)

  @doc "Gives the first keeper an armful of Oda's dry oak, while she has some."
  @palette :action
  @spec give_oak(World.t()) :: World.t()
  def give_oak(world) do
    world
    |> give_fuel(:oak)
    |> Actions.add_game(oak_left: -1)
  end

  @doc "Teague's lantern, lit from the ember the keeper brought: the ember goes into the forge."
  @palette :action
  @spec make_lantern(World.t()) :: World.t()
  def make_lantern(world) do
    case keeper(world) do
      nil ->
        world

      keeper ->
        world
        |> Actions.set(keeper, carrying: false)
        |> Actions.set_game(lantern_made: true)
        |> give_lantern()
        |> Actions.play_sound(:light, at: keeper)
    end
  end

  @doc "Marit goes into the inn and shuts its door for the night."
  @palette :action
  @spec shut_inn(World.t()) :: World.t()
  def shut_inn(world) do
    world
    |> World.of_kind(Emberwick.Marit)
    |> Enum.reduce(world, &Actions.destroy(&2, &1))
    |> Actions.play_sound(:door, at: :inn_out)
  end

  @doc "What part of the night it is, for the screen."
  @palette :value
  @spec phase_name(World.t()) :: String.t()
  def phase_name(world) do
    case world.game.phase do
      :day -> "EVENING"
      :dusk -> "DUSK"
      :night -> if world.game.clock >= 300, do: "MIDNIGHT", else: "NIGHT"
      :dawn -> "DAWN"
    end
  end

  @doc "The keeper's sheet for `player`: role, stamina and what they carry."
  @palette :value
  @spec sheet_text(World.t(), map() | nil) :: String.t()
  def sheet_text(world, player) do
    case Enum.find(World.of_kind(world, Keeper), &(player != nil and &1.player == player.id)) do
      nil -> ""
      keeper -> sheet(keeper)
    end
  end

  defp sheet(keeper) do
    hands = if keeper.carrying, do: Atom.to_string(keeper.fuel), else: "nothing"

    items =
      if keeper.items == [],
        do: "none",
        else: Enum.map_join(keeper.items, ", ", &Atom.to_string/1)

    role = keeper.role |> Atom.to_string() |> String.upcase()
    "#{role}\nSTAMINA #{round(keeper.stamina * 100)}\nHANDS #{hands}\nITEMS #{items}"
  end

  defp keeper(world), do: world |> World.of_kind(Keeper) |> List.first()
end
