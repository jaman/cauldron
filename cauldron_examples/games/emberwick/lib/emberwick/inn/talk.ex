defmodule Emberwick.Inn.Talk do
  @moduledoc "Marit at the inn's door: the kindling in her cellar."

  use Cauldron.Talk

  alias Emberwick.Marit

  line :hello,
    speaker: Marit,
    text: "There's the last dry kindling in my cellar, keeper.",
    next: :cellar

  line :cellar,
    speaker: Marit,
    text: "Lift the trapdoor behind the counter. Mind the dark down there.",
    then: set_game(cellar_open: true)
end
