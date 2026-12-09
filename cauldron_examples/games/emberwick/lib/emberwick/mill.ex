defmodule Emberwick.Mill do
  @moduledoc "Inside Oda's mill."

  use Cauldron.Scene, space: :plane

  alias Emberwick.{Door, Keeper, Oda}

  size {12, 9}
  views [:top, :iso, :first_person]
  camera follow: Keeper
  path :oda_round, [{3.0, 3.0}, {8.5, 3.0}, {8.5, 5.5}, {3.0, 5.5}]

  layer :ground do
    tiles Emberwick.Tiles,
      legend: [
        "#": :wall,
        .: :floor,
        y: :hay,
        o: :barrel,
        d: {:door, Door, to: Emberwick.Square, arrive: :mill_out, point: :door}
      ],
      map: """
      ############
      #yy.......y#
      #y........y#
      #..........#
      #..........#
      #..........#
      #..o....o..#
      #..........#
      #####dd#####
      """
  end

  layer :play do
    thing Keeper, at: {6.0, 7.3}
    thing Oda, at: {3.0, 3.0}, talk: Emberwick.Mill.Talk
  end

  screen Emberwick.Hud
  rules Emberwick.Village
end
