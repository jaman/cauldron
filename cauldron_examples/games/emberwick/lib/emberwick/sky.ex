defmodule Emberwick.Sky do
  @moduledoc "The sky over the village as day ends: the light turns orange, then blue, and the lanterns come on."

  use Cauldron.Motion

  track :ambient do
    key 0.0, "#fff2dc"
    key 6.0, "#e8955a", ease: :in_out_quad
    key 14.0, "#3a4878", ease: :in_out_quad
  end

  signal 10.0, :lanterns_on
end
