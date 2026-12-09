defmodule Emberwick.Square do
  @moduledoc """
  The village, with the square and its great hearth at the middle: lanes to the mill on
  the stream, the smithy and the chapel to the north, the inn and the cottages to the
  south, and the wood along the north edge, where the night's creatures come from.
  """

  use Cauldron.Scene, space: :plane

  alias Emberwick.{Branch, Door, Hearth, Keeper, Lantern, Marit, Wheel}

  size {48, 36}
  views [:top, :iso, :first_person, :three_d]
  scene_3d Emberwick.Village3D
  mood :day
  camera follow: Keeper

  point :start, {24.0, 20.6}
  point :north_mouth, {24.0, 5.0}
  point :west_mouth, {2.0, 18.0}
  point :east_mouth, {36.0, 18.0}
  point :south_mouth, {24.0, 33.5}

  layer :ground do
    tiles Emberwick.Tiles,
      legend: [
        g: :grass,
        c: :cobble,
        l: :lane,
        k: :curb,
        w: :water,
        b: :bridge,
        "#": :wall,
        d: :door,
        m: {:door, Door, to: Emberwick.Mill, arrive: :door, point: :mill_out},
        s: {:door, Door, to: Emberwick.Smithy, arrive: :door, point: :smithy_out},
        i: {:door, Door, to: Emberwick.Inn, arrive: :door, point: :inn_out},
        h: :window,
        ^: :roof,
        S: :stone,
        F: :fence,
        f: :flowers,
        T: :tree,
        W: :wood
      ],
      map: """
      TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTwwTTTTTTTT
      TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTwwTTTTTTTT
      TWTWWTWTWWTWTWWTWTWWTWTllTWTWWTWTWWTWTwwTWTWWTWT
      WTWTWWTWTWWTWTWWTWTWWTWllWTWTWWTWTWWTWwwWTWTWWTW
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      ggggggggSSSSSSgggggggggllg######ggggggwwgggggggg
      ggggggggS^^^^Sgggggggggllg#^^^^#ggggggwwgggggTgg
      ggggggggS^^^^Sgggggggggllgs^^^^#ggggggwwgggggggg
      ggggggggS^^^^STggggggggllg#^^^^#gggTggwwgggggggg
      ggTgggggS^^^^Sgggggggggllg##h#h#ggggggwwgggggggg
      ggggggggSSdSSSgggggfffgllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwg######g
      gggggTgggggggggggggggggllgggggggggggggwwg#^^^^#g
      ggggggggggggggggggccccccccccccggggggggwwgh^^^^#g
      ggggggggggggggggggccccccccccccggggggggwwg#^^^^#g
      ggggggggggggggggggccccccccccccggggggggwwg##m#h#g
      llllllllllllllllllccccccccccccllllllllbblllllggg
      llllllllllllllllllccccccccccccllllllllbblllllggg
      ggggggggggggggggggccccccccccccggggggggwwgggggggg
      ggggggggggggggggggccccccccccccggggggggwwgggggggg
      ggTgggggggggggggggccccccccccccggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      ggg##d##g##d##gggggggggllgggggg##i#h##wwggggTggg
      ggg#^^^#g#^^^#gggggggggllgggggg#^^^^^#wwgggggggg
      gggh^^^#g#^^^hgggggggggllgggggg#^^^^^hwwgggggggg
      ggg#####g#####gggggggggllgggggg#^^^^^#wwgggggggg
      ggggfffgggfffgggTggggggllgggggg#^^^^^#wwgggggggg
      ggFFFFFFFFFFFFFggggggggllgggggg#######wwggggTggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      gggggggggggggggggggggggllgggggggggggggwwgggggggg
      kkkkkkkkkkkkkkkkkkkkkkkllkkkkkkkkkkkkkkkkkkkkkkk
      """
  end

  layer :play do
    thing Hearth, at: {24.0, 18.0}
    thing Keeper, at: {24.0, 20.6}
    thing Wheel, at: {39.0, 14.0}
    thing Branch, at: {39.0, 15.4}
    thing Marit, at: {33.5, 25.2}, talk: Emberwick.Inn.Talk
    thing Lantern, at: {22.0, 10.6}
    thing Lantern, at: {26.0, 10.6}
    thing Lantern, at: {14.6, 16.0}
    thing Lantern, at: {14.6, 20.2}
    thing Lantern, at: {33.4, 16.0}
    thing Lantern, at: {33.4, 20.2}
    thing Lantern, at: {22.0, 25.6}
    thing Lantern, at: {26.0, 25.6}
  end

  layer :zones do
    zone :square, box: {18.5, 14.5, 29.5, 21.5}
    zone :woods_edge, box: {1.0, 3.0, 37.0, 4.5}, ambience: :wind, fade: 4.0
    zone :stream, box: {38.0, 0.0, 40.0, 36.0}, ambience: :stream, fade: 3.0
  end

  screen Emberwick.Hud
  rules Emberwick.Rules
  rules Emberwick.Night
  rules Emberwick.Village
end
