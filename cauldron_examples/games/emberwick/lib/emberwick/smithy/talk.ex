defmodule Emberwick.Smithy.Talk do
  @moduledoc "Teague at his cold forge: the lantern."

  use Cauldron.Talk, palettes: [Emberwick.Palette]

  alias Emberwick.Teague

  line :hello,
    speaker: Teague,
    text: "The forge is cold, keeper. Not a spark left in it.",
    next: :ask

  choice :ask do
    option "Here, an ember from the square.",
      when: carrying_ember?() and not game.lantern_made,
      go: :forge

    option "Could you make me a lantern?", when: not game.lantern_made, go: :need
    option "Good night, Teague.", go: :bye
  end

  line :need, speaker: Teague, text: "Bring me an ember and I'll have the forge going."

  line :forge,
    speaker: Teague,
    text: "There she goes. Take this lantern: the wisps can't bear it.",
    then: make_lantern()

  line :bye, speaker: Teague, text: "Keep that fire alive."
end
