defmodule Emberwick.Hollow do
  @moduledoc "The Hollow: at midnight it comes to the wood's edge and drinks the hearth's warmth until every lantern burns at once."

  use Cauldron.Kind

  look :hollow
  layers [:creatures]
  ability Cauldron.Abilities.Sways, degrees: 3, seconds: 3.0

  state :looming, animation: :breathe do
    go :leaving, when: count(Emberwick.Lantern, & &1.lit) == count(Emberwick.Lantern)
  end

  state :leaving, animation: :breathe, seconds: 2.0, next: nil do
    entering do
      play_stinger :driven_off
      shake 0.2, 1.0
    end
  end
end
