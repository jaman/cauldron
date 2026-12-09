defmodule Cauldron.Project.Sectors do
  @moduledoc """
  A `space: :sectors` scene (`Cauldron.Scene`): a sector map made in the sector editor
  (`Cauldron2D.Easel.Sectors`, saved as its JSON document under `priv/`), walked in
  first person (`Cauldron2D.Sectors.View`) and moved through by the sector engine
  (`Cauldron2D.Sectors.Move`).

      scene: sector_map "priv/maps/cellar.json", pictures: Emberwick.Tiles

  The map's units are the art's pixels: a thing at `{x, y}` tiles stands at
  `{x * tile, 0.0 - y * tile}` on the map, whose `+y` is up. Walls, floors and ceilings are
  pictures of the tile set named by the map's picture names; things are drawn as their
  art's front pose. Every picture is matched to the editor's palette of sixteen hues in
  sixteen shades.
  """

  alias Cauldron.Project.{Assets, World}
  alias Cauldron2D.Easel.SectorArt
  alias Cauldron2D.Easel.Sectors, as: Document
  alias Cauldron2D.Sectors.{Blockmap, Frame, Light, Move, Pictures, View}

  @eye 0.6
  @radius 0.25

  @type level :: %{
          map: Cauldron2D.Sectors.Map.t(),
          blockmap: Blockmap.t(),
          palette: binary(),
          pictures: Pictures.t(),
          sprites: %{term() => non_neg_integer()},
          tile: pos_integer()
        }

  @doc "The level of a sectors scene, built once and kept."
  @spec level(module(), module()) :: level()
  def level(project, scene) do
    case :persistent_term.get({__MODULE__, scene}, nil) do
      nil -> build(project, scene)
      level -> level
    end
  end

  @doc "Drops the kept level of `scene`, so its next use builds it again from its map and art."
  @spec forget(module()) :: :ok
  def forget(scene) do
    :persistent_term.erase({__MODULE__, scene})
    :ok
  end

  @doc "`thing` moved by `{dx, dy}` tiles through the sector map, sliding along walls, and what stopped it."
  @spec move(World.t(), map(), {number(), number()}) :: {map(), %{x: term(), y: term()}}
  def move(world, thing, {dx, dy}) do
    level = level(world.project, world.scene)
    tile = level.tile
    {x, y} = thing.at
    body = %{x: x * tile, y: 0.0 - y * tile, z: 0.0, radius: @radius * tile, height: tile * 1.0}
    physics = %{map: level.map, blockmap: level.blockmap, sectors: level.map.sectors}
    momentum = {dx * tile, 0.0 - dy * tile}

    moved =
      case Move.try(physics, body, {body.x + elem(momentum, 0), body.y + elem(momentum, 1)}) do
        {:ok, moved} -> moved
        {:blocked, _why} -> physics |> Move.slide(body, momentum) |> elem(0)
      end

    at = {moved.x / tile, 0.0 - moved.y / tile}
    blocked = if moved.x == body.x and moved.y == body.y and {dx, dy} != {0, 0}, do: {:wall, nil}
    {%{thing | at: at}, %{x: blocked, y: blocked}}
  end

  @doc """
  The first-person picture of `view` (a `Cauldron.Project.View`) `{width, height}`
  pixels, seen from the player's thing, turned by `heading` radians.
  """
  @spec picture(map(), {pos_integer(), pos_integer()}, number()) :: FrenchCurve.Raster.t()
  def picture(view, {width, height}, heading) do
    level = level(view.project, view.scene)
    tile = level.tile
    {x, y} = (view.me && view.me.at) || view.focus
    sector = Cauldron2D.Sectors.Map.sector_at(level.map, {x * tile, 0.0 - y * tile})
    floor = elem(level.map.sectors, sector).floor

    eye = %{
      x: x * tile,
      y: 0.0 - y * tile,
      z: floor + @eye * tile,
      angle: -heading,
      sectors: level.map.sectors,
      sides: level.map.sides,
      things: sprites(view, level)
    }

    frame = Frame.new(width, height) |> Frame.fill(0)
    %{frame: frame} = View.render(frame, level.pictures, level.map, eye)
    Frame.to_raster(frame, level.palette)
  end

  defp sprites(view, level) do
    tile = level.tile

    for thing <- view.things,
        thing.id != (view.me && view.me.thing),
        id = Map.get(level.sprites, Cauldron2D.Art.key(thing.art, thing.picture)),
        id != nil do
      {x, y} = thing.at
      sector = Cauldron2D.Sectors.Map.sector_at(level.map, {x * tile, 0.0 - y * tile})

      %{
        x: x * tile,
        y: 0.0 - y * tile,
        z: elem(level.map.sectors, sector).floor,
        sector: sector,
        picture: id
      }
    end
  end

  defp build(project, scene) do
    {file, opts} = scene.__cauldron__(:sector_map)
    tiles = Keyword.fetch!(opts, :pictures)
    tile = Assets.tile(project)
    "priv/" <> under = file
    path = Path.join(:code.priv_dir(project.__cauldron__(:project).app), under)
    {:ok, doc} = Document.load(path)
    palette = SectorArt.get().palette
    colors = palette_colors(palette)
    atlas = Cauldron2D.Atlas.fetch(Assets.install(project))

    walls =
      for {name, _tile} <- tiles.__cauldron__(:tiles) do
        sprite = Cauldron2D.Atlas.entry(atlas, Cauldron.Tiles.key(tiles, name)).sprite
        {Atom.to_string(name), indexed(sprite, colors, false)}
      end

    things =
      for {art_name, art} <- Assets.get(project).arts,
          index <- 0..(Cauldron2D.Art.picture_count(art) - 1)//1 do
        sprite = Cauldron2D.Atlas.entry(atlas, Cauldron2D.Art.key(art_name, index)).sprite
        {Cauldron2D.Art.key(art_name, index), indexed(sprite, colors, true)}
      end

    named = walls ++ things
    names = named |> Enum.with_index() |> Map.new(fn {{name, _}, id} -> {name, id} end)
    {:ok, map} = Document.to_map(doc, &Map.get(names, &1))

    level = %{
      map: map,
      blockmap: Blockmap.build(map),
      palette: palette,
      pictures: Pictures.new(named, Light.tables(palette)),
      sprites:
        for(
          {{art, index}, _} <- things,
          into: %{},
          do: {{art, index}, Map.fetch!(names, {art, index})}
        ),
      tile: tile
    }

    :persistent_term.put({__MODULE__, scene}, level)
    level
  end

  defp palette_colors(palette), do: for(<<r, g, b <- palette>>, do: {r, g, b}) |> List.to_tuple()

  defp indexed(sprite, colors, masked) do
    {width, height} = {sprite.width, sprite.height}
    rgba = Cauldron2D.Raster.to_rgba_binary(sprite.raster)

    columns = by_column(rgba, width, height, &column_pixel(&1, colors))
    mask = if masked, do: by_column(rgba, width, height, &mask_pixel/1)
    %{width: width, height: height, pixels: columns, mask: mask}
  end

  defp by_column(rgba, width, height, pixel) do
    for x <- 0..(width - 1), y <- 0..(height - 1), into: <<>> do
      pixel.(binary_part(rgba, (y * width + x) * 4, 4))
    end
  end

  defp column_pixel(<<_r, _g, _b, a>>, _colors) when a < 128, do: <<0>>
  defp column_pixel(<<r, g, b, _a>>, colors), do: <<nearest(colors, {r, g, b})>>

  defp mask_pixel(<<_r, _g, _b, a>>) when a < 128, do: <<0>>
  defp mask_pixel(_pixel), do: <<1>>

  defp nearest(colors, {r, g, b}) do
    0..(tuple_size(colors) - 1)
    |> Enum.min_by(fn index ->
      {pr, pg, pb} = elem(colors, index)
      (pr - r) * (pr - r) + (pg - g) * (pg - g) + (pb - b) * (pb - b)
    end)
  end
end
