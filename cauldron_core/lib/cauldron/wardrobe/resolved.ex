defmodule Cauldron.Wardrobe.Resolved do
  @moduledoc """
  The render-ready evaluation of a `Cauldron.Wardrobe.Loadout` against a `Cauldron.Wardrobe`.

    * `body` — the character's body preset id
    * `visible_items` — active `Cauldron.Wardrobe.Item` structs in catalog slot order, with
      `hides_slots` and player-toggled `hidden_slots` already suppressed
    * `hidden_regions` — `MapSet` of base body regions covered by `visible_items`
    * `colors` — color zone map from the loadout
    * `morphs` — morph weight map from the loadout
  """

  alias Cauldron.Wardrobe.{Item, Loadout}

  @type t :: %__MODULE__{
          body: term(),
          visible_items: [Item.t()],
          hidden_regions: MapSet.t(Item.region()),
          colors: %{optional(atom()) => Loadout.color()},
          morphs: %{optional(String.t()) => float()}
        }

  @enforce_keys [:body]
  defstruct [
    :body,
    visible_items: [],
    hidden_regions: MapSet.new(),
    colors: %{},
    morphs: %{}
  ]
end
