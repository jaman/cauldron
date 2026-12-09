defmodule Cauldron2D.Projection.Glyphs do
  @moduledoc """
  A projection drawn as one of the atlas's two-character glyphs per slot.

      Cauldron2D.Projection.Glyphs.compose(:my_game, Cauldron2D.Projection.Iso,
        focus: {12.5, 8.5},
        cell: &MyGame.cell/1,
        size: {320, 200},
        step: {32, 32},
        facing: 1,
        facings: 4
      )

  `module` must answer `ground_map/2`: `Cauldron2D.Projection.Iso` or
  `Cauldron2D.Projection.Oblique`. Every option except `:step` is that projection's own,
  and `:size` is the picture in pixels it would draw.

  `:step` is `{across, down}`, the pixels of that picture one slot covers, so the grid is
  `div(width, across)` slots wide and `div(height, down)` tall. A slot takes the glyph and
  color of the cell at the world point the projection shows at its middle, the last
  standing art where a cell has any, as `Cauldron2D.Camera.glyphs/2` chooses them. Movers
  and labels are drawn over that, each at the slot it projects into.

  With `:lighting`, as `Cauldron2D.Projection.Lighting` describes it, a slot's color is
  lit as the top of its tile at the slot's middle, and a mover's at half its standing
  height where it stands. Labels are not lit.

  Returns rows of `{glyph, color}`.
  """

  alias Cauldron2D.{Atlas, Surface}
  alias Cauldron2D.Projection.{Canvas, Volume}
  alias Cauldron2D.Projection.Lighting.{Pass, Where}

  @type slot :: {String.t(), {byte(), byte(), byte()}}

  @doc "The grid, as the module documentation describes."
  @spec compose(Atlas.name() | Atlas.t(), module(), keyword()) :: [[slot()]]
  def compose(atlas, module, opts) do
    atlas = Atlas.fetch(atlas)
    {width, height} = Keyword.fetch!(opts, :size)
    {across, down} = Keyword.fetch!(opts, :step)
    cell = Keyword.fetch!(opts, :cell)
    walk = module.ground_map(atlas, opts)

    columns = max(1, div(width, across))
    rows = max(1, div(height, down))
    volumes = Volume.list(Keyword.get(opts, :volumes, []))

    pass =
      lighting(Keyword.get(opts, :lighting), atlas, cell, walk, {width, height, across, down})

    places =
      for row <- 0..(rows - 1) do
        for column <- 0..(columns - 1),
            do: world(walk, {(column + 0.5) * across, (row + 0.5) * down})
      end

    places
    |> Enum.map(fn row -> Enum.map(row, &(&1 |> tile() |> cell.() |> glyph(atlas))) end)
    |> lit(pass)
    |> Enum.zip_with(places, fn slots, row ->
      Enum.zip_with(slots, row, &seen_through(&1, volumes, &2))
    end)
    |> over({atlas, pass}, walk, opts, {across, down}, {columns, rows})
  end

  defp lighting(nil, _atlas, _cell, _walk, _picture), do: nil

  defp lighting(lighting, atlas, cell, walk, {width, height, across, down}) do
    corners = for px <- [0, width], py <- [0, height], do: world(walk, {px, py})
    xs = Enum.map(corners, &elem(&1, 0))
    ys = Enum.map(corners, &elem(&1, 1))

    box =
      {floor(Enum.min(xs)) - 1, floor(Enum.min(ys)) - 1, ceil(Enum.max(xs)) + 1,
       ceil(Enum.max(ys)) + 1}

    plan =
      Volume.ground_plan(
        fn {column, row} -> world(walk, {column * across, row * down}) end,
        {0.0, 0.0, 1.0}
      )

    Pass.new(lighting, atlas, cell, box, {:ground, plan})
  end

  defp lit(grid, nil), do: grid

  defp lit(grid, pass) do
    colors = Pass.colors(pass, Enum.map(grid, fn slots -> Enum.map(slots, &elem(&1, 1)) end))

    Enum.zip_with(grid, colors, fn slots, row ->
      Enum.zip_with(slots, row, fn {glyph, _color}, color -> {glyph, color} end)
    end)
  end

  defp world({{ox, oy}, {rx, ry}, {dx, dy}}, {px, py}),
    do: {ox + px * rx + py * dx, oy + px * ry + py * dy}

  defp tile({x, y}), do: {floor(x), floor(y)}

  defp glyph(:void, atlas), do: {"  ", atlas.void}

  defp glyph({base, [], tint}, atlas), do: shown(atlas, base, tint)
  defp glyph({_base, overlays, tint}, atlas), do: shown(atlas, List.last(overlays), tint)

  defp seen_through(slot, [], _at), do: slot

  defp seen_through({glyph, color}, volumes, {wx, wy}) do
    tinted =
      Enum.reduce(volumes, color, fn volume, {red, green, blue} ->
        through = Volume.through(volume, {wx, wy, 0.0}, {0.0, 0.0, 1.0}, :infinity)
        <<tr, tg, tb, _alpha>> = Volume.mix(<<red, green, blue, 255>>, volume, through)
        {tr, tg, tb}
      end)

    {glyph, tinted}
  end

  defp shown(atlas, art, tint) do
    entry = Atlas.entry(atlas, art)
    {entry.glyph, Surface.shade_color(atlas, entry.color, tint)}
  end

  defp over(grid, {atlas, pass}, walk, opts, step, size) do
    grid
    |> movers({atlas, pass}, walk, opts, step, size)
    |> labels(walk, opts, step, size)
  end

  defp movers(grid, {atlas, pass}, walk, opts, step, size) do
    opts
    |> Keyword.get(:movers, [])
    |> Enum.reduce(grid, fn mover, acc ->
      {art, position} = walker(mover)
      entry = Atlas.entry(atlas, art)
      color = figure_color(pass, entry.color, position, Atlas.standing(atlas, art) / 2)

      put(acc, slot(walk, position, step), size, {entry.glyph, color})
    end)
  end

  defp figure_color(nil, color, _position, _height), do: color

  defp figure_color(pass, {red, green, blue}, {x, y}, height) do
    plan = Volume.ground_plan(fn _pixel -> {x, y} end, {0.0, 0.0, 1.0})
    canvas = Canvas.new(1, 1, {red, green, blue})
    shown = %{width: 1, height: 1, rows: %{0 => Where.pixel(:upright, height)}}

    <<lit_red, lit_green, lit_blue, _alpha>> =
      pass
      |> Pass.looking({:ground, plan})
      |> Pass.shade(Map.put(canvas, :where, shown))
      |> Map.fetch!(:rows)
      |> Map.fetch!(0)

    {lit_red, lit_green, lit_blue}
  end

  defp walker({art, position}), do: {art, position}
  defp walker({art, position, _heading}), do: {art, position}
  defp walker({art, position, _heading, _opts}), do: {art, position}
  defp walker({art, position, _tint, _pose, _flip}), do: {art, position}

  defp labels(grid, walk, opts, step, size) do
    opts
    |> Keyword.get(:labels, [])
    |> Enum.reduce(grid, fn label, acc ->
      {text, position, color} = named(label)
      {column, row} = slot(walk, position, step)

      text
      |> String.graphemes()
      |> Enum.chunk_every(2)
      |> Enum.with_index()
      |> Enum.reduce(acc, fn {pair, index}, rows ->
        put(
          rows,
          {column + index, row},
          size,
          {Enum.join(pair) |> String.pad_trailing(2), color}
        )
      end)
    end)
  end

  defp named({text, position, color}), do: {text, position, color}
  defp named({text, position, color, _opts}), do: {text, position, color}

  defp slot({{ox, oy}, {rx, ry}, {dx, dy}}, {wx, wy}, {across, down}) do
    {ax, ay} = {wx - ox, wy - oy}
    det = rx * dy - dx * ry
    {floor((ax * dy - dx * ay) / det / across), floor((rx * ay - ax * ry) / det / down)}
  end

  defp put(grid, {column, row}, {columns, rows}, drawn)
       when column >= 0 and column < columns and row >= 0 and row < rows,
       do: List.update_at(grid, row, &List.replace_at(&1, column, drawn))

  defp put(grid, _slot, _size, _drawn), do: grid
end
