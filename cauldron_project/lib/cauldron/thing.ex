defmodule Cauldron.Thing do
  @moduledoc """
  A thing: one copy of a kind in a running world, as a plain map.

  Its keys are the runtime's, below, and one per property of its kind, so
  `lantern.lit` in a rule is map access.

    * `:id` — a positive integer, given in creation order
    * `:kind` — its kind's module
    * `:at` — `{x, y}` in tiles, where its look's origin lands
    * `:angle` — degrees counter-clockwise; `:scale` — `{x, y}`; `:mirror` — drawn
      flipped left to right
    * `:heading` — radians, `0` along `+x`, the way it faces for an art with poses
    * `:layer` — the scene layer it is drawn on
    * `:animation`, `:frame`, `:playing`, `:since` — the animation it shows, the place in
      that animation's play order, whether it advances, and the milliseconds since it
      started
    * `:animation_rate` — how fast its animation plays, `1.0` its own speed, `2.0` twice
      as fast, `0.0` held
    * `:visible` — whether it is drawn
    * `:tint` — a named tint its picture is drawn in (`Cauldron.Project.Tints`), or `nil`
    * `:state`, `:state_since` — the state of its kind's state graph and the seconds
      spent in it
    * `:player` — the player it belongs to, or `nil`
    * `:abilities` — each ability's state, by the ability's short name
    * `:box` — a zone's area `{left, top, right, bottom}` in tiles, or `nil`
    * `:zone` — the name of a zone given by an atom, or `nil`
    * `:parent`, `:offset` — for a child (`Cauldron.Kind`'s `children`), the thing it is
      kept with and its place from that thing, in tiles
  """

  @reserved [
    :id,
    :kind,
    :at,
    :angle,
    :scale,
    :mirror,
    :heading,
    :layer,
    :animation,
    :frame,
    :playing,
    :since,
    :animation_rate,
    :visible,
    :tint,
    :state,
    :state_since,
    :player,
    :abilities,
    :box,
    :zone,
    :parent,
    :offset
  ]

  @type id :: pos_integer()
  @type t :: %{
          required(:id) => id(),
          required(:kind) => module() | nil,
          required(:at) => {number(), number()},
          optional(atom()) => term()
        }

  @doc "The keys the runtime keeps on every thing; no property may take one."
  @spec reserved() :: [atom()]
  def reserved, do: @reserved

  @doc "A thing of `kind` (or a zone, with `kind` `nil`) with `id`, its runtime keys at their defaults, then `fields` over them."
  @spec new(id(), module() | nil, map()) :: t()
  def new(id, kind, fields) do
    Map.merge(
      %{
        id: id,
        kind: kind,
        at: {0.0, 0.0},
        angle: 0.0,
        scale: {1.0, 1.0},
        mirror: false,
        heading: :math.pi() / 2,
        layer: nil,
        animation: nil,
        frame: 0,
        playing: true,
        since: 0.0,
        animation_rate: 1.0,
        visible: true,
        tint: nil,
        state: nil,
        state_since: 0.0,
        player: nil,
        abilities: %{},
        box: nil,
        zone: nil,
        parent: nil,
        offset: nil
      },
      fields
    )
  end

  @doc "The thing's place, `{x, y}` in tiles."
  @spec at(t()) :: {number(), number()}
  def at(%{at: at}), do: at
end
