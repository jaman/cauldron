defmodule Emberwick.Inn do
  @moduledoc "Inside Marit's inn, with the trapdoor to the cellar."

  use Cauldron.Scene, space: :plane

  alias Emberwick.{Door, Keeper}

  size {14, 10}
  views [:top, :iso, :first_person]
  camera follow: Keeper
  point :trapdoor, {11.0, 7.6}

  layer :ground do
    tiles Emberwick.Tiles,
      legend: [
        "#": :wall,
        .: :floor,
        =: :counter,
        o: :barrel,
        d: {:door, Door, to: Emberwick.Square, arrive: :inn_out, point: :door}
      ],
      map: """
      ##############
      #============#
      #............#
      #.o........o.#
      #............#
      #............#
      #............#
      #............#
      #............#
      ######dd######
      """
  end

  layer :play do
    thing Keeper, at: {7.0, 8.3}
  end

  layer :zones do
    zone Door, box: {10.5, 6.5, 11.5, 7.0}, to: Emberwick.Cellar, arrive: :ladder, shut: true
  end

  screen Emberwick.Hud
  rules Emberwick.Village
end
