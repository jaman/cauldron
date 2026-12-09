defmodule Emberwick.Creature do
  @moduledoc "The things that come out of the wood at night."

  use Cauldron.Family, kinds: [Emberwick.Wisp, Emberwick.Brambling, Emberwick.Hollow]
end
