defmodule Emberwick.Smithy do
  @moduledoc "Inside Teague's smithy."

  use Cauldron.Scene, space: :plane

  alias Emberwick.{Door, Keeper, Teague}

  size {14, 8}
  views [:top, :iso, :first_person]
  camera follow: Keeper

  layer :ground do
    tiles Emberwick.Tiles,
      legend: [
        "#": :wall,
        .: :floor,
        n: :anvil,
        o: :barrel,
        d: {:door, Door, to: Emberwick.Square, arrive: :smithy_out, point: :door}
      ],
      map: """
      ##############
      #............#
      #..n.........#
      #............#
      #.o......#####
      #........#
      #........#
      ####d#####
      """
  end

  layer :play do
    thing Keeper, at: {4.5, 6.4}
    thing Teague, at: {5.6, 3.2}, talk: Emberwick.Smithy.Talk
    thing Emberwick.Wisp, at: {7.3, 3.9}
  end

  screen Emberwick.Hud
  rules Emberwick.Village
end
