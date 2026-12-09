defmodule Cauldron2D.Sectors.Wad do
  @moduledoc """
  Doom-format levels and their pictures, read from a WAD file: each level's things,
  vertices, lines, sides and sectors, and the wall textures and flats its sides and
  sectors name, drawn in the WAD's first palette.

      {:ok, wad} = Cauldron2D.Sectors.Wad.read("maps/hangar.wad")
      ["E1M1", "E1M2"] = Cauldron2D.Sectors.Wad.levels(wad)
      {:ok, level} = Cauldron2D.Sectors.Wad.level(wad, "E1M1")
      {:ok, {64, 128, rgba}} = Cauldron2D.Sectors.Wad.texture(wad, "STARTAN3")
      {:ok, {64, 64, rgba}} = Cauldron2D.Sectors.Wad.flat(wad, "FLOOR4_8")

  A level is `%{things, vertices, lines, sides, sectors}`, each a list in the WAD's order,
  so an index into it is the WAD's own:

    * a thing is `%{x, y, angle, type, flags}`
    * a vertex is `{x, y}`, `+y` up the map
    * a line is `%{from, to, front, back, flags, special, tag}`, `front` and `back` side
      indexes (`back` `nil` on a wall with nothing behind), `flags` of `:blocks`,
      `:blocks_monsters`, `:upper_unpegged`, `:lower_unpegged`, `:secret`,
      `:blocks_sound`, `:hidden` and `:mapped`
    * a side is `%{sector, x_offset, y_offset, upper, middle, lower}`, the pictures
      named, or `nil` for none
    * a sector is `%{floor, ceiling, floor_picture, ceiling_picture, light, special, tag}`

  Names are upper case. Levels in Hexen's format (with a `BEHAVIOR` lump) are refused.
  Pictures are RGBA, see-through where a wall texture's patches leave a gap.
  """

  import Bitwise

  @enforce_keys [:lumps]
  defstruct [:lumps]

  @type t :: %__MODULE__{lumps: [{String.t(), binary()}]}
  @type picture :: {pos_integer(), pos_integer(), binary()}

  @level_lumps ~w(THINGS LINEDEFS SIDEDEFS VERTEXES SEGS SSECTORS NODES SECTORS REJECT BLOCKMAP BEHAVIOR)
  @line_flags [
    {0, :blocks},
    {1, :blocks_monsters},
    {3, :upper_unpegged},
    {4, :lower_unpegged},
    {5, :secret},
    {6, :blocks_sound},
    {7, :hidden},
    {8, :mapped}
  ]

  @doc "The WAD at `path`."
  @spec read(Path.t()) :: {:ok, t()} | {:error, term()}
  def read(path) do
    with {:ok, bytes} <- File.read(path), do: parse(bytes)
  end

  @doc "The WAD in `bytes`."
  @spec parse(binary()) :: {:ok, t()} | {:error, :not_a_wad | :truncated}
  def parse(<<magic::binary-size(4), count::little-32, offset::little-32, _rest::binary>> = bytes)
      when magic in ["IWAD", "PWAD"] do
    if offset + count * 16 > byte_size(bytes) do
      {:error, :truncated}
    else
      directory = binary_part(bytes, offset, count * 16)

      lumps =
        for <<at::little-32, size::little-32, name::binary-size(8) <- directory>> do
          {clean(name),
           if(at + size <= byte_size(bytes), do: binary_part(bytes, at, size), else: <<>>)}
        end

      {:ok, %__MODULE__{lumps: lumps}}
    end
  end

  def parse(_bytes), do: {:error, :not_a_wad}

  @doc "The names of the WAD's levels, in order."
  @spec levels(t()) :: [String.t()]
  def levels(%__MODULE__{lumps: lumps}) do
    lumps
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.flat_map(fn
      [{name, _marker}, {"THINGS", _things}] -> [name]
      _other -> []
    end)
  end

  @doc "Level `name`."
  @spec level(t(), String.t()) :: {:ok, map()} | {:error, :no_level | :hexen_format}
  def level(%__MODULE__{lumps: lumps}, name) do
    case Enum.drop_while(lumps, fn {lump, _bytes} -> lump != name end) do
      [] ->
        {:error, :no_level}

      [_marker | rest] ->
        own = rest |> Enum.take_while(fn {lump, _bytes} -> lump in @level_lumps end) |> Map.new()

        if Map.has_key?(own, "BEHAVIOR"),
          do: {:error, :hexen_format},
          else: {:ok, level_of(own)}
    end
  end

  @doc "Wall texture `name`, its patches drawn in the WAD's first palette."
  @spec texture(t(), String.t()) :: {:ok, picture()} | :error
  def texture(%__MODULE__{} = wad, name) do
    with {:ok, definition} <- Map.fetch(textures(wad), String.upcase(name)) do
      {:ok, composed(wad, definition)}
    end
  end

  @doc "Flat `name`, 64 by 64, in the WAD's first palette."
  @spec flat(t(), String.t()) :: {:ok, picture()} | :error
  def flat(%__MODULE__{} = wad, name) do
    case Map.fetch(flats(wad), String.upcase(name)) do
      {:ok, <<pixels::binary-size(4096), _rest::binary>>} ->
        palette = palette(wad)
        {:ok, {64, 64, for(<<index <- pixels>>, into: <<>>, do: elem(palette, index))}}

      _missing ->
        :error
    end
  end

  @doc "The names of every wall texture the WAD defines."
  @spec texture_names(t()) :: [String.t()]
  def texture_names(%__MODULE__{} = wad), do: wad |> textures() |> Map.keys() |> Enum.sort()

  @doc "The names of every flat the WAD holds."
  @spec flat_names(t()) :: [String.t()]
  def flat_names(%__MODULE__{} = wad), do: wad |> flats() |> Map.keys() |> Enum.sort()

  defp level_of(own) do
    %{
      things: records(own, "THINGS", 10, &thing/1),
      vertices: records(own, "VERTEXES", 4, &vertex/1),
      lines: records(own, "LINEDEFS", 14, &line/1),
      sides: records(own, "SIDEDEFS", 30, &side/1),
      sectors: records(own, "SECTORS", 26, &sector/1)
    }
  end

  defp records(own, lump, size, read) do
    bytes = Map.get(own, lump, <<>>)
    for <<record::binary-size(^size) <- bytes>>, do: read.(record)
  end

  defp thing(
         <<x::little-signed-16, y::little-signed-16, angle::little-signed-16,
           type::little-signed-16, flags::little-signed-16>>
       ),
       do: %{x: x, y: y, angle: angle, type: type, flags: flags}

  defp vertex(<<x::little-signed-16, y::little-signed-16>>), do: {x * 1.0, y * 1.0}

  defp line(
         <<from::little-16, to::little-16, flags::little-16, special::little-16, tag::little-16,
           front::little-16, back::little-16>>
       ) do
    %{
      from: from,
      to: to,
      front: side_index(front),
      back: side_index(back),
      flags: for({bit, flag} <- @line_flags, (flags &&& 1 <<< bit) != 0, do: flag),
      special: special,
      tag: tag
    }
  end

  defp side(
         <<x::little-signed-16, y::little-signed-16, upper::binary-size(8), lower::binary-size(8),
           middle::binary-size(8), sector::little-16>>
       ) do
    %{
      sector: sector,
      x_offset: x * 1.0,
      y_offset: y * 1.0,
      upper: picture_name(upper),
      middle: picture_name(middle),
      lower: picture_name(lower)
    }
  end

  defp sector(
         <<floor::little-signed-16, ceiling::little-signed-16, floor_picture::binary-size(8),
           ceiling_picture::binary-size(8), light::little-signed-16, special::little-signed-16,
           tag::little-signed-16>>
       ) do
    %{
      floor: floor * 1.0,
      ceiling: ceiling * 1.0,
      floor_picture: picture_name(floor_picture),
      ceiling_picture: picture_name(ceiling_picture),
      light: light |> max(0) |> min(255),
      special: special,
      tag: tag
    }
  end

  defp side_index(0xFFFF), do: nil
  defp side_index(index), do: index

  defp picture_name(bytes) do
    case clean(bytes) do
      "" -> nil
      "-" -> nil
      name -> name
    end
  end

  defp clean(bytes) do
    [name | _rest] = :binary.split(bytes, <<0>>)
    String.upcase(name)
  end

  defp lump(%__MODULE__{lumps: lumps}, name) do
    Enum.find_value(lumps, fn
      {^name, bytes} -> bytes
      _other -> nil
    end)
  end

  defp palette(wad) do
    case lump(wad, "PLAYPAL") do
      <<colors::binary-size(768), _rest::binary>> ->
        for(<<r, g, b <- colors>>, do: <<r, g, b, 255>>) |> List.to_tuple()

      _missing ->
        for(index <- 0..255, do: <<index, index, index, 255>>) |> List.to_tuple()
    end
  end

  defp flats(%__MODULE__{lumps: lumps}) do
    {flats, _inside} =
      Enum.reduce(lumps, {%{}, false}, fn
        {marker, _bytes}, {flats, _inside}
        when marker in ["F_START", "FF_START", "F1_START", "F2_START"] ->
          {flats, true}

        {marker, _bytes}, {flats, _inside}
        when marker in ["F_END", "FF_END", "F1_END", "F2_END"] ->
          {flats, false}

        {name, bytes}, {flats, true} when byte_size(bytes) >= 4096 ->
          {Map.put(flats, name, bytes), true}

        _other, state ->
          state
      end)

    flats
  end

  defp textures(wad) do
    patches = patch_names(lump(wad, "PNAMES"))

    ["TEXTURE1", "TEXTURE2"]
    |> Enum.map(&lump(wad, &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.flat_map(&definitions(&1, patches))
    |> Map.new(&{&1.name, &1})
  end

  defp patch_names(<<count::little-32, names::binary>>) do
    for <<name::binary-size(8) <- binary_part(names, 0, min(count * 8, byte_size(names)))>>,
      do: clean(name)
  end

  defp patch_names(_missing), do: []

  defp definitions(<<count::little-32, rest::binary>> = lump, patches) do
    offsets = for <<offset::little-32 <- binary_part(rest, 0, count * 4)>>, do: offset

    for offset <- offsets do
      <<name::binary-size(8), _masked::little-32, width::little-16, height::little-16,
        _columns::little-32, patch_count::little-16, placed::binary>> =
        binary_part(lump, offset, byte_size(lump) - offset)

      %{
        name: clean(name),
        width: width,
        height: height,
        patches:
          for <<x::little-signed-16, y::little-signed-16, patch::little-16, _step::little-16,
                _colors::little-16 <- binary_part(placed, 0, patch_count * 10)>> do
            %{x: x, y: y, name: Enum.at(patches, patch)}
          end
      }
    end
  end

  defp composed(wad, definition) do
    palette = palette(wad)
    canvas = definition.patches |> Enum.flat_map(&patch_on(wad, &1, definition)) |> Map.new()

    rgba =
      for y <- 0..(definition.height - 1)//1,
          x <- 0..(definition.width - 1)//1,
          into: <<>>,
          do: color_at(canvas, palette, {x, y})

    {definition.width, definition.height, rgba}
  end

  defp patch_on(_wad, %{name: nil}, _definition), do: []

  defp patch_on(wad, placed, definition) do
    case lump(wad, placed.name) do
      nil ->
        []

      bytes ->
        for {column, row, index} <- patch_pixels(bytes),
            at = {placed.x + column, placed.y + row},
            inside?(at, definition),
            do: {at, index}
    end
  end

  defp inside?({x, y}, %{width: width, height: height}),
    do: x >= 0 and x < width and y >= 0 and y < height

  defp color_at(canvas, palette, at) do
    case Map.fetch(canvas, at) do
      {:ok, index} -> elem(palette, index)
      :error -> <<0, 0, 0, 0>>
    end
  end

  defp patch_pixels(
         <<width::little-16, _height::little-16, _left::little-signed-16, _top::little-signed-16,
           rest::binary>> = bytes
       ) do
    offsets =
      for <<offset::little-32 <- binary_part(rest, 0, min(width * 4, byte_size(rest)))>>,
        do: offset

    offsets
    |> Enum.with_index()
    |> Enum.flat_map(fn {offset, column} -> posts(bytes, offset, column, -1) end)
  end

  defp patch_pixels(_bytes), do: []

  defp posts(bytes, offset, _column, _previous) when offset >= byte_size(bytes), do: []

  defp posts(bytes, offset, column, previous) do
    case binary_part(bytes, offset, byte_size(bytes) - offset) do
      <<0xFF, _rest::binary>> ->
        []

      <<top, length, _unused, pixels::binary-size(length), _after, _rest::binary>> ->
        top = if top <= previous, do: previous + top, else: top

        own =
          for {index, row} <- Enum.with_index(:binary.bin_to_list(pixels)),
              do: {column, top + row, index}

        own ++ posts(bytes, offset + length + 4, column, top)

      _short ->
        []
    end
  end
end
