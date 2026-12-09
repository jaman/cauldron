defmodule Cauldron.Wardrobe.Loadout do
  @moduledoc """
  One character's pure-data appearance and equipped gear.

  A `Loadout` holds only plain Elixir terms — body preset id, equipped item ids per slot,
  color zones, morph weights, and player-toggled hidden slots — so it can live directly in a
  `Cauldron.Game` state and serialize cleanly across `cauldron_net` or `cauldron_parlor`.
  """

  alias Cauldron.Wardrobe.Item

  @type color ::
          {number(), number(), number()}
          | {number(), number(), number(), number()}

  @type t :: %__MODULE__{
          body: term(),
          equipped: %{optional(Item.slot()) => Item.id()},
          colors: %{optional(atom()) => color()},
          morphs: %{optional(String.t()) => float()},
          hidden_slots: MapSet.t(Item.slot())
        }

  @enforce_keys [:body]
  defstruct [
    :body,
    equipped: %{},
    colors: %{},
    morphs: %{},
    hidden_slots: MapSet.new()
  ]

  @doc "Starts a clean loadout for `body`."
  @spec new(term(), keyword()) :: t()
  def new(body, opts \\ []) do
    %__MODULE__{
      body: body,
      equipped: Keyword.get(opts, :equipped, %{}),
      colors: Keyword.get(opts, :colors, %{}),
      morphs: Keyword.get(opts, :morphs, %{}),
      hidden_slots: opts |> Keyword.get(:hidden_slots, []) |> MapSet.new()
    }
  end
end
