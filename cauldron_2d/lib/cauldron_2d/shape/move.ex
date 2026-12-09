defmodule Cauldron2D.Shape.Move do
  @moduledoc """
  A body of shapes moved through solid shapes and a grid of tiles, stopping where it
  would enter something it may not, in world pixels.

      obstacles = %{
        solids: [{:crate, crate_shape, nil}, {:ledge, ledge_shape, :top}],
        tiles: {32, &MyGame.tile/1}
      }

      %{by: {dx, dy}, blocked: blocked} = Cauldron2D.Shape.Move.move(body_shapes, {4.0, 2.5}, obstacles)

  The body is a list of placed shapes (`Cauldron2D.Shape`) that move together. It moves
  across, then up or down, in steps of at most `:step` pixels; where a step would take
  it into something that stops it, it goes as far as it can and that axis stops there.

  ## What stops a body

  A side is `:top`, `:bottom`, `:left` or `:right`. A body moving down crosses a `:top`
  side, up a `:bottom`, right a `:left` and left a `:right`.

    * A solid `{id, shape, nil}` stops a body that would come to overlap it.
    * A one-way solid `{id, shape, side}` stops a body that would come to overlap it
      while moving across `side`: a ledge of `:top` holds what lands on it and lets
      what rises through.
    * A tile is what `tiles`' function gives for `{tx, ty}`: `nil` for open, or
      `%{sides: sides, shapes: shapes}`. `sides` lists the sides of the tile's square
      a body may not enter through: all four for a solid tile, `[:top]` for a one-way
      platform, `[:left, :right]` for a tile passable only up and down. `shapes` are
      `{shape, side | nil}` like solids, each a `Cauldron2D.Shape` placed with the
      tile's top-left corner at `{0, 0}`, which the move places at the tile.

  A body already overlapping something when a step starts is not stopped by it, so a
  body made inside a wall can walk out.

  ## Options

    * `:step` — the most pixels a body moves at once. Default `1.0`
  """

  alias Cauldron2D.{Overlap, Shape}

  @type side :: :top | :bottom | :left | :right
  @type tile_rule :: nil | %{sides: [side()], shapes: [{Shape.t(), side() | nil}]}
  @type obstacles :: %{
          optional(:solids) => [{term(), Shape.t(), side() | nil}],
          optional(:tiles) => {pos_integer(), ({integer(), integer()} -> tile_rule())}
        }
  @type hit :: {:solid, term()} | {:tile, {integer(), integer()}}
  @type result :: %{
          by: {float(), float()},
          shapes: [Shape.t()],
          blocked: %{x: hit() | nil, y: hit() | nil}
        }

  @search 10

  @doc "The body moved by `{dx, dy}` as far as `obstacles` let it: how far it went, its shapes there, and what stopped each axis."
  @spec move([Shape.t()], {number(), number()}, obstacles(), keyword()) :: result()
  def move(shapes, {dx, dy}, obstacles, opts \\ []) do
    step = Keyword.get(opts, :step, 1.0)
    {shapes, gone_x, hit_x} = axis(shapes, {dx / 1, 0.0}, obstacles, step)
    {shapes, gone_y, hit_y} = axis(shapes, {0.0, dy / 1}, obstacles, step)
    %{by: {gone_x, gone_y}, shapes: shapes, blocked: %{x: hit_x, y: hit_y}}
  end

  @doc "The side a move by `{dx, dy}` crosses, or `nil` for no move."
  @spec crossing({number(), number()}) :: side() | nil
  def crossing({dx, _dy}) when dx > 0, do: :left
  def crossing({dx, _dy}) when dx < 0, do: :right
  def crossing({_dx, dy}) when dy > 0, do: :top
  def crossing({_dx, dy}) when dy < 0, do: :bottom
  def crossing(_move), do: nil

  defp axis(shapes, {dx, dy}, _obstacles, _step) when dx == 0 and dy == 0, do: {shapes, 0.0, nil}

  defp axis(shapes, {dx, dy}, obstacles, step) do
    length = max(abs(dx), abs(dy))
    count = max(1, ceil(length / step))
    part = {dx / count, dy / count}
    travel(shapes, part, count, obstacles, 0.0)
  end

  defp travel(shapes, _part, 0, _obstacles, gone), do: {shapes, gone, nil}

  defp travel(shapes, part, left, obstacles, gone) do
    moved = Enum.map(shapes, &Shape.moved(&1, part))

    case stopper(shapes, moved, part, obstacles) do
      nil ->
        travel(moved, part, left - 1, obstacles, gone + amount(part))

      hit ->
        share = furthest(shapes, part, obstacles, 0.0, 1.0, @search)
        partial = scale(part, share)
        {Enum.map(shapes, &Shape.moved(&1, partial)), gone + amount(partial), hit}
    end
  end

  defp furthest(_shapes, _part, _obstacles, low, _high, 0), do: low

  defp furthest(shapes, part, obstacles, low, high, tries) do
    middle = (low + high) / 2
    moved = Enum.map(shapes, &Shape.moved(&1, scale(part, middle)))

    if stopper(shapes, moved, part, obstacles),
      do: furthest(shapes, part, obstacles, low, middle, tries - 1),
      else: furthest(shapes, part, obstacles, middle, high, tries - 1)
  end

  defp scale({dx, dy}, share), do: {dx * share, dy * share}
  defp amount({dx, dy}) when dy == 0, do: dx
  defp amount({_dx, dy}), do: dy

  defp stopper(before, moved, part, obstacles) do
    side = crossing(part)

    solid_stopper(before, moved, side, Map.get(obstacles, :solids, [])) ||
      tile_stopper(before, moved, side, Map.get(obstacles, :tiles))
  end

  defp solid_stopper(before, moved, side, solids) do
    Enum.find_value(solids, fn {id, shape, one_way} ->
      if stops?(before, moved, shape, one_way, side), do: {:solid, id}
    end)
  end

  defp tile_stopper(_before, _moved, _side, nil), do: nil

  defp tile_stopper(before, moved, side, {size, rule}) do
    moved
    |> tiles_under(size)
    |> Enum.find_value(&tile_hit(before, moved, &1, size, rule.(&1), side))
  end

  defp tile_hit(_before, _moved, _tile, _size, nil, _side), do: nil

  defp tile_hit(before, moved, tile, size, found, side) do
    if tile_stops?(before, moved, tile, size, found, side), do: {:tile, tile}
  end

  defp tile_stops?(before, moved, {tx, ty}, size, rule, side) do
    square = Shape.new({:rectangle, size, size}, {tx * size, ty * size})
    sides = Map.get(rule, :sides, [])

    (side in sides and enters?(before, moved, square)) or
      Enum.any?(Map.get(rule, :shapes, []), fn {shape, one_way} ->
        stops?(before, moved, Shape.moved(shape, {tx * size, ty * size}), one_way, side)
      end)
  end

  defp stops?(before, moved, shape, nil, _side), do: enters?(before, moved, shape)

  defp stops?(before, moved, shape, one_way, side) when one_way == side,
    do: enters?(before, moved, shape)

  defp stops?(_before, _moved, _shape, _one_way, _side), do: false

  defp enters?(before, moved, shape),
    do: overlaps?(moved, shape) and not overlaps?(before, shape)

  defp overlaps?(shapes, other), do: Enum.any?(shapes, &Overlap.shapes?(&1, other))

  defp tiles_under(shapes, size) do
    shapes
    |> Enum.map(&Shape.bounds/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.flat_map(fn {left, top, right, bottom} ->
      for tx <- floor(left / size)..floor((right - 0.0001) / size)//1,
          ty <- floor(top / size)..floor((bottom - 0.0001) / size)//1,
          do: {tx, ty}
    end)
    |> Enum.uniq()
  end
end
