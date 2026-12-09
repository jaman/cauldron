defmodule Cauldron2D.Projection.RevealTest do
  @moduledoc """
  A revealed mover's silhouette covers exactly the part of it that something painted
  after it hides.
  """

  use ExUnit.Case, async: true

  alias Cauldron2D.Projection.{Canvas, Reveal}
  alias FrenchCurve.Raster

  defp solid(width, height, {red, green, blue}),
    do:
      Canvas.stamp(%{
        width: width,
        height: height,
        rgba: :binary.copy(<<red, green, blue, 255>>, width * height)
      })

  defp pixel(raster, x, y) do
    <<red, green, blue, _alpha>> = binary_part(Raster.to_rgba_binary(raster), (y * 10 + x) * 4, 4)
    {red, green, blue}
  end

  test "the silhouette is the overlap of the mover and the wall in front of it" do
    reveal = Reveal.new(style: :silhouette, color: {255, 255, 255}, opacity: 1.0)

    raster =
      Canvas.new(10, 8, {0, 0, 0})
      |> Canvas.deferred()
      |> Reveal.held(reveal)
      |> Reveal.paint(:revealed, solid(4, 4, {200, 0, 0}), {2, 2})
      |> Reveal.paint(:wall, solid(3, 6, {0, 0, 200}), {4, 0})
      |> Reveal.silhouettes()
      |> Canvas.to_raster()

    for x <- 4..5, y <- 2..5, do: assert(pixel(raster, x, y) == {255, 255, 255})
    for x <- 2..3, y <- 2..5, do: assert(pixel(raster, x, y) == {200, 0, 0})
    for y <- 0..5, do: assert(pixel(raster, 6, y) == {0, 0, 200})
    for x <- 4..5, y <- 0..1, do: assert(pixel(raster, x, y) == {0, 0, 200})
  end
end
