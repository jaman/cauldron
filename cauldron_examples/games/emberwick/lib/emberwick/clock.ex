defmodule Emberwick.Clock do
  @moduledoc "The night's clock, in every scene: the hearth cooling, dusk, night, midnight and dawn, and the ways a night ends."

  use Cauldron.Rules, palettes: [Emberwick.Palette]

  alias Emberwick.{Hearth, Hollow}

  rule "time passes" do
    on every(1.0)
    where game.phase != :dawn
    add_game clock: 1
  end

  rule "the hearth cools" do
    on every(if(game.phase == :night, do: 4.0, else: 7.0))
    where game.phase != :dawn
    set_game warmth: max(game.warmth - 1, 0)
    set_music :cold, 1.0 - min(max(game.warmth, 0), 10) / 10
    hearth <- Hearth
    show_frame hearth, max(0, min(game.warmth, 5))
  end

  rule "dusk falls" do
    on becomes(game.clock >= 90)
    set_game phase: :dusk
    start_sequence Emberwick.Dusk
  end

  rule "night comes" do
    on becomes(game.clock >= 120)
    set_game phase: :night
    set_mood :night
    group_on :night
  end

  rule "midnight" do
    on becomes(game.clock >= 300)
    play_sound :bell
    play_stinger :bell
    where world.scene == Emberwick.Square
    make Hollow, at: :north_mouth
  end

  rule "dawn" do
    on becomes(game.clock >= 480)
    set_game phase: :dawn
    set_mood :dawn
    group_off :night
    record_score score()

    end_round "Dawn comes to Emberwick", [
      "Warmth #{game.warmth}",
      "Lanes open #{lanes_open()}",
      "Score #{score()}"
    ]
  end

  rule "the hearth goes out" do
    on becomes(game.warmth <= 0)

    end_round "The hearth went out", [
      "It went out at #{phase_name()}.",
      "Next night, carry embers and oak to it before it cools."
    ]
  end

  rule "the keeper is lost" do
    on becomes(game.lives <= 0)

    end_round "The wood took the keeper", [
      "Wisps chill a keeper they touch.",
      "A lantern drives them off."
    ]
  end

  rule "the hollow leaves at dawn" do
    on becomes(game.phase == :dawn)
    hollow <- Hollow
    destroy hollow
  end
end
