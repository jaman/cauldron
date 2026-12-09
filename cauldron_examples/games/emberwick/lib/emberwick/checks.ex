defmodule Emberwick.Checks do
  @moduledoc "What every recorded night of Emberwick must hold to, checked by `mix cauldron.project.check`."

  alias Cauldron.Project.World

  @doc "The warmth never goes below zero."
  @spec warmth_never_below_zero(World.t()) :: boolean()
  def warmth_never_below_zero(world), do: world.game.warmth >= 0

  @doc "The night is in one of its parts, and the clock never runs backward past dawn."
  @spec the_night_keeps_its_order(World.t()) :: boolean()
  def the_night_keeps_its_order(world) do
    case world.game.phase do
      :day -> world.game.clock < 90
      :dusk -> world.game.clock >= 90
      :night -> world.game.clock >= 120
      :dawn -> world.game.clock >= 480
    end
  end

  @doc "Every keeper stands inside the village."
  @spec keepers_inside(World.t()) :: boolean()
  def keepers_inside(world) do
    {columns, rows} = world.scene.__cauldron__(:size)

    world
    |> World.of_kind(Emberwick.Keeper)
    |> Enum.all?(fn %{at: {x, y}} -> x >= 0 and y >= 0 and x <= columns and y <= rows end)
  end
end
