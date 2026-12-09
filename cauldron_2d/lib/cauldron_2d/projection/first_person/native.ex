defmodule Cauldron2D.Projection.FirstPerson.Native do
  @moduledoc """
  The first-person picture drawn in C (`c_src/first_person_nif.c`): the rays cast through a
  grid of the cells in view, the walls, tops, figures, floor and sky of every pixel, and
  what each pixel shows for lighting and volumes. `Cauldron2D.Projection.FirstPerson` draws
  the same picture in Elixir where the library did not build; `available?/0` says which.
  """

  @on_load :load_nif

  @doc false
  def load_nif do
    "first_person_nif"
    |> Cauldron2D.Nifs.path()
    |> :erlang.load_nif(0)
    |> then(&:persistent_term.put({__MODULE__, :native}, &1 == :ok))
  end

  @doc "Whether the library is loaded and first person is drawn in C."
  @spec available?() :: boolean()
  def available?, do: :persistent_term.get({__MODULE__, :native}, false)

  @doc """
  The picture, as `{pixels, limits, where}`.

  `view` is `{width, height, tile, levels, max_steps, lit, void, numbers}`, `lit` `1` when
  the picture is lit and fades after, `void` the atlas's void color and `numbers`
  `{horizon, projection, vertical, eye, range, x, y, dx, dy, rx, ry, tan_half}`, the eye's
  place, heading and right in tiles. `grid` is `{left, top, width, height, cells, stacks}`:
  a cell is eight native bytes, its floor texture (`0` for a cell that is not there), how
  many standing arts it has and where in `stacks` they start; an art is twelve, its
  stories and its north, east, south, west and top textures. `textures` are the textures,
  `tile` square, numbered from `1`. `sprites` are the figures in the order they were
  placed, each `{depth, left, scale, top, bottom, tall, width, height, rgba}`. `sky` is a
  pixel a row. `wanted` is `{limits, where}`, `1` for each of them to be returned.

  `limits` is a native float a pixel, how far it sees; `where` four bytes a pixel, as
  `Cauldron2D.Projection.Lighting.Where` writes them.
  """
  @spec render(tuple(), tuple(), binary(), [tuple()], binary(), {0 | 1, 0 | 1}) ::
          {binary(), binary(), binary()}
  def render(_view, _grid, _textures, _sprites, _sky, _wanted),
    do: :erlang.nif_error(:not_loaded)
end
