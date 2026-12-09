defmodule Cauldron2D.Projection.Lighting.Native do
  @moduledoc """
  The per-pixel half of `Cauldron2D.Projection.Lighting`, in C (`c_src/light_nif.c`).

  Every argument is already encoded by the Elixir side, which keeps the same arithmetic in
  `Cauldron2D.Projection.Lighting.Shade`, `Lighting.Lightmap` and `Lighting.Pass` and uses
  it wherever the library did not build. `available?/0` says which.

  A light is `{x, y, z, red, green, blue, reach, falloff, shadow, curve}`: its place in
  tiles and stories, its color as `0.0..` per channel with its intensity multiplied in,
  its reach in tiles, its falloff as `0` linear, `1` smooth, `2` sharp or `3` a curve,
  `1` when standing arts block it, and the curve's values as native doubles (empty for
  the others).

  A world is `{left, top, width, height, heights, ambient, blend}`: a box of tiles, one
  byte per tile of how many stories stand there (`255` for a tile that is not there),
  the ambient light as `{red, green, blue}` in `0.0..1.0` or three bytes per tile, and
  `1` when the ambient light is blended across tile edges.

  Settings are `{glow, shading, bands, smooth, shadows}`.
  """

  @on_load :load_nif

  @doc false
  def load_nif do
    "light_nif"
    |> Cauldron2D.Nifs.path()
    |> :erlang.load_nif(0)
    |> then(&:persistent_term.put({__MODULE__, :native}, &1 == :ok))
  end

  @doc "Whether the library is loaded and lighting is done in C."
  @spec available?() :: boolean()
  def available?, do: :persistent_term.get({__MODULE__, :native}, false)

  @doc """
  `pixels`, RGBA, each lit by its own light: `lights` holds six native doubles a pixel,
  the ambient light's three channels and then the lamps'. `{glow, bands}` is how much of
  the lamps' own color is added and how many steps their light is cut into (`0` for
  none).
  """
  @spec light(binary(), binary(), {float(), non_neg_integer()}) :: binary()
  def light(_pixels, _lights, _settings), do: :erlang.nif_error(:not_loaded)

  @doc """
  The light map of one chunk: `{chunk_x, chunk_y, size}` names a square of `size` tiles
  by its place in chunks, `world` must cover it and as far round it as the lights reach,
  and `n` is how many samples a tile edge has.

  The map starts with one native `u32` a tile, row by row, the offset in samples of that
  tile's tables, or `0xFFFFFFFF` for a tile that is not there. A sample is three native
  `u16`, the light times `4096`. A tile's tables are its top, `(n + 1)` samples square,
  then for a tile with stories its east, west, south and north faces, each `n + 1`
  samples across and `n * stories + 1` up.
  """
  @spec bake(tuple(), tuple(), [tuple()], pos_integer(), tuple()) :: binary()
  def bake(_chunk, _world, _lights, _n, _settings), do: :erlang.nif_error(:not_loaded)

  @doc """
  `pixels`, a `{width, height}` rectangle of RGBA, lit.

  `where` is four bytes a pixel saying what it shows (an empty binary for every pixel the
  top of its tile seen from straight above): a surface code, then a height in stories or
  a depth along the ray as two bytes of 256ths, then `255`. `plan` is `{kind, origin,
  origin_x, origin_y, direction, direction_x, direction_y}`, `kind` `0` for rays that
  start on the ground and `1` for rays from an eye. `scene` is
  `{world, maps, lights, upright, settings}`. `maps` are
  `{level, n, size, left, top, wide, tall, chunks}`, each a tuple of chunk maps or `nil`
  in rows, `left` and `top` in chunks. `lights` are worked out at every pixel and
  `upright` only where no map covers a pixel. `fog` is `nil` or
  `{red, green, blue, range, levels}`.

  Returns the lit pixels and `where` with every pixel it lit marked as nothing, so a
  second pass over the same pixels leaves them alone.
  """
  @spec shade(
          binary(),
          {pos_integer(), pos_integer()},
          binary(),
          tuple(),
          {tuple(), [tuple()], [tuple()], [tuple()], tuple()},
          tuple() | nil
        ) :: {binary(), binary()}
  def shade(_pixels, _size, _where, _plan, _scene, _fog), do: :erlang.nif_error(:not_loaded)
end
