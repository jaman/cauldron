defmodule Cauldron2D.Projection.Lighting.Lightmap do
  @moduledoc """
  Light baked per tile: for every tile, the light a set of lights gives its top and, where
  it has stories, each of its four faces, sampled `n + 1` times along each edge of a tile
  and each story, so a picture reads it back instead of working it out.

  Tiles are baked a chunk of `chunk/0` tiles square at a time, in C where the library
  built (`Cauldron2D.Projection.Lighting.Native.bake/5`) and in Elixir where it did not,
  and kept in the atlas's cache table. A kept chunk is used again while the lights, the
  samples and the stories standing in and around it are the same, and baked again when
  any of them change.

  `look_up/6` reads a point back, between samples (`smooth`) or at the nearest one.
  """

  alias Cauldron2D.Projection.Lighting.{Native, Shade, World}

  @chunk 8
  @missing 0xFFFFFFFF
  @scale 4096
  @most 65_535

  @type map_term ::
          {float(), pos_integer(), pos_integer(), integer(), integer(), pos_integer(),
           pos_integer(), tuple()}

  @doc "How many tiles a side of a chunk is."
  @spec chunk() :: pos_integer()
  def chunk, do: @chunk

  @doc """
  The map of `lights` over the chunks that cover `{left, top, right, bottom}` (tiles
  inclusive), as `Cauldron2D.Projection.Lighting.Native.shade/11` takes one, at `level`.

  `world` must cover those chunks and `margin` tiles round them. `table` is the ETS table
  chunks are kept in, or `nil` to bake every chunk afresh. `key` names the set of lights
  and how they were baked; two calls with the same key must pass the same lights.
  """
  @spec build(
          [Shade.light()],
          World.t(),
          {integer(), integer(), integer(), integer()},
          %{
            n: pos_integer(),
            settings: Shade.settings(),
            margin: non_neg_integer(),
            level: number(),
            table: atom() | nil,
            key: term()
          }
        ) :: map_term()
  def build(lights, world, box, spec) do
    {chunk_left, chunk_top, chunk_right, chunk_bottom} = chunks(box)

    chunks =
      for cy <- chunk_top..chunk_bottom//1, cx <- chunk_left..chunk_right//1 do
        chunk_map(lights, world, {cx, cy}, spec)
      end

    {spec.level / 1, spec.n, @chunk, chunk_left, chunk_top, chunk_right - chunk_left + 1,
     chunk_bottom - chunk_top + 1, List.to_tuple(chunks)}
  end

  @doc "The chunks, `{left, top, right, bottom}` inclusive in chunks, that cover a box of tiles."
  @spec chunks({integer(), integer(), integer(), integer()}) ::
          {integer(), integer(), integer(), integer()}
  def chunks({left, top, right, bottom}),
    do:
      {Integer.floor_div(left, @chunk), Integer.floor_div(top, @chunk),
       Integer.floor_div(right, @chunk), Integer.floor_div(bottom, @chunk)}

  @doc "The tiles, `{left, top, right, bottom}` inclusive, that the chunks covering a box span."
  @spec aligned({integer(), integer(), integer(), integer()}) ::
          {integer(), integer(), integer(), integer()}
  def aligned(box) do
    {left, top, right, bottom} = chunks(box)
    {left * @chunk, top * @chunk, (right + 1) * @chunk - 1, (bottom + 1) * @chunk - 1}
  end

  defp chunk_map(lights, world, {cx, cy}, spec) do
    case reaching(lights, {cx, cy}) do
      [] -> nil
      near -> kept(near, world, {cx, cy}, spec)
    end
  end

  defp reaching(lights, {cx, cy}) do
    {left, top} = {cx * @chunk, cy * @chunk}
    {right, bottom} = {left + @chunk, top + @chunk}

    Enum.filter(lights, fn {x, y, _z, _r, _g, _b, reach, _kind, _shadow, _curve} ->
      nx = x |> max(left) |> min(right)
      ny = y |> max(top) |> min(bottom)
      (x - nx) * (x - nx) + (y - ny) * (y - ny) < reach * reach
    end)
  end

  defp kept(lights, world, chunk, %{table: nil} = spec), do: baked(lights, world, chunk, spec)

  defp kept(lights, world, chunk, %{table: table} = spec) do
    key = {:light_map, spec.key, chunk}
    standing = standing(world, chunk, spec.margin)

    case :ets.lookup(table, key) do
      [{^key, ^standing, binary}] ->
        binary

      _absent_or_stale ->
        binary = baked(lights, world, chunk, spec)
        :ets.insert(table, {key, standing, binary})
        binary
    end
  end

  defp standing(world, {cx, cy}, margin) do
    left = max(cx * @chunk - margin, world.left)
    top = max(cy * @chunk - margin, world.top)
    right = min((cx + 1) * @chunk + margin, world.left + world.width)
    bottom = min((cy + 1) * @chunk + margin, world.top + world.height)

    rows =
      for y <- top..(bottom - 1)//1, right > left do
        binary_part(
          world.heights,
          (y - world.top) * world.width + left - world.left,
          right - left
        )
      end

    :erlang.phash2({left, top, right, rows})
  end

  defp baked(lights, world, {cx, cy}, spec) do
    if Map.get(spec, :native, true) and Native.available?(),
      do: Native.bake({cx, cy, @chunk}, World.encode(world), lights, spec.n, spec.settings),
      else: in_elixir(lights, world, {cx, cy}, spec)
  end

  @doc false
  @spec in_elixir([Shade.light()], World.t(), {integer(), integer()}, map()) :: binary()
  def in_elixir(lights, world, {cx, cy}, %{n: n, settings: settings}) do
    tiles =
      for row <- 0..(@chunk - 1),
          column <- 0..(@chunk - 1),
          do: {cx * @chunk + column, cy * @chunk + row}

    {offsets, _total} =
      Enum.map_reduce(tiles, 0, fn {x, y}, total ->
        if World.missing?(world, x, y),
          do: {@missing, total},
          else: {total, total + samples(n, World.stories(world, x, y))}
      end)

    header = for offset <- offsets, into: <<>>, do: <<offset::unsigned-native-32>>

    data =
      for {x, y} = tile <- tiles, not World.missing?(world, x, y), into: <<>> do
        tile_tables(lights, world, settings, tile, n)
      end

    header <> data
  end

  defp samples(n, 0), do: (n + 1) * (n + 1)
  defp samples(n, stories), do: (n + 1) * (n + 1) + 4 * (n + 1) * (n * stories + 1)

  defp tile_tables(lights, world, settings, {x, y}, n) do
    stories = World.stories(world, x, y)

    top =
      for j <- 0..n, i <- 0..n, into: <<>> do
        point = {x + i / n, y + j / n, stories / 1}
        stored(Shade.gather(lights, world, settings, point, 2, {0.0, 0.0, 0.0}))
      end

    sides =
      if stories > 0,
        do:
          for(
            code <- 3..6,
            into: <<>>,
            do: face(lights, world, settings, {x, y, stories}, n, code)
          ),
        else: <<>>

    top <> sides
  end

  defp face(lights, world, settings, {x, y, stories}, n, code) do
    hidden = neighbor(world, code, x, y)

    for j <- 0..(n * stories), i <- 0..n, into: <<>> do
      z = j / n

      if z >= hidden,
        do:
          stored(
            Shade.gather(
              lights,
              world,
              settings,
              face_point(code, x, y, i / n, z),
              code,
              {0.0, 0.0, 0.0}
            )
          ),
        else: stored({0.0, 0.0, 0.0})
    end
  end

  defp neighbor(world, 3, x, y), do: World.stories(world, x + 1, y)
  defp neighbor(world, 4, x, y), do: World.stories(world, x - 1, y)
  defp neighbor(world, 5, x, y), do: World.stories(world, x, y + 1)
  defp neighbor(world, 6, x, y), do: World.stories(world, x, y - 1)

  defp face_point(3, x, y, along, z), do: {(x + 1) / 1, y + along, z}
  defp face_point(4, x, y, along, z), do: {x / 1, y + along, z}
  defp face_point(5, x, y, along, z), do: {x + along, (y + 1) / 1, z}
  defp face_point(6, x, y, along, z), do: {x + along, y / 1, z}

  defp stored({red, green, blue}),
    do:
      <<quantized(red)::unsigned-native-16, quantized(green)::unsigned-native-16,
        quantized(blue)::unsigned-native-16>>

  defp quantized(value), do: (value * @scale) |> round() |> max(0) |> min(@most)

  @doc """
  The light `map` gives point `point` on a surface of `code`, scaled by the map's level
  and added to `sum`. A point on no tile of the map, or on a tile no light reached, adds
  nothing.
  """
  @spec look_up(map_term(), World.t(), boolean(), {float(), float(), float()}, 1..6, Shade.rgb()) ::
          Shade.rgb()
  def look_up(map, world, smooth, point, code, sum) do
    {level, n, size, left, top, wide, tall, chunks} = map
    {cx, cy} = owner(code, point)
    chunk_x = Integer.floor_div(cx, size) - left
    chunk_y = Integer.floor_div(cy, size) - top

    with true <- chunk_x >= 0 and chunk_y >= 0 and chunk_x < wide and chunk_y < tall,
         binary when is_binary(binary) <- elem(chunks, chunk_y * wide + chunk_x),
         local = (cy - (chunk_y + top) * size) * size + (cx - (chunk_x + left) * size),
         <<offset::unsigned-native-32>> when offset != @missing <-
           binary_part(binary, local * 4, 4) do
      data = binary_part(binary, size * size * 4, byte_size(binary) - size * size * 4)
      table = table(world, code, {cx, cy}, point, n, offset)
      add(sum, read(data, table, smooth), level / @scale)
    else
      _nothing -> sum
    end
  end

  defp add({sr, sg, sb}, {red, green, blue}, scale),
    do: {sr + red * scale, sg + green * scale, sb + blue * scale}

  defp table(world, code, {cx, cy}, {px, py, pz}, n, offset) when code in 3..6 do
    stories = World.stories(world, cx, cy)
    columns = n + 1
    rows = n * stories + 1
    base = offset + columns * columns + (code - 3) * columns * rows
    u = if code in [3, 4], do: py - cy, else: px - cx
    %{base: base, columns: columns, rows: rows, gu: u * n, gv: pz * n}
  end

  defp table(_world, _code, {cx, cy}, {px, py, _pz}, n, offset),
    do: %{base: offset, columns: n + 1, rows: n + 1, gu: (px - cx) * n, gv: (py - cy) * n}

  defp read(data, table, false) do
    i = clamp(trunc(:math.floor(table.gu + 0.5)), 0, table.columns - 1)
    j = clamp(trunc(:math.floor(table.gv + 0.5)), 0, table.rows - 1)
    sample(data, table.base + j * table.columns + i)
  end

  defp read(data, table, true) do
    i = clamp(trunc(:math.floor(table.gu)), 0, table.columns - 2)
    j = clamp(trunc(:math.floor(table.gv)), 0, table.rows - 2)
    fu = unit(table.gu - i)
    fv = unit(table.gv - j)
    a = sample(data, table.base + j * table.columns + i)
    b = sample(data, table.base + j * table.columns + i + 1)
    c = sample(data, table.base + (j + 1) * table.columns + i)
    d = sample(data, table.base + (j + 1) * table.columns + i + 1)

    {mixed(a, b, c, d, fu, fv, 0), mixed(a, b, c, d, fu, fv, 1), mixed(a, b, c, d, fu, fv, 2)}
  end

  defp mixed(a, b, c, d, fu, fv, index) do
    {a, b, c, d} = {elem(a, index), elem(b, index), elem(c, index), elem(d, index)}
    upper = a + (b - a) * fu
    lower = c + (d - c) * fu
    upper + (lower - upper) * fv
  end

  defp sample(data, index) do
    <<red::unsigned-native-16, green::unsigned-native-16, blue::unsigned-native-16>> =
      binary_part(data, index * 6, 6)

    {red / 1, green / 1, blue / 1}
  end

  @doc "The tile a point on a surface of `code` belongs to."
  @spec owner(1..6, {float(), float(), float()}) :: {integer(), integer()}
  def owner(code, {px, py, _pz}) when code in [1, 2], do: {floor(px), floor(py)}
  def owner(3, {px, py, _pz}), do: {floor(px - 0.5), floor(py)}
  def owner(4, {px, py, _pz}), do: {floor(px + 0.5), floor(py)}
  def owner(5, {px, py, _pz}), do: {floor(px), floor(py - 0.5)}
  def owner(6, {px, py, _pz}), do: {floor(px), floor(py + 0.5)}

  defp clamp(value, low, high), do: value |> max(low) |> min(high)

  defp unit(value), do: value |> max(0.0) |> min(1.0)
end
