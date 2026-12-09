defmodule Emberwick.Mill.Talk do
  @moduledoc "Oda at her mill: the jammed race and the dry oak."

  use Cauldron.Talk, palettes: [Emberwick.Palette]

  alias Emberwick.Oda

  line :hello,
    speaker: Oda,
    text: "Keeper! The hearth is low, and my wheel won't turn.",
    next: :ask

  choice :ask do
    option "What's wrong with it?", when: not game.wheel_free, go: :branch
    option "The wheel turns again.", when: game.wheel_free and game.oak_left > 0, go: :thanks
    option "I'll be off.", go: :bye
  end

  line :branch,
    speaker: Oda,
    text: "A branch has jammed the race by the bridge. Clear it and the oak is yours."

  line :thanks,
    speaker: Oda,
    text: "Bless you. Dry oak burns three times as long as an ember.",
    then: give_oak()

  line :bye, speaker: Oda, text: "Mind the hearth, keeper."
end
