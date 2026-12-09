defmodule Cauldron.Hearth.Import.Doom do
  @moduledoc """
  A Doom-format level (`Cauldron2D.Sectors.Wad`) written into the game as a `space:
  :sectors` scene: its vertices, lines, sides and sectors as the sector editor's document
  under `priv/maps/` (`Cauldron2D.Easel.Sectors`), the wall textures and flats they name
  as a tile set of pictures of their own sizes packed into a sheet under `priv/art/`, its
  player starts as points, and its things as things of the kinds `:kinds` gives their
  types.

      {:ok, ["E1M1", "E1M2"]} = Cauldron.Hearth.Import.Doom.levels("maps/hangar.wad")
      {:ok, [{1, 1}, {3004, 4}]} = Cauldron.Hearth.Import.Doom.types("maps/hangar.wad", "E1M1")
      {:ok, plan} = Cauldron.Hearth.Import.Doom.plan(game, "maps/hangar.wad", "E1M1", module: Game.Hangar, kinds: %{3004 => Game.Guard})

  The map's units are the pictures' pixels, so a thing at Doom's `{x, y}` stands at
  `{x / tile, -y / tile}` tiles (`Cauldron.Project.Sectors`). Type 1 is the point
  `:start`, types 2 to 4 `:player_2` to `:player_4`, and type 11 the points
  `:deathmatch_1` on. Pictures a level names but its WAD lacks are drawn as none; the
  plan's report names them, and the things whose type no kind was given for.
  """

  alias Cauldron.Hearth.Game
  alias Cauldron.Hearth.Import.{Sheet, Source}
  alias Cauldron2D.Easel.Sectors, as: Document
  alias Cauldron2D.Sectors.Wad

  @sheet_columns 32

  @doc "The names of the WAD's levels, in order."
  @spec levels(Path.t()) :: {:ok, [String.t()]} | {:error, String.t()}
  def levels(path) do
    with {:ok, wad} <- wad(path), do: {:ok, Wad.levels(wad)}
  end

  @doc "Each thing type level `name` places, with how many, by type."
  @spec types(Path.t(), String.t()) :: {:ok, [{integer(), pos_integer()}]} | {:error, String.t()}
  def types(path, name) do
    with {:ok, wad} <- wad(path),
         {:ok, level} <- level(wad, name) do
      {:ok, level.things |> Enum.frequencies_by(& &1.type) |> Enum.sort()}
    end
  end

  @doc """
  The files that write level `name` of the WAD at `path` into `game` as scene `:module`
  (its pictures' tile set named after it with `Pictures`), each thing type in `:kinds`
  placed as that kind: the plan `Cauldron.Hearth.Import.write/3` takes.
  """
  @spec plan(Game.t(), Path.t(), String.t(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def plan(%Game{} = game, path, name, opts) do
    module = Keyword.fetch!(opts, :module)
    kinds = Keyword.get(opts, :kinds, %{})
    pictures_module = Module.concat([inspect(module) <> "Pictures"])
    short = module |> Module.split() |> List.last() |> Sheet.snake()
    tile = Sheet.tile_size(game.project)

    with {:ok, wad} <- wad(path),
         {:ok, level} <- level(wad, name) do
      {found, missing} = pictures(wad, level)
      names = tile_names(found)
      {placed, columns, rows} = packed(found, tile)
      sheet = "priv/art/#{short}_pictures.png"
      map = "priv/maps/#{short}.json"
      doc = document(level, names)

      tiles_text =
        tiles_source(
          pictures_module,
          sheet,
          tile,
          placed,
          names,
          "#{name} of #{Path.basename(path)}"
        )

      {points, things, unplaced} = things(level.things, kinds, tile)

      scene_text =
        scene_source(
          module,
          pictures_module,
          map,
          points,
          things,
          "#{name} of #{Path.basename(path)}"
        )

      with {:ok, tiles_text} <- Source.formatted(tiles_text, game),
           {:ok, scene_text} <- Source.formatted(scene_text, game) do
        {:ok,
         %{
           scene: %{file: Source.file_of(module), module: module, text: scene_text},
           tiles: %{
             file: Source.file_of(pictures_module),
             module: pictures_module,
             text: tiles_text
           },
           assets: [
             %{path: sheet, bytes: sheet_png(placed, columns, rows, tile)},
             %{path: map, bytes: Document.encode(doc)}
           ],
           report:
             ["#{map_size(found)} pictures packed into #{sheet}", "the map written to #{map}"] ++
               Enum.map(missing, &"the WAD has no picture named #{&1}; it is drawn as none") ++
               Enum.map(unplaced, fn {type, count} ->
                 "#{count} things of type #{type} were not placed: no kind was given for it"
               end)
         }}
      end
    end
  end

  defp wad(path) do
    case Wad.read(path) do
      {:ok, wad} -> {:ok, wad}
      {:error, reason} -> {:error, "#{Path.basename(path)}: #{inspect(reason)}"}
    end
  end

  defp level(wad, name) do
    case Wad.level(wad, name) do
      {:ok, level} -> {:ok, level}
      {:error, :no_level} -> {:error, "no level named #{name}"}
      {:error, :hexen_format} -> {:error, "#{name} is in Hexen's format, which is not read"}
    end
  end

  defp pictures(wad, level) do
    walls =
      for side <- level.sides,
          name <- [side.upper, side.middle, side.lower],
          name != nil,
          do: name

    flats =
      for sector <- level.sectors,
          name <- [sector.floor_picture, sector.ceiling_picture],
          name != nil,
          do: name

    wanted =
      Enum.map(Enum.uniq(walls), &{:wall, &1}) ++ Enum.map(Enum.uniq(flats), &{:flat, &1})

    Enum.reduce(wanted, {%{}, []}, fn {kind, name} = key, {found, missing} ->
      case read_picture(wad, kind, name) do
        {:ok, picture} -> {Map.put(found, key, picture), missing}
        :error -> {found, missing ++ [name]}
      end
    end)
  end

  defp read_picture(wad, :wall, name), do: Wad.texture(wad, name)
  defp read_picture(wad, :flat, name), do: Wad.flat(wad, name)

  defp tile_names(found) do
    walls = for {:wall, name} <- Map.keys(found), into: MapSet.new(), do: Sheet.snake(name)

    Map.new(Map.keys(found), fn
      {:wall, name} = key ->
        {key, Sheet.snake(name)}

      {:flat, name} = key ->
        {key,
         if(Sheet.snake(name) in walls, do: "flat_" <> Sheet.snake(name), else: Sheet.snake(name))}
    end)
  end

  defp packed(found, tile) do
    sized =
      found
      |> Enum.map(fn {key, {width, height, rgba}} ->
        {key, {width, height, rgba}, {cells(width, tile), cells(height, tile)}}
      end)
      |> Enum.sort_by(fn {key, _picture, {across, down}} -> {-down, -across, key} end)

    widest =
      sized
      |> Enum.map(fn {_key, _picture, {across, _down}} -> across end)
      |> Enum.max(fn -> 1 end)

    columns = max(@sheet_columns, widest)

    {placed, {_x, y, shelf}} =
      Enum.map_reduce(sized, {0, 0, 0}, fn {key, picture, {across, down}}, {x, y, shelf} ->
        {x, y, shelf} = if x + across > columns, do: {0, y + shelf, 0}, else: {x, y, shelf}
        {{key, picture, {x, y}}, {x + across, y, max(shelf, down)}}
      end)

    {placed, columns, max(y + shelf, 1)}
  end

  defp cells(pixels, tile), do: max(div(pixels + tile - 1, tile), 1)

  defp sheet_png(placed, columns, rows, tile) do
    {width, height} = {columns * tile, rows * tile}

    spans =
      for {_key, {picture_width, picture_height, rgba}, {column, row}} <- placed do
        %{
          left: column * tile,
          top: row * tile,
          width: picture_width,
          height: picture_height,
          rgba: rgba
        }
      end

    rgba =
      for y <- 0..(height - 1), into: <<>> do
        spans
        |> Enum.filter(&(y >= &1.top and y < &1.top + &1.height))
        |> Enum.sort_by(& &1.left)
        |> sheet_row(y, width)
      end

    FrenchCurve.Png.encode(width, height, rgba)
  end

  defp sheet_row(spans, y, width) do
    {row, filled} =
      Enum.reduce(spans, {[], 0}, fn span, {row, filled} ->
        gap = :binary.copy(<<0, 0, 0, 0>>, span.left - filled)
        part = binary_part(span.rgba, (y - span.top) * span.width * 4, span.width * 4)
        {[row, gap, part], span.left + span.width}
      end)

    IO.iodata_to_binary([row, :binary.copy(<<0, 0, 0, 0>>, width - filled)])
  end

  defp document(level, names) do
    picture = fn kind, name -> name && Map.get(names, {kind, name}) end
    vertices = level.vertices |> Enum.with_index(1) |> Map.new(fn {point, id} -> {id, point} end)

    sectors =
      level.sectors
      |> Enum.with_index(1)
      |> Map.new(fn {sector, id} ->
        {id,
         %{
           sector
           | floor_picture: picture.(:flat, sector.floor_picture),
             ceiling_picture: picture.(:flat, sector.ceiling_picture)
         }}
      end)

    sides = List.to_tuple(level.sides)

    side = fn
      nil ->
        nil

      index ->
        raw = elem(sides, index)

        %{
          sector: raw.sector + 1,
          upper: picture.(:wall, raw.upper),
          middle: picture.(:wall, raw.middle),
          lower: picture.(:wall, raw.lower),
          x_offset: raw.x_offset,
          y_offset: raw.y_offset
        }
    end

    lines =
      level.lines
      |> Enum.with_index(1)
      |> Enum.filter(fn {line, _id} -> line.front != nil end)
      |> Map.new(fn {line, id} ->
        {id,
         %{
           from: line.from + 1,
           to: line.to + 1,
           front: side.(line.front),
           back: side.(line.back),
           flags: line.flags,
           special: line.special,
           tag: line.tag
         }}
      end)

    next = Enum.max([map_size(vertices), map_size(sectors), length(level.lines)]) + 1
    %Document{grid: 8, vertices: vertices, sectors: sectors, lines: lines, next: next}
  end

  defp things(things, kinds, tile) do
    {starts, rest} = Enum.split_with(things, &(&1.type in [1, 2, 3, 4, 11]))
    at = fn thing -> {Float.round(thing.x / tile, 3), Float.round(-thing.y / tile, 3)} end

    points =
      starts
      |> Enum.sort_by(& &1.type)
      |> Enum.map_reduce(0, fn
        %{type: 11} = thing, count -> {{:"deathmatch_#{count + 1}", at.(thing)}, count + 1}
        %{type: 1} = thing, count -> {{:start, at.(thing)}, count}
        thing, count -> {{:"player_#{thing.type}", at.(thing)}, count}
      end)
      |> elem(0)
      |> Enum.uniq_by(&elem(&1, 0))

    {placed, unplaced} = Enum.split_with(rest, &Map.has_key?(kinds, &1.type))
    placed = Enum.map(placed, &{Map.fetch!(kinds, &1.type), at.(&1)})
    {points, placed, unplaced |> Enum.frequencies_by(& &1.type) |> Enum.sort()}
  end

  defp tiles_source(module, sheet, tile, placed, names, from) do
    lines =
      Enum.map_join(placed, "\n", fn {key, {width, height, rgba}, at} ->
        glyph = if elem(key, 0) == :wall, do: "#", else: "."

        picture =
          if {width, height} == {tile, tile},
            do: "",
            else: ", picture: #{inspect({width, height})}"

        "tile #{inspect(String.to_atom(Map.fetch!(names, key)))}, at: #{inspect(at)}#{picture}, glyph: #{inspect(glyph)}, color: #{inspect(Sheet.color(rgba))}"
      end)

    """
    defmodule #{inspect(module)} do
      @moduledoc #{inspect("The walls, floors and ceilings of #{from}, imported.")}

      use Cauldron.Tiles, sheet: #{inspect(sheet)}, size: #{tile}

    #{lines}
    end
    """
  end

  defp scene_source(module, pictures, map, points, things, from) do
    point_lines =
      Enum.map_join(points, "\n", fn {name, at} -> "point #{inspect(name)}, #{inspect(at)}" end)

    thing_lines =
      case things do
        [] ->
          ""

        things ->
          "layer :play do\n" <>
            Enum.map_join(things, "\n", fn {kind, at} ->
              "thing #{inspect(kind)}, at: #{inspect(at)}"
            end) <> "\nend"
      end

    """
    defmodule #{inspect(module)} do
      @moduledoc #{inspect("The level #{from}, imported.")}

      use Cauldron.Scene, space: :sectors

      sector_map #{inspect(map)}, pictures: #{inspect(pictures)}

    #{point_lines}

    #{thing_lines}
    end
    """
  end
end
