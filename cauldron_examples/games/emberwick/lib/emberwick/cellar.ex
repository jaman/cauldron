defmodule Emberwick.Cellar do
  @moduledoc "Marit's cellar under the inn: a small dark maze, walked in first person, where the last dry kindling is kept."

  use Cauldron.Scene, space: :sectors

  alias Emberwick.{Door, Keeper, Kindling}

  sector_map "priv/maps/cellar.json", pictures: Emberwick.Tiles
  size {16, 15}
  view :first_person
  views [:first_person]
  snapshot :cellar
  point :ladder, {2.0, 2.0}

  layer :play do
    thing Keeper, at: {2.0, 2.0}
    thing Kindling, at: {12.0, 3.0}
    thing Kindling, at: {14.5, 13.5}
    thing Kindling, at: {9.0, 13.0}
  end

  layer :zones do
    zone Door, box: {0.2, 0.2, 1.0, 1.0}, to: Emberwick.Inn, arrive: :trapdoor
  end

  screen Emberwick.Hud
  rules Emberwick.Village
end
