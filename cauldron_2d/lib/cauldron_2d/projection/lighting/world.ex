defmodule Cauldron2D.Projection.Lighting.World do
  @moduledoc """
  What the lighting of one picture knows about the world: for a box of tiles, how many
  stories stand on each, which tiles are not there, and the ambient light of each.

      world = World.build(atlas, &MyGame.cell/1, {0, 0, 31, 23}, {40, 48, 90}, true)

  A tile's stories are the heights of its standing arts added up, as the projections
  stack them. The ambient light is one color for every tile or a function from a tile to
  its color; `blend` true reads it between tile centers, so neighboring regions fade
  into each other, and false gives each tile its own.
  """

  alias Cauldron2D.Atlas

  @enforce_keys [:left, :top, :width, :height, :heights, :ambient, :blend]
  defstruct [:left, :top, :width, :height, :heights, :ambient, :blend]

  @type ambient :: {byte(), byte(), byte()} | ({integer(), integer()} -> {byte(), byte(), byte()})
  @type t :: %__MODULE__{
          left: integer(),
          top: integer(),
          width: pos_integer(),
          height: pos_integer(),
          heights: binary(),
          ambient: binary() | {float(), float(), float()},
          blend: boolean()
        }

  @missing 255
  @tallest 254

  @doc """
  The world over `{left, top, right, bottom}`, tiles inclusive, as `cell` answers for it.
  """
  @spec build(
          Atlas.t(),
          ({integer(), integer()} -> term()),
          {integer(), integer(), integer(), integer()},
          ambient(),
          boolean()
        ) :: t()
  def build(atlas, cell, {left, top, right, bottom}, ambient, blend) do
    width = right - left + 1
    height = bottom - top + 1
    stories = %{}

    {heights, _stories} =
      for y <- top..bottom//1, x <- left..right//1, reduce: {[], stories} do
        {acc, known} ->
          {value, known} = stories_of(cell.({x, y}), atlas, known)
          {[value | acc], known}
      end

    %__MODULE__{
      left: left,
      top: top,
      width: width,
      height: height,
      heights: heights |> Enum.reverse() |> :binary.list_to_bin(),
      ambient: ambient_of(ambient, {left, top, right, bottom}),
      blend: blend
    }
  end

  defp stories_of(:void, _atlas, known), do: {@missing, known}

  defp stories_of({base, overlays, _tint}, atlas, known) do
    Enum.reduce([base | overlays], {0, known}, fn art, {total, known} ->
      case Map.fetch(known, art) do
        {:ok, height} ->
          {min(@tallest, total + height), known}

        :error ->
          height = Atlas.entry(atlas, art).height
          {min(@tallest, total + height), Map.put(known, art, height)}
      end
    end)
  end

  defp stories_of(_other, _atlas, known), do: {@missing, known}

  defp ambient_of({red, green, blue}, _box), do: {red / 255, green / 255, blue / 255}

  defp ambient_of(color_at, {left, top, right, bottom}) when is_function(color_at, 1) do
    for y <- top..bottom//1, x <- left..right//1, into: <<>> do
      {red, green, blue} = color_at.({x, y})
      <<red, green, blue>>
    end
  end

  @doc "The world as `Cauldron2D.Projection.Lighting.Native` takes it."
  @spec encode(t()) :: tuple()
  def encode(%__MODULE__{} = world),
    do:
      {world.left, world.top, world.width, world.height, world.heights, world.ambient,
       if(world.blend, do: 1, else: 0)}

  @doc "The stories standing on tile `{x, y}`, `0` for a tile outside the box or not there."
  @spec stories(t(), integer(), integer()) :: non_neg_integer()
  def stories(world, x, y) do
    case raw(world, x, y) do
      @missing -> 0
      value -> value
    end
  end

  @doc "Whether tile `{x, y}` is in the box and is not there."
  @spec missing?(t(), integer(), integer()) :: boolean()
  def missing?(world, x, y), do: raw(world, x, y) == @missing

  defp raw(%__MODULE__{left: left, top: top, width: width, height: height}, x, y)
       when x < left or y < top or x >= left + width or y >= top + height,
       do: 0

  defp raw(world, x, y),
    do: :binary.at(world.heights, (y - world.top) * world.width + x - world.left)

  @doc "The ambient light at world point `{x, y}`, each channel `0.0..1.0`."
  @spec ambient_at(t(), float(), float()) :: {float(), float(), float()}
  def ambient_at(%__MODULE__{ambient: {_red, _green, _blue} = constant}, _x, _y), do: constant

  def ambient_at(%__MODULE__{blend: false} = world, x, y) do
    column = clamp(floor(x) - world.left, 0, world.width - 1)
    row = clamp(floor(y) - world.top, 0, world.height - 1)

    {channel(world, column, row, 0), channel(world, column, row, 1),
     channel(world, column, row, 2)}
  end

  def ambient_at(world, x, y) do
    gx = x - world.left - 0.5
    gy = y - world.top - 0.5
    x0 = :math.floor(gx)
    y0 = :math.floor(gy)
    fx = gx - x0
    fy = gy - y0
    c0 = clamp(trunc(x0), 0, world.width - 1)
    c1 = clamp(trunc(x0) + 1, 0, world.width - 1)
    r0 = clamp(trunc(y0), 0, world.height - 1)
    r1 = clamp(trunc(y0) + 1, 0, world.height - 1)

    {blended(world, {c0, c1, r0, r1}, {fx, fy}, 0), blended(world, {c0, c1, r0, r1}, {fx, fy}, 1),
     blended(world, {c0, c1, r0, r1}, {fx, fy}, 2)}
  end

  defp blended(world, {c0, c1, r0, r1}, {fx, fy}, index) do
    a = channel(world, c0, r0, index)
    b = channel(world, c1, r0, index)
    c = channel(world, c0, r1, index)
    d = channel(world, c1, r1, index)
    upper = a + (b - a) * fx
    lower = c + (d - c) * fx
    upper + (lower - upper) * fy
  end

  defp channel(world, column, row, index),
    do: :binary.at(world.ambient, (row * world.width + column) * 3 + index) / 255

  defp clamp(value, low, high), do: value |> max(low) |> min(high)
end
