defmodule Cauldron.Hearth.Import.Level do
  @moduledoc """
  A level read from another editor's file, in the shape `Cauldron.Hearth.Import` writes a
  scene from. Places and sizes are in the level's tiles, `{0, 0}` its top left.

    * `name` — the level's name in its file
    * `size` — `{columns, rows}`
    * `sheets` — the pictures its tiles are cut from, by id: `%{name, image, tile_size,
      columns, margin, spacing, solid}`. `image` is a PNG's path or `{width, height,
      rgba}`; `columns` may be `nil`, read from the image's width; `solid` holds the tile
      indexes that block
    * `layers` — tile layers, bottom first: `%{name, cells}`, `cells` mapping `{x, y}` to
      `{sheet, index, flips}` (`flips` of `:horizontal`, `:vertical` and `:diagonal`), or
      to a tile name of the existing tile set `tiles`
    * `tiles` — the existing tile set the cells name, or `nil` when they come from `sheets`
    * `regions` — `%{name, cells}`, `cells` mapping `{x, y}` to a region name
    * `things` — `%{name, at, fields}`: an object's name, where it stands, its fields
    * `zones` — `%{name, box}`, `box` `{left, top, right, bottom}`
    * `points` — `%{name, at}`
    * `report` — what the reader could not carry over, in words
  """

  @enforce_keys [:name, :size]
  defstruct [
    :name,
    :size,
    tiles: nil,
    sheets: %{},
    layers: [],
    regions: [],
    things: [],
    zones: [],
    points: [],
    report: []
  ]

  @type flip :: :horizontal | :vertical | :diagonal
  @type cell :: {term(), non_neg_integer(), [flip()]} | atom()
  @type t :: %__MODULE__{
          name: String.t(),
          size: {pos_integer(), pos_integer()},
          tiles: module() | nil,
          sheets: %{term() => map()},
          layers: [%{name: String.t(), cells: %{{integer(), integer()} => cell()}}],
          regions: [%{name: String.t(), cells: %{{integer(), integer()} => String.t()}}],
          things: [%{name: String.t(), at: {number(), number()}, fields: map()}],
          zones: [%{name: String.t(), box: {number(), number(), number(), number()}}],
          points: [%{name: String.t(), at: {number(), number()}}],
          report: [String.t()]
        }
end
