defmodule Emberwick.Lantern do
  @moduledoc "A lantern on a post along the lanes, or one a keeper carries; lit, its light drives wisps away."

  use Cauldron.Kind

  look :lantern
  layers [:light]
  property :lit, :boolean, false
  property :carried, :boolean, false
  light(reach: 4.0, color: "#ffd890", height: 1.2, while: :lit)
end
