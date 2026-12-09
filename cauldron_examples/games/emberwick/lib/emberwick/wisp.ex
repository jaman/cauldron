defmodule Emberwick.Wisp do
  @moduledoc """
  A wisp from the wood: it drifts toward the hearth and dims it if it reaches it, chills
  a keeper it touches, flees a lantern's light, and fades when the night is old.
  """

  use Cauldron.Kind

  alias Emberwick.{Hearth, Lantern}

  look :wisp
  layers [:creatures]
  ability Cauldron.Abilities.Steers, mode: :seek, toward: Emberwick.Hearth, speed: 1.1, force: 4.0

  state :drift, animation: :drift do
    entering do
      set_ability(self, :steers, mode: :seek, toward: Hearth)
    end

    go :flee, when: touching?(self, Lantern, shape: :light)
    go :fade, when: game.phase == :dawn
  end

  state :flee, animation: :drift, seconds: 2.0, next: :drift do
    entering do
      set_ability(self, :steers, mode: :flee, toward: nearest(Lantern, self))
      play_sound :wisp, at: self
    end
  end

  state :fade, animation: :fade, seconds: 1.2, next: nil
end
