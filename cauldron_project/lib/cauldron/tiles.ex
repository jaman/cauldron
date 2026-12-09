defmodule Cauldron.Tiles do
  @moduledoc """
  A tile set: tiles cut from a sheet, each with how it blocks what moves, its own
  shapes, an animation, standing faces, and the tile data the set declares.

      defmodule Emberwick.Tiles do
        use Cauldron.Tiles, sheet: "priv/art/tiles.pic", size: 32

        data :terrain, :text
        data :lane, :boolean

        tile :grass, at: {0, 0}, terrain: "grass", glyph: ",", color: "#4f7a3a"
        tile :cobble, at: {1, 0}, terrain: "stone", glyph: ".", color: "#8a8478"
        tile :wall, at: {2, 0}, solid: true, glyph: "#", color: "#6b5a4a"
        tile :water, at: {3, 0}, frames: [{3, 0}, {4, 0}], ms: 300, passable: []
      end

  ## `use Cauldron.Tiles`

    * `:sheet` — a `.pic` or `.png` under the project's `priv/`. Required
    * `:size` — a tile's width and height in the sheet's pixels, `32` or `{32, 32}`;
      tiles are square. Required

  ## `tile name, options`

    * `:at` — the tile's column and row on the sheet. Required
    * `:solid` — `true` blocks a body entering the tile from any side
    * `:one_way` — the one side that blocks a body entering through it, such as `:top`
      for a platform landed on from above
    * `:passable` — the sides a body may enter through; the others block
    * `:shapes` — shapes of the tile's own, as `Cauldron.Art`'s frames give them, in
      the tile's pixels
    * `:frames`, `:ms` — the sheet places shown in turn, and how long each shows
    * `:glyph`, `:color` — what a terminal drawing glyphs shows
    * `:height`, `:faces` — how many stories the tile stands, and its faces as sheet
      places (`top: {0, 3}, side: {1, 3}`), for the isometric and first-person views
    * `:terrains` — which terrain lies at each edge and corner (`top:`, `top_right:`,
      `right:`, … `top_left:`), for a terrain brush
    * `:picture` — `{width, height}` in the sheet's pixels: the tile's picture is that
      much of the sheet from its place's top left, for a sector map's walls, floors and
      ceilings of any size (`Cauldron.Project.Sectors`). A plane scene's map cannot place
      such a tile
    * any data the set declares with `data/2`

  The engine gives tile data no meaning: rules read it with
  `Cauldron.Rules.Values.tile_data/3` and `on_tile?/4`.
  """

  alias Cauldron.Project.{Declare, Type}

  @sides [:top, :bottom, :left, :right]
  @options [
    :at,
    :solid,
    :one_way,
    :passable,
    :shapes,
    :frames,
    :ms,
    :glyph,
    :color,
    :height,
    :faces,
    :terrains,
    :picture
  ]

  defmacro __using__(opts) do
    sheet =
      Keyword.get(opts, :sheet) || Declare.fail!(__CALLER__, "use Cauldron.Tiles needs sheet:")

    size =
      case Keyword.get(opts, :size) do
        size when is_integer(size) and size > 0 ->
          size

        {size, size} when is_integer(size) and size > 0 ->
          size

        other ->
          Declare.fail!(
            __CALLER__,
            "tiles are square: size: 32 or {32, 32}, got: #{inspect(other)}"
          )
      end

    Declare.check!(
      String.starts_with?(sheet, "priv/"),
      __CALLER__,
      "a tile sheet lies under priv/, got: #{inspect(sheet)}"
    )

    path = Path.join(File.cwd!(), sheet)
    Declare.check!(File.exists?(path), __CALLER__, "no tile sheet #{path}")

    quote do
      import Cauldron.Tiles, only: [tile: 2, data: 2]

      import Cauldron.Art,
        only: [
          box: 1,
          circle: 2,
          capsule: 3,
          polygon: 1,
          solid: 1,
          solid: 2,
          sensor: 1,
          sensor: 2
        ]

      Module.register_attribute(__MODULE__, :cauldron_tiles, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_data, accumulate: true)
      @external_resource unquote(path)
      @cauldron_sheet unquote(sheet)
      @cauldron_size unquote(size)
      @cauldron_app Mix.Project.config()[:app]
      @before_compile Cauldron.Tiles
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __cauldron__(:role), do: :tiles
      def __cauldron__(:tiles), do: @cauldron_tiles |> Enum.reverse() |> Map.new(&{&1.name, &1})
      def __cauldron__(:order), do: @cauldron_tiles |> Enum.reverse() |> Enum.map(& &1.name)
      def __cauldron__(:data), do: @cauldron_data |> Enum.reverse() |> Map.new()
      def __cauldron__(:sheet), do: @cauldron_sheet
      def __cauldron__(:size), do: @cauldron_size
      def __cauldron__(:app), do: @cauldron_app
    end
  end

  @doc "Declares tile data: a field every tile may give, of a `Cauldron.Project.Type`."
  defmacro data(name, type) do
    line = __CALLER__.line

    quote do
      Cauldron.Tiles.__data__(
        __MODULE__,
        unquote(name),
        unquote(type),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "Declares a tile."
  defmacro tile(name, opts) do
    line = __CALLER__.line

    quote do
      Cauldron.Tiles.__tile__(
        __MODULE__,
        unquote(name),
        unquote(opts),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "The atlas name of tile `name` of tile set `module`."
  @spec key(module(), atom()) :: {module(), atom()}
  def key(module, name), do: {module, name}

  @doc """
  How tile `name` of `tiles` blocks what moves, as `Cauldron2D.Shape.Move` takes a tile:
  `nil` when it blocks nothing.
  """
  @spec rule(module(), atom()) :: Cauldron2D.Shape.Move.tile_rule()
  def rule(module, name) do
    tile = Map.fetch!(module.__cauldron__(:tiles), name)

    if tile.sides == [] and tile.shapes == [],
      do: nil,
      else: %{
        sides: tile.sides,
        shapes: Enum.map(tile.shapes, &{Cauldron2D.Shape.new(&1.form, {0, 0}), &1.one_way})
      }
  end

  @doc """
  `atlas` with every tile of `module`: its picture cut from the sheet, under
  `key(module, name)`.
  """
  @spec put(Cauldron2D.Atlas.t(), module()) :: Cauldron2D.Atlas.t()
  def put(atlas, module) do
    "priv/" <> under = module.__cauldron__(:sheet)
    path = Path.join(:code.priv_dir(module.__cauldron__(:app)), under)
    size = module.__cauldron__(:size)
    cells = sheet_cells(path, size)

    Enum.reduce(module.__cauldron__(:order), atlas, fn name, acc ->
      tile = Map.fetch!(module.__cauldron__(:tiles), name)
      frames = Enum.map(tile.frames, &frame!(cells, &1, tile.picture, size, name))

      Cauldron2D.Atlas.put(acc, key(module, name), frames,
        glyph: tile.glyph,
        color: tile.color,
        fps: max(1, round(1000 / tile.ms)),
        height: tile.height,
        faces: Map.new(tile.faces, fn {face, place} -> {face, cell!(cells, place, name)} end)
      )
    end)
  end

  @doc false
  def __data__(module, name, type, at) do
    Declare.check!(
      is_atom(name) and name not in @options,
      at,
      "tile data cannot be named #{inspect(name)}"
    )

    Declare.check!(Type.type?(type), at, "#{inspect(type)} is not a type")
    Module.put_attribute(module, :cauldron_data, {name, type})
  end

  @doc false
  def __tile__(module, name, opts, at) do
    Declare.check!(is_atom(name), at, "a tile is named by an atom, got: #{inspect(name)}")

    place =
      Keyword.get(opts, :at) || Declare.fail!(at, "tile #{inspect(name)} needs at: {column, row}")

    declared = module |> Module.get_attribute(:cauldron_data) |> Map.new()
    data = Keyword.drop(opts, @options)

    for {field, value} <- data do
      type =
        Map.get(declared, field) ||
          Declare.fail!(at, "tile data #{inspect(field)} is not declared with data/2")

      Declare.check!(
        Type.valid?(type, value),
        at,
        "tile data #{inspect(field)} is #{Type.describe(type)}, got: #{inspect(value)}"
      )
    end

    Module.put_attribute(module, :cauldron_tiles, %{
      name: name,
      frames: Keyword.get(opts, :frames, [place]),
      ms: Keyword.get(opts, :ms, 1000),
      sides: sides(opts, at),
      shapes: tile_shapes(Keyword.get(opts, :shapes, []), at),
      glyph: glyph(Keyword.get(opts, :glyph, String.slice(Atom.to_string(name), 0, 1))),
      color: color(Keyword.get(opts, :color, {128, 128, 128})),
      height: Keyword.get(opts, :height, 0),
      faces: Keyword.get(opts, :faces, []),
      terrains: Keyword.get(opts, :terrains, []),
      picture: picture(Keyword.get(opts, :picture), name, at),
      data: Map.new(data)
    })
  end

  defp picture(nil, _name, _at), do: nil

  defp picture({width, height} = size, _name, _at)
       when is_integer(width) and is_integer(height) and width > 0 and height > 0,
       do: size

  defp picture(other, name, at),
    do:
      Declare.fail!(
        at,
        "tile #{inspect(name)}'s picture: is {width, height} in pixels, got: #{inspect(other)}"
      )

  defp sides(opts, at) do
    cond do
      Keyword.get(opts, :solid, false) ->
        @sides

      side = Keyword.get(opts, :one_way) ->
        Declare.check!(side in @sides, at, "one_way: is one of #{inspect(@sides)}")
        [side]

      passable = Keyword.get(opts, :passable) ->
        Declare.check!(
          Enum.all?(passable, &(&1 in @sides)),
          at,
          "passable: lists sides of #{inspect(@sides)}"
        )

        @sides -- passable

      true ->
        []
    end
  end

  defp tile_shapes(list, at) do
    Enum.map(list, fn
      {role, form} when role in [:solid, :sensor] ->
        %{role: role, form: form, name: nil, layers: nil, one_way: nil}

      {name, %{role: _} = shape} ->
        %{shape | name: name}

      other ->
        Declare.fail!(
          at,
          "a tile shape is solid: form or name: solid(form), got: #{inspect(other)}"
        )
    end)
  end

  defp glyph(text),
    do: if(String.length(text) == 1, do: text <> " ", else: String.slice(text, 0, 2))

  defp color("#" <> hex) do
    <<r, g, b>> = Base.decode16!(hex, case: :mixed)
    {r, g, b}
  end

  defp color(rgb), do: rgb

  defp sheet_cells(path, size) do
    raster =
      case Path.extname(path) do
        ".pic" -> path |> File.read!() |> Linocut.Pic.frames() |> elem(1) |> hd()
        _png -> path |> Cauldron2D.Picture.load() |> elem(1)
      end

    {width, height} = Cauldron2D.Raster.dimensions(raster)
    columns = div(width, size)
    frames = Cauldron2D.Picture.frames(raster, {size, size})
    %{columns: columns, rows: div(height, size), frames: List.to_tuple(frames), raster: raster}
  end

  defp frame!(cells, place, nil, _size, name), do: cell!(cells, place, name)

  defp frame!(%{raster: raster}, {column, row}, {width, height}, size, name) do
    {sheet_width, sheet_height} = Cauldron2D.Raster.dimensions(raster)
    {left, top} = {column * size, row * size}

    if left + width <= sheet_width and top + height <= sheet_height,
      do: Cauldron2D.Raster.crop(raster, {left, top}, {width, height}),
      else:
        raise(
          ArgumentError,
          "tile #{inspect(name)}'s picture of #{width} by #{height} at #{inspect({column, row})} runs past the sheet"
        )
  end

  defp cell!(%{columns: columns, rows: rows, frames: frames}, {column, row}, name) do
    if column < columns and row < rows,
      do: elem(frames, row * columns + column),
      else:
        raise(
          ArgumentError,
          "tile #{inspect(name)} is at #{inspect({column, row})}, outside the sheet"
        )
  end
end
