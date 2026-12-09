defmodule Emberwick.Rules do
  @moduledoc "The square's rules: embers fall, the keeper picks one up, the keeper feeds the hearth."

  use Cauldron.Rules

  alias Emberwick.{Ember, Fuels, Hearth, Keeper}

  rule "embers fall" do
    on every(3.0)
    where count(Ember) < 12
    make Ember, at: random_point(:square)
  end

  rule "pick up an ember" do
    on touch_starts(keeper <- Keeper, ember <- Ember)
    where not keeper.carrying
    set keeper, carrying: true, fuel: :ember
    destroy ember
    play_sound :crackle, at: keeper
  end

  rule "feed the hearth" do
    on touch_starts(keeper <- Keeper, hearth <- Hearth)
    where keeper.carrying
    set keeper, carrying: false
    add_game warmth: Fuels.warmth(keeper.fuel)
    show_frame hearth, min(game.warmth, 5)
    play_sound :roar, at: hearth
    burst hearth, count: 10, speed: 1.5, color: "#ffb040", gravity: -1.0
  end

  rule "the hearth shows its warmth" do
    on scene_starts()
    hearth <- Hearth
    show_frame hearth, max(0, min(game.warmth, 5))
  end

  rule "footsteps" do
    on every(0.32)
    keeper <- Keeper
    where keeper.abilities.walks.moving
    play_sound :step, at: keeper
  end
end
