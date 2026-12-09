defmodule Cauldron.Hearth.Import.Source do
  @moduledoc """
  The source of an imported level's scene module, and of the tile set module its packed
  tiles make (`Cauldron.Hearth.Import.Sheet`).

      Cauldron.Hearth.Import.Source.scene(level, Cave.Deep, tiles: Cave.DeepTiles, names: names, kinds: kinds)
      Cauldron.Hearth.Import.Source.tiles(Cave.DeepTiles, "priv/art/deep_tiles.png", 32, packed.tiles, "deep.ldtk")

  Each distinct tile of the level's layers gets one map character, the same in every
  layer: a layer's own `chars` (`%{cell => character}`) where it gives one, then letters,
  digits, punctuation, and Greek and Cyrillic letters. A thing whose name matches a kind
  (`kinds`, by its name without case or underscores) is placed as a thing of that kind
  with the fields the kind has properties for; any other becomes a zone when it has a
  `box`, or a point. The report names everything that was not carried over.
  """

  alias Cauldron.Hearth.Format
  alias Cauldron.Hearth.Import.{Level, Sheet}

  @ascii ~c"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!$%&*+-./:;<=>?@^|~#"
  @greek Enum.to_list(0x03B1..0x03C9) -- [0x03C2]
  @cyrillic Enum.to_list(0x0430..0x044F)
  @letters Enum.map(@ascii ++ @greek ++ @cyrillic, &<<&1::utf8>>)

  @doc """
  The scene module's source and what was not carried over. Options: `:tiles`, the tile
  set module the cells name; `:names`, each cell's tile name (for cells from sheets);
  `:kinds`, the game's kind modules.
  """
  @spec scene(Level.t(), module(), keyword()) ::
          {:ok, String.t(), [String.t()]} | {:error, String.t()}
  def scene(%Level{} = level, module, opts) do
    tiles = Keyword.fetch!(opts, :tiles)
    names = Keyword.get(opts, :names, %{})
    kinds = Keyword.get(opts, :kinds, [])

    with {:ok, chars} <- chars(level) do
      {placed, points, zones, report} = things(level.things, kinds)

      body =
        [
          "use Cauldron.Scene, space: :plane",
          "size #{inspect(level.size)}",
          Enum.map_join(level.points ++ points, "\n", &point/1),
          Enum.map_join(level.layers, "\n\n", &tile_layer(&1, tiles, chars, names)),
          Enum.map_join(level.regions, "\n\n", &region_layer/1),
          things_layer(placed),
          zones_layer(level.zones ++ zones)
        ]
        |> Enum.reject(&(&1 == ""))
        |> Enum.join("\n\n")

      source = """
      defmodule #{inspect(module)} do
        @moduledoc #{inspect("The level #{level.name}, imported.")}

      #{indent(body)}
      end
      """

      {:ok, source, report}
    end
  end

  @doc "The tile set module's source for `tiles` packed into the sheet at `sheet` (under `priv/`), `size` pixels a tile."
  @spec tiles(module(), String.t(), pos_integer(), [Sheet.tile()], String.t()) :: String.t()
  def tiles(module, sheet, size, tiles, from) do
    lines =
      Enum.map_join(tiles, "\n", fn tile ->
        solid = if tile.solid?, do: ", solid: true", else: ""
        glyph = if tile.solid?, do: "#", else: "."

        "tile #{inspect(tile.name)}, at: #{inspect(tile.at)}#{solid}, glyph: #{inspect(glyph)}, color: #{inspect(tile.color)}"
      end)

    """
    defmodule #{inspect(module)} do
      @moduledoc #{inspect("Tiles imported from #{from}.")}

      use Cauldron.Tiles, sheet: #{inspect(sheet)}, size: #{size}

    #{indent(lines)}
    end
    """
  end

  @doc "`text` formatted as `game` formats its code, or `{:error, message}` when it does not read."
  @spec formatted(String.t(), Cauldron.Hearth.Game.t()) ::
          {:ok, String.t()} | {:error, String.t()}
  def formatted(text, game) do
    case Format.code(text, game.formatter, 0) do
      {:ok, formatted} -> {:ok, String.trim_trailing(formatted) <> "\n"}
      {:error, message} -> {:error, "the written module does not read: #{message}"}
    end
  end

  @doc "The file under `lib/` that `module` is written to."
  @spec file_of(module()) :: String.t()
  def file_of(module), do: "lib/" <> Macro.underscore(inspect(module)) <> ".ex"

  defp chars(level) do
    cells =
      level.layers
      |> Enum.flat_map(&Map.values(&1.cells))
      |> Enum.uniq()
      |> Enum.sort()

    hinted =
      level.layers
      |> Enum.flat_map(&Map.to_list(Map.get(&1, :chars, %{})))
      |> Enum.uniq_by(fn {_cell, char} -> char end)
      |> Map.new()

    free = @letters -- Map.values(hinted)
    unhinted = Enum.reject(cells, &Map.has_key?(hinted, &1))

    if length(unhinted) > length(free),
      do:
        {:error,
         "the level has #{length(cells)} different tiles; a scene's map holds #{length(@letters)}"},
      else: {:ok, unhinted |> Enum.zip(free) |> Map.new() |> Map.merge(hinted)}
  end

  defp tile_layer(%{name: name, cells: cells}, tiles, chars, names) do
    used = cells |> Map.values() |> Enum.uniq() |> Enum.sort_by(&Map.fetch!(chars, &1))

    legend =
      Enum.map_join(used, ",\n", fn cell ->
        "#{key(Map.fetch!(chars, cell))} #{inspect(tile_name(cell, names))}"
      end)

    """
    layer #{inspect(layer_name(name))} do
      tiles #{inspect(tiles)},
        legend: [
    #{indent(legend, 6)}
        ],
        map: \"\"\"
    #{indent(grid(cells, &Map.fetch!(chars, &1)), 4)}
        \"\"\"
    end\
    """
  end

  defp region_layer(%{name: name, cells: cells}) do
    regions = cells |> Map.values() |> Enum.uniq() |> Enum.sort()
    chars = regions |> Enum.zip(@letters) |> Map.new()

    legend =
      Enum.map_join(regions, ",\n", fn region ->
        "#{key(Map.fetch!(chars, region))} #{inspect(String.to_atom(Sheet.snake(region)))}"
      end)

    """
    layer #{inspect(layer_name(name))} do
      regions legend: [
    #{indent(legend, 4)}
      ],
      map: \"\"\"
    #{indent(grid(cells, &Map.fetch!(chars, &1)), 2)}
      \"\"\"
    end\
    """
  end

  defp things_layer([]), do: ""

  defp things_layer(placed) do
    lines =
      Enum.map_join(placed, "\n", fn {kind, at, fields} ->
        extra = Enum.map_join(fields, "", fn {name, value} -> ", #{name}: #{inspect(value)}" end)
        "thing #{inspect(kind)}, at: #{inspect(rounded(at))}#{extra}"
      end)

    "layer :play do\n#{indent(lines)}\nend"
  end

  defp zones_layer([]), do: ""

  defp zones_layer(zones) do
    lines =
      zones
      |> unique_names()
      |> Enum.map_join("\n", fn {name, zone} ->
        "zone #{inspect(name)}, box: #{inspect(rounded(zone.box))}"
      end)

    "layer :zones do\n#{indent(lines)}\nend"
  end

  defp point({name, at}), do: "point #{inspect(name)}, #{inspect(rounded(at))}"

  defp point(%{name: name, at: at}),
    do: "point #{inspect(String.to_atom(Sheet.snake(name)))}, #{inspect(rounded(at))}"

  defp things(things, kinds) do
    by_name = Map.new(kinds, &{plain(&1 |> Module.split() |> List.last()), &1})

    {placed, unplaced} =
      Enum.split_with(things, &Map.has_key?(by_name, plain(&1.name)))

    placed =
      Enum.map(placed, fn thing ->
        kind = Map.fetch!(by_name, plain(thing.name))

        properties =
          Map.new(kind.__cauldron__(:kind).properties, &{plain(Atom.to_string(&1.name)), &1.name})

        fields =
          for {field, value} <- thing.fields,
              name = Map.get(properties, plain(field)),
              name != nil,
              literal?(value),
              do: {name, value}

        {kind, thing.at, fields}
      end)

    {boxed, unboxed} = Enum.split_with(unplaced, &(Map.get(&1, :box) != nil))

    points =
      unboxed
      |> unique_names()
      |> Enum.map(fn {name, thing} -> {name, thing.at} end)

    zones = Enum.map(boxed, &%{name: &1.name, box: &1.box})

    report =
      for {things, became} <- [{boxed, "zone"}, {unboxed, "point"}],
          {name, count} <- Enum.frequencies_by(things, & &1.name),
          do: report_line(name, count, became)

    {placed, points, zones, report}
  end

  defp report_line(name, 1, became),
    do: "1 object named #{name} became a #{became}: no kind is named #{name}"

  defp report_line(name, count, became),
    do: "#{count} objects named #{name} became #{became}s: no kind is named #{name}"

  defp unique_names(items) do
    {named, _seen} =
      Enum.map_reduce(items, %{}, fn item, seen ->
        base = Sheet.snake(item.name)
        count = Map.get(seen, base, 0) + 1
        name = if count == 1, do: base, else: "#{base}_#{count}"
        {{String.to_atom(name), item}, Map.put(seen, base, count)}
      end)

    named
  end

  defp literal?(value) when is_number(value) or is_binary(value) or is_boolean(value), do: true
  defp literal?(_value), do: false

  defp plain(name), do: name |> String.replace(~r/[^A-Za-z0-9]/, "") |> String.downcase()

  defp tile_name(name, _names) when is_atom(name), do: name
  defp tile_name(cell, names), do: Map.fetch!(names, cell)

  defp layer_name(name), do: String.to_atom(Sheet.snake(name))

  defp key(char) do
    if char =~ ~r/\A[a-zA-Z][a-zA-Z0-9]*\z/u and char not in ["do", "end", "fn"],
      do: "#{char}:",
      else: "#{inspect(char)}:"
  end

  defp grid(cells, char_of) do
    {xs, ys} = cells |> Map.keys() |> Enum.unzip()
    width = Enum.max(xs, fn -> -1 end) + 1
    height = Enum.max(ys, fn -> -1 end) + 1

    Enum.map_join(0..(height - 1)//1, "\n", &grid_row(cells, char_of, &1, width))
  end

  defp grid_row(cells, char_of, y, width) do
    0..(width - 1)//1
    |> Enum.map_join(&grid_char(cells, char_of, {&1, y}))
    |> String.trim_trailing()
  end

  defp grid_char(cells, char_of, at) do
    case Map.fetch(cells, at) do
      {:ok, cell} -> char_of.(cell)
      :error -> " "
    end
  end

  defp rounded({x, y}), do: {round3(x), round3(y)}
  defp rounded({a, b, c, d}), do: {round3(a), round3(b), round3(c), round3(d)}

  defp round3(value), do: Float.round(value * 1.0, 3)

  defp indent(text, spaces \\ 2) do
    pad = String.duplicate(" ", spaces)

    text
    |> String.split("\n")
    |> Enum.map_join("\n", fn
      "" -> ""
      line -> pad <> line
    end)
  end
end
