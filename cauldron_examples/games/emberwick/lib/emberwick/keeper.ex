defmodule Emberwick.Keeper do
  @moduledoc """
  The keeper of the hearth: one for each player, walked with the arrows or WASD, who
  carries fuel to the hearth, cuts brambles with the use key and may carry a lantern.
  Keepers go with the players from scene to scene.
  """

  use Cauldron.Kind

  look :keeper

  model "priv/models/keeper_walk.glb",
    clips: [stand: "priv/models/keeper_stand.glb", walk: "priv/models/keeper_walk.glb"],
    height: 1.3

  layers [:keeper]
  ability Cauldron.Abilities.Walks, speed: 4.0, stride: 1.8
  ability Cauldron.Abilities.Strikes, action: :use, hits: Emberwick.Brambling, reach: 1.2
  property :carrying, :boolean, false
  property :fuel, {:row, Emberwick.Fuels}, :ember
  property :lantern, :boolean, false
  property :stamina, :number, 1.0
  property :items, {:list, :atom}, []
  property :role, {:choice, [:hearth, :lamplighter, :cutter]}, :hearth
  per_player true
  persist true
end
