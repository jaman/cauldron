defmodule Emberwick.Oda do
  @moduledoc "Oda the miller, in her mill on the stream."

  use Cauldron.Kind

  look :oda
  layers [:folk]
  property :name, :text, "Oda"
  property :talk, :any, nil
  ability Cauldron.Abilities.FollowsRoute, path: :oda_round, speed: 0.8, loop: true
end

defmodule Emberwick.Teague do
  @moduledoc "Teague the smith, at his forge."

  use Cauldron.Kind

  look :teague
  layers [:folk]
  property :name, :text, "Teague"
  property :talk, :any, nil
end

defmodule Emberwick.Marit do
  @moduledoc "Marit, who keeps the inn; by day she stands at its door."

  use Cauldron.Kind

  look :marit
  layers [:folk]
  property :name, :text, "Marit"
  property :talk, :any, nil
end
