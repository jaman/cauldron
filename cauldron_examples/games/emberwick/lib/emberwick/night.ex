defmodule Emberwick.Night do
  @moduledoc "The night in the square: wisps and brambles from the wood, lanterns guttering, the Hollow at midnight."

  use Cauldron.Rules, palettes: [Emberwick.Palette]

  alias Emberwick.{Brambling, Hearth, Hollow, Keeper, Lantern, Wisp}

  group :night, on: false do
    rule "wisps come from the wood" do
      on every(max(2.5, 9.0 - (game.clock - 120) / 45))
      make Wisp, at: random_point(:woods_edge)
    end

    rule "brambles creep from the wood" do
      on every(22.0)
      mouth = random([:north_mouth, :west_mouth, :east_mouth, :south_mouth])
      make Brambling, at: point(mouth)
    end

    rule "a lantern gutters" do
      on every(9.0)
      lantern <- Lantern
      where lantern.lit and not lantern.carried and chance(0.12)
      set lantern, lit: false
      show_frame lantern, 0
    end
  end

  rule "a wisp reaches the hearth" do
    on touch_starts(wisp <- Wisp, hearth <- Hearth)
    set_game warmth: max(game.warmth - 2, 0)
    destroy wisp
    play_sound :hiss, at: hearth
    shake 0.15, 0.4
  end

  rule "a wisp chills the keeper" do
    on touch_starts(keeper <- Keeper, wisp <- Wisp)
    add_game lives: -1
    destroy wisp
    play_sound :chill, at: keeper
    tint keeper, :cold

    later 1.0 do
      tint keeper, nil
    end
  end

  rule "wisps pulse on the beat" do
    on beat()
    wisp <- Wisp
    tint wisp, :bright

    later 0.15 do
      tint wisp, nil
    end
  end

  rule "a bramble is cut" do
    on signal(:struck)
    keeper <- Keeper
    bramble <- Brambling
    where struck?(keeper, bramble)
    destroy bramble
    play_sound :cut, at: bramble
    burst bramble, count: 6, color: "#4b6e35", speed: 2.0
  end

  rule "the hollow drinks the warmth" do
    on every(2.0)
    hollow <- Hollow
    where hollow.state == :looming
    set_game warmth: max(game.warmth - 1, 0)
  end
end
