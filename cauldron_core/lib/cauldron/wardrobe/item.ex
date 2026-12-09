defmodule Cauldron.Wardrobe.Item do
  @moduledoc """
  One equippable item or customization part in a `Cauldron.Wardrobe`.

    * `id` — unique item identifier (atom or string)
    * `slot` — primary equipment slot (e.g., `:chest`, `:head`, `:main_hand`, `:hair`)
    * `kind` — how a renderer attaches it: `:skinned`, `:socket`, or `:layer`
    * `socket` — bone or 2D socket name when `kind` is `:socket` (or a decorated `:layer`)
    * `offset` — optional local offset (3D transform map/struct or 2D `{dx, dy}`)
    * `hides_regions` — base body regions covered by this item (e.g., `[:torso, :upper_arms]`)
    * `hides_slots` — other slots visually suppressed while this item is visible (e.g., `[:hair]`)
    * `occupies` — slots claimed when equipped (defaults to `[slot]`; two-handed weapons use
      `[:main_hand, :off_hand]`)
    * `asset` — default renderer asset reference (used when no body-specific variant exists)
    * `assets` — per-body asset variants `%{body_id => asset_ref}`
    * `tags` — arbitrary game-defined metadata
  """

  @type id :: atom() | String.t()
  @type slot :: atom()
  @type kind :: :skinned | :socket | :layer
  @type region :: atom()

  @type t :: %__MODULE__{
          id: id(),
          slot: slot(),
          kind: kind(),
          socket: atom() | String.t() | nil,
          offset: term(),
          hides_regions: [region()],
          hides_slots: [slot()],
          occupies: [slot()],
          asset: term(),
          assets: %{optional(term()) => term()},
          tags: map()
        }

  @enforce_keys [:id, :slot]
  defstruct [
    :id,
    :slot,
    kind: :skinned,
    socket: nil,
    offset: nil,
    hides_regions: [],
    hides_slots: [],
    occupies: [],
    asset: nil,
    assets: %{},
    tags: %{}
  ]

  @valid_kinds [:skinned, :socket, :layer]

  @doc "Builds a validated item from `id` and keyword options."
  @spec new(id(), keyword()) :: t()
  def new(id, opts) when is_list(opts) do
    slot = Keyword.fetch!(opts, :slot)
    kind = Keyword.get(opts, :kind, :skinned)
    validate_kind!(id, kind)

    occupies =
      opts
      |> Keyword.get(:occupies, [slot])
      |> then(&Enum.uniq([slot | &1]))

    %__MODULE__{
      id: id,
      slot: slot,
      kind: kind,
      socket: Keyword.get(opts, :socket),
      offset: Keyword.get(opts, :offset),
      hides_regions: opts |> Keyword.get(:hides_regions, []) |> Enum.uniq(),
      hides_slots: opts |> Keyword.get(:hides_slots, []) |> Enum.uniq(),
      occupies: occupies,
      asset: Keyword.get(opts, :asset),
      assets: Keyword.get(opts, :assets, %{}),
      tags: Keyword.get(opts, :tags, %{})
    }
  end

  @doc "The asset reference for `body`, preferring `assets[body]` over the unisex `asset`."
  @spec asset_for(t(), term()) :: term()
  def asset_for(%__MODULE__{assets: assets, asset: fallback}, body) do
    Map.get(assets, body, fallback)
  end

  defp validate_kind!(_id, kind) when kind in @valid_kinds, do: :ok

  defp validate_kind!(id, kind) do
    raise ArgumentError,
          "item #{inspect(id)} has invalid kind #{inspect(kind)}; expected one of #{inspect(@valid_kinds)}"
  end
end
