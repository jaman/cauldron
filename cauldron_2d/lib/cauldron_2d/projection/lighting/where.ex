defmodule Cauldron2D.Projection.Lighting.Where do
  @moduledoc """
  What each pixel of a picture shows, for lighting it: four bytes a pixel, held as a
  `Cauldron2D.Projection.Canvas` under the picture canvas's `:where` key and painted with
  the same stamps.

  A pixel is `<<code, value::16, 255>>`. `code` is the surface, as
  `Cauldron2D.Projection.Lighting.Shade` lists the codes, and `value` is in 256ths: the
  height of the point in stories, for a projection whose rays start on the ground, or its
  depth along the ray, for one whose rays start at an eye. The last byte is always `255`
  where something is drawn, so a where-image cut into a stamp has exactly the runs of the
  picture it was drawn beside.
  """

  alias Cauldron2D.Projection.Canvas

  @most 65_535
  @highest @most / 256

  @type surface :: :none | :flat | :top | :east | :west | :south | :north | :upright

  @doc "The four bytes for a pixel showing `surface` at `value`."
  @spec pixel(surface(), number()) :: binary()
  def pixel(:none, _value), do: <<0, 0, 0, 0>>

  def pixel(surface, value), do: <<code(surface), encoded(value)::16, 255>>

  defp code(:flat), do: 1
  defp code(:top), do: 2
  defp code(:east), do: 3
  defp code(:west), do: 4
  defp code(:south), do: 5
  defp code(:north), do: 6
  defp code(:upright), do: 7

  defp encoded(value) when value <= 0, do: 0
  defp encoded(value) when value >= @highest, do: @most
  defp encoded(value), do: round(value * 256)

  @doc """
  `canvas` given a where-canvas of its own size whose every pixel shows the top of its
  tile seen as the ground, for a projection that paints only what stands above the
  ground. Tiles that are not there are left unlit by the lighting itself.
  """
  @spec grounded(Canvas.t()) :: Canvas.t()
  def grounded(%{width: width, height: height} = canvas) do
    row = :binary.copy(pixel(:flat, 0), width)

    Map.put(canvas, :where, %{
      width: width,
      height: height,
      rows: Map.new(0..(height - 1)//1, &{&1, row})
    })
  end

  @doc "`where_stamp` painted into `canvas`'s where-canvas, where it has one."
  @spec paint(map(), Canvas.stamp(), {integer(), integer()}) :: map()
  def paint(%{where: where} = canvas, where_stamp, at),
    do: %{canvas | where: Canvas.paint(where, where_stamp, at)}

  def paint(canvas, _where_stamp, _at), do: canvas

  @doc """
  The where-image beside `image`: every pixel `image` draws (alpha `128` and up) showing
  what `what.(x, y)` answers, a `{surface, value}`, and the rest nothing.
  """
  @spec beside(Canvas.image(), (non_neg_integer(), non_neg_integer() -> {surface(), number()})) ::
          Canvas.image()
  def beside(%{width: width, height: height, rgba: rgba}, what) do
    where =
      for y <- 0..(height - 1)//1, x <- 0..(width - 1)//1, into: <<>> do
        case binary_part(rgba, (y * width + x) * 4, 4) do
          <<_, _, _, alpha>> when alpha >= 128 ->
            {surface, value} = what.(x, y)
            pixel(surface, value)

          _clear ->
            <<0, 0, 0, 0>>
        end
      end

    %{width: width, height: height, rgba: where}
  end

  @doc """
  The where-image beside `image`, an upright picture standing `base` stories up with its
  foot `foot` pixels from its top, `lift` pixels to a story.
  """
  @spec upright(Canvas.image(), number(), number(), number()) :: Canvas.image()
  def upright(image, foot, lift, base \\ 0),
    do: beside(image, fn _x, y -> {:upright, base + max(0.0, (foot - y - 0.5) / lift)} end)

  @doc "The where-image showing one `surface` at one `value` beside every pixel `image` draws."
  @spec even(Canvas.image(), surface(), number()) :: Canvas.image()
  def even(image, surface, value), do: beside(image, fn _x, _y -> {surface, value} end)

  @doc "The where-stamp showing one `surface` at one `value` beside every run of `stamp`."
  @spec even_stamp(Canvas.stamp(), surface(), number()) :: Canvas.stamp()
  def even_stamp(%{runs: runs} = stamp, surface, value) do
    shown = pixel(surface, value)

    runs = for {y, x, run} <- runs, do: {y, x, :binary.copy(shown, div(byte_size(run), 4))}
    %{stamp | runs: runs, packed: Canvas.packed(runs)}
  end
end
