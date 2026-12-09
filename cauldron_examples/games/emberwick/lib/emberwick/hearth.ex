defmodule Emberwick.Hearth do
  @moduledoc "The great hearth in the middle of the square; its fire shows the village's warmth."

  use Cauldron.Kind

  look :hearth
  layers [:hearth]
  light(reach: 7.0, color: "#ffb060", height: 0.6)
end
