defmodule Greenware.Art.Draw do
  @moduledoc "`Cauldron2D.Shapes`, drawing in 640 by 360 design units onto the 2x frame."

  alias Cauldron2D.Shapes

  @k 2

  def fill_rect(raster, {x1, y1}, {x2, y2}, color),
    do: Shapes.fill_rect(raster, {x1 * @k, y1 * @k}, {x2 * @k, y2 * @k}, color)

  def rect(raster, {x1, y1}, {x2, y2}, color),
    do: Shapes.rect(raster, {x1 * @k, y1 * @k}, {x2 * @k, y2 * @k}, color)

  def fill_circle(raster, {x, y}, radius, color),
    do: Shapes.fill_circle(raster, {x * @k, y * @k}, radius * @k, color)

  def circle(raster, {x, y}, radius, color),
    do: Shapes.circle(raster, {x * @k, y * @k}, radius * @k, color)

  def line(raster, {x1, y1}, {x2, y2}, color),
    do: Shapes.line(raster, {x1 * @k, y1 * @k}, {x2 * @k, y2 * @k}, color)

  def polyline(raster, points, color),
    do: Shapes.polyline(raster, Enum.map(points, fn {x, y} -> {x * @k, y * @k} end), color)

  def fill_polygon(raster, points, color),
    do: Shapes.fill_polygon(raster, Enum.map(points, fn {x, y} -> {x * @k, y * @k} end), color)
end
