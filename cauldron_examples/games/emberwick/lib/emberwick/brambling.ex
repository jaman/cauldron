defmodule Emberwick.Brambling do
  @moduledoc "A bramble from the wood's edge that grows across a lane until it closes it, unless it is cut."

  use Cauldron.Kind

  look :brambling
  layers [:creatures]

  rule "brambles grow" do
    on every(12.0)
    where self.frame < 3
    show_frame self, self.frame + 1
    play_sound :creep, at: self
  end
end
