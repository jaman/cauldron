defmodule Emberwick.Door do
  @moduledoc "A doorway: a zone that takes the keepers to another scene, unless it is shut."

  use Cauldron.Kind

  look nil
  layers [:items]
  property :to, :scene, nil
  property :arrive, :atom, nil
  property :shut, :boolean, false
end
