defmodule Cauldron2D.Projection.Oblique do
  @moduledoc """
  Composes a view of the world on a square grid seen from above and in front: floors as
  squares, standing arts as a front face with their top above it, movers upright.

      Cauldron2D.Projection.Oblique.compose(:my_game,
        focus: {12.5, 8.5},
        cell: &MyGame.cell/1,
        size: {320, 200},
        movers: [{:hero, {12.5, 8.5}, heading}]
      )

  A tile of `t` pixels is drawn `t` wide and `t * squash` tall, and each story raises
  what stands on it by `t * rise` pixels, so a wall shows `rise` of its side and the
  ground behind it is covered. Rows are painted back to front.

  At the default single facing `+x` runs right and `+y` runs down and towards the viewer.
  At four facings the view turns in quarters, which leaves the grid square on the screen,
  so nothing is resampled; a mover's pose is read from where it heads on the screen rather
  than in the world.

  ## Options

    * `:focus` — `{x, y}` in tiles, the world point at the picture's center, required
    * `:cell` — `fn {x, y} -> cell end`, as `Cauldron2D.Surface` takes cells, required
    * `:size` — `{width, height}` of the picture in pixels, required
    * `:squash` — a row's height as a fraction of the tile, `0.25..1.0`. Default `0.5`
    * `:facings` — `1` or `4`, how many steps make a full turn. Default `1`, which is
      fixed and ignores `:facing`
    * `:facing` — which quarter the view is turned to, `0` to `3`, counted the way `+x`
      turns towards `-y`. Whole numbers only. Default `0`
    * `:rise` — a story's height as a fraction of the tile, `0.25..2.0`. Default `0.75`
    * `:movers` — `[{art, {x, y}}]` or `[{art, {x, y}, heading}]` in tiles, `heading` in
      radians with `0` along `+x`. A mover shows its `:front` pose when heading towards
      the viewer, `:back` when away and `:side` across, mirrored when heading left, and an
      art with three-quarter poses shows eight directions (`Cauldron2D.Atlas.Facing`);
      with no heading it faces the viewer. Default `[]`
    * `:labels` — `[{text, {x, y}, color}]` or with a fourth element of options as
      `Cauldron2D.Surface.compose/4` takes them, positioned by the tile. Default `[]`
    * `:volumes` — colored regions of space, as `Cauldron2D.Projection.Volume`
      describes them, each tinting the rows behind it. Default `[]`
    * `:lighting` — the light the picture is drawn in, as
      `Cauldron2D.Projection.Lighting` describes it: floors, the faces towards the viewer
      and the tops of standing arts are lit where they are, movers and flat overlays as
      upright figures. Labels are not lit. Default `nil`, unlit
    * `:reveal` — keeps movers in sight behind what stands in front of them, as
      `Cauldron2D.Projection.Reveal` describes it; a mover may be given as
      `{art, {x, y}, heading, %{reveal: true}}` to be one of them. Default `nil`
    * `:at` — the time in milliseconds an animated art's frame is chosen for. Default `0`

  `project/3`, `unproject/3` and `tile_at/3` map between picture pixels and world tiles
  for the same options; they answer for the ground, ignoring what stands on it.
  """

  alias Cauldron2D.Atlas
  alias Cauldron2D.Projection.{Canvas, Reveal, Volume}
  alias Cauldron2D.Projection.Lighting.{Pass, Where}
  alias Cauldron2D.Raster

  @face_shade 0.78

  @type option ::
          {:focus, {number(), number()}}
          | {:cell, ({integer(), integer()} -> Cauldron2D.Surface.cell())}
          | {:size, {pos_integer(), pos_integer()}}
          | {:squash, number()}
          | {:facing, integer()}
          | {:facings, 1 | 4}
          | {:rise, number()}
          | {:movers, [tuple()]}
          | {:labels, [tuple()]}
          | {:volumes, [map()]}
          | {:lighting, Cauldron2D.Projection.Lighting.t() | keyword() | nil}
          | {:reveal, Reveal.t() | keyword() | nil}
          | {:at, integer()}

  @doc "The picture, as the module documentation describes."
  @spec compose(Atlas.name() | Atlas.t(), [option()]) :: Raster.t()
  def compose(atlas, opts) do
    atlas = Atlas.fetch(atlas)
    geometry = geometry(atlas, opts)
    {width, height} = geometry.size
    cell = Keyword.fetch!(opts, :cell)
    at = Keyword.get(opts, :at, 0)
    pass = lighting(atlas, geometry, opts)
    reveal = Reveal.new(Keyword.get(opts, :reveal))
    blank = Canvas.new(width, height, atlas.void)

    items =
      cell_items(geometry, cell, atlas, at) ++
        mover_items(Keyword.get(opts, :movers, []), atlas, geometry, {at, reveal}) ++
        volume_items(opts, geometry, pass)

    canvas =
      items
      |> Enum.sort_by(& &1.row)
      |> Enum.reduce(Reveal.held(deferred(blank, pass), reveal), fn %{paint: paint}, acc ->
        paint.(acc)
      end)
      |> Reveal.ghosts()
      |> then(&Pass.shade(pass, &1))
      |> Reveal.silhouettes()

    opts
    |> Keyword.get(:labels, [])
    |> Enum.reduce(canvas, &label(&2, &1, geometry))
    |> Canvas.to_raster()
  end

  defp lighting(atlas, geometry, opts) do
    {fx, fy} = geometry.focus
    {_across, _down, reach} = reach(geometry)
    plan = Volume.ground_plan(&ground_at(&1, geometry), eyeline(geometry))
    box = {floor(fx) - reach, floor(fy) - reach, floor(fx) + reach, floor(fy) + reach}

    Pass.new(
      Keyword.get(opts, :lighting),
      atlas,
      Keyword.fetch!(opts, :cell),
      box,
      {:ground, plan}
    )
  end

  defp deferred(blank, nil), do: Canvas.deferred(blank)
  defp deferred(blank, _pass), do: blank |> Where.grounded() |> Canvas.deferred()

  defp eyeline(geometry) do
    across = spun({geometry.tile, 0}, geometry.turn)
    down = spun({0, geometry.row_h}, geometry.turn)
    Volume.eyeline(across, down, geometry.lift)
  end

  @doc "Where world point `{x, y}` lands in the picture, in pixels from its top-left corner."
  @spec project(Atlas.name() | Atlas.t(), {number(), number()}, [option()]) :: {float(), float()}
  def project(atlas, point, opts), do: place(point, geometry(Atlas.fetch(atlas), opts))

  @doc "The world point under picture pixel `{px, py}`, on the ground."
  @spec unproject(Atlas.name() | Atlas.t(), {number(), number()}, [option()]) ::
          {float(), float()}
  def unproject(atlas, pixel, opts), do: ground_at(pixel, geometry(Atlas.fetch(atlas), opts))

  @doc """
  The ground as a straight walk across the picture: `{origin, across, down}`, the world
  point at the top-left pixel and the world it moves one pixel right and one pixel down.

  The ground map is exact, so `origin + px * across + py * down` is the world point
  `unproject/3` answers for `{px, py}`. A caller drawing a grid can take the map once and
  add.
  """
  @spec ground_map(Atlas.name() | Atlas.t(), [option()]) ::
          {{float(), float()}, {float(), float()}, {float(), float()}}
  def ground_map(atlas, opts), do: walked(geometry(Atlas.fetch(atlas), opts), &ground_at/2)

  @doc """
  The cells this picture shows, each as `{position, tile}` with the tile the `:cell`
  function gave for it.

  Cells the function answered `:void` for are left out.
  """
  @spec cells(Atlas.name() | Atlas.t(), [option()]) :: [{{integer(), integer()}, term()}]
  def cells(atlas, opts),
    do: rows(geometry(Atlas.fetch(atlas), opts), Keyword.fetch!(opts, :cell))

  @doc "The tile under picture pixel `{px, py}`."
  @spec tile_at(Atlas.name() | Atlas.t(), {number(), number()}, [option()]) ::
          {integer(), integer()}
  def tile_at(atlas, point, opts) do
    {x, y} = unproject(atlas, point, opts)
    {floor(x), floor(y)}
  end

  defp walked(geometry, at) do
    {ox, oy} = origin = at.({0, 0}, geometry)
    {rx, ry} = at.({1, 0}, geometry)
    {dx, dy} = at.({0, 1}, geometry)

    {origin, {rx - ox, ry - oy}, {dx - ox, dy - oy}}
  end

  defp geometry(atlas, opts) do
    tile = atlas.tile
    squash = opts |> Keyword.get(:squash, 0.5) |> min(1.0) |> max(0.25)
    rise = opts |> Keyword.get(:rise, 0.75) |> min(2.0) |> max(0.25)
    {width, height} = Keyword.fetch!(opts, :size)

    %{
      tile: tile,
      row_h: max(2, round(tile * squash)),
      lift: max(1, round(tile * rise)),
      turn: turn(opts),
      focus: Keyword.fetch!(opts, :focus),
      size: {width, height},
      center: {width / 2, height / 2}
    }
  end

  defp turn(opts) do
    case Keyword.get(opts, :facings, 1) do
      4 -> opts |> Keyword.get(:facing, 0) |> trunc() |> Integer.mod(4)
      _fixed -> 0
    end
  end

  defp spun({dx, dy}, 0), do: {dx, dy}
  defp spun({dx, dy}, 1), do: {dy, -dx}
  defp spun({dx, dy}, 2), do: {-dx, -dy}
  defp spun({dx, dy}, 3), do: {-dy, dx}

  defp unspun(point, turn), do: spun(point, Integer.mod(-turn, 4))

  defp place({x, y}, geometry) do
    {fx, fy} = geometry.focus
    {cx, cy} = geometry.center
    {rx, ry} = spun({x - fx, y - fy}, geometry.turn)

    {cx + rx * geometry.tile, cy + ry * geometry.row_h}
  end

  defp depth({x, y}, geometry) do
    {fx, fy} = geometry.focus
    {_rx, ry} = spun({x - fx, y - fy}, geometry.turn)

    ry
  end

  defp cell_items(geometry, cell, atlas, at) do
    for {position, tile} <- rows(geometry, cell) do
      %{row: depth(position, geometry), paint: &column(&1, atlas, position, tile, geometry, at)}
    end
  end

  defp mover_items(movers, atlas, geometry, {at, reveal}) do
    for {_art, position, _heading, _opts} = walker <- Enum.map(movers, &with_heading/1) do
      %{row: depth(position, geometry), paint: &mover(&1, atlas, walker, geometry, {at, reveal})}
    end
  end

  defp volume_items(opts, geometry, pass) do
    for %{at: position} = volume <- Volume.list(Keyword.get(opts, :volumes, [])) do
      %{row: depth(position, geometry), paint: &volume(&1, volume, geometry, pass)}
    end
  end

  defp volume(canvas, volume, geometry, pass) do
    plan = Volume.ground_plan(&ground_at(&1, geometry), eyeline(geometry))
    box = Volume.box(volume, &solid(&1, geometry))

    canvas
    |> then(&Pass.shade(pass, &1, rect(box)))
    |> Volume.paint(volume, box, plan)
  end

  defp rect(nil), do: {0, 0, 0, 0}
  defp rect({left, top, right, bottom}), do: {left, top, right - left + 1, bottom - top + 1}

  defp solid({x, y, z}, geometry) do
    {sx, sy} = place({x, y}, geometry)
    {sx, sy - z * geometry.lift}
  end

  defp ground_at({px, py}, geometry) do
    {cx, cy} = geometry.center
    {fx, fy} = geometry.focus
    {dx, dy} = unspun({(px - cx) / geometry.tile, (py - cy) / geometry.row_h}, geometry.turn)

    {fx + dx, fy + dy}
  end

  defp reach(geometry) do
    {width, height} = geometry.size
    across = ceil(width / geometry.tile / 2) + 2
    down = ceil(height / geometry.row_h / 2) + ceil(4 * geometry.lift / geometry.row_h) + 2
    {across, down, max(across, down)}
  end

  defp rows(geometry, cell) do
    {fx, fy} = geometry.focus
    {across, down, reach} = reach(geometry)

    for y <- (floor(fy) - reach)..(floor(fy) + reach)//1,
        x <- (floor(fx) - reach)..(floor(fx) + reach)//1,
        shown?({x, y}, geometry, across, down),
        tile = cell.({x, y}),
        tile != :void,
        do: {{x, y}, tile}
  end

  defp shown?(position, geometry, across, down) do
    {fx, fy} = geometry.focus
    {rx, ry} = spun({elem(position, 0) - fx, elem(position, 1) - fy}, geometry.turn)

    abs(rx) <= across and abs(ry) <= down
  end

  defp column(canvas, atlas, position, {base, overlays, tint}, geometry, at) do
    {sx, sy} = place(position, geometry)
    standing = for art <- [base | overlays], Atlas.entry(atlas, art).height > 0, do: art
    flat = for art <- overlays, Atlas.entry(atlas, art).height == 0, do: art

    canvas = ground(canvas, atlas, base, tint, {sx, sy}, geometry, at)

    {canvas, stories} =
      Enum.reduce(standing, {canvas, 0}, &block(&2, atlas, &1, tint, {sx, sy}, geometry, at))

    Enum.reduce(flat, canvas, fn art, acc ->
      sprite = Atlas.frame_at(atlas, art, at)
      upright(acc, {atlas, sprite, false}, {sx, sy}, stories, geometry, :sprite)
    end)
  end

  defp ground(canvas, atlas, base, tint, {sx, sy}, geometry, at) do
    top = face_at(atlas, base, :top, at)
    key = {:ground, top.id, tint, geometry.row_h}
    build = fn -> squashed(atlas, top, tint, geometry, 1.0) end
    at_px = {round(sx), round(sy)}

    Canvas.paint(canvas, stamp(atlas, key, build), at_px)
  end

  defp block({canvas, stories}, atlas, art, tint, {sx, sy}, geometry, at) do
    height = Atlas.entry(atlas, art).height
    side = face_at(atlas, art, :south, at)
    top = face_at(atlas, art, :top, at)
    face_key = {:face, side.id, tint, geometry.lift, height}
    face_build = fn -> wall(atlas, side, tint, geometry, height) end
    cap_key = {:cap, top.id, tint, geometry.row_h}
    cap_build = fn -> squashed(atlas, top, tint, geometry, 1.0) end
    raised = stories * geometry.lift
    face_top = round(sy + geometry.row_h - raised - height * geometry.lift)
    face_at_px = {round(sx), face_top}
    cap_at_px = {round(sx), face_top - geometry.row_h}
    surface = viewer_face(geometry.turn)
    standing = stories + height

    face_where = fn ->
      Where.beside(face_build.(), fn _x, y -> {surface, standing - (y + 0.5) / geometry.lift} end)
    end

    canvas =
      canvas
      |> then(fn canvas ->
        where = where_of(canvas, atlas, {face_key, stories, geometry.turn}, face_where)
        Reveal.paint(canvas, :wall, stamp(atlas, face_key, face_build), face_at_px, where)
      end)
      |> then(fn canvas ->
        cap_where = fn -> Where.even(cap_build.(), :top, standing) end
        where = where_of(canvas, atlas, {cap_key, standing}, cap_where)
        Reveal.paint(canvas, :wall, stamp(atlas, cap_key, cap_build), cap_at_px, where)
      end)

    {canvas, standing}
  end

  defp viewer_face(turn) do
    case unspun({0, 1}, turn) do
      {0, 1} -> :south
      {0, -1} -> :north
      {1, 0} -> :east
      {-1, 0} -> :west
    end
  end

  defp mover(canvas, atlas, mover, geometry, {at, reveal}) do
    {art, {x, y}, heading, opts} = with_heading(mover)
    {pose, flip} = pose(atlas, art, heading, geometry.turn)
    sprite = Atlas.pose(atlas, art, pose, at)
    {sx, sy} = place({x, y}, geometry)

    upright(
      canvas,
      {atlas, sprite, flip},
      {sx - geometry.tile / 2, sy - geometry.row_h / 2},
      0,
      geometry,
      Reveal.kind(reveal, opts)
    )
  end

  defp upright(canvas, {atlas, sprite, flip}, {sx, sy}, stories, geometry, kind) do
    key = {:upright, sprite.id, flip}

    build = fn ->
      image = %{
        width: sprite.width,
        height: sprite.height,
        rgba: Raster.to_rgba_binary(sprite.raster)
      }

      if flip, do: Canvas.flip(image), else: image
    end

    stamp = stamp(atlas, key, build)
    left = round(sx + geometry.tile / 2 - stamp.width / 2)
    bottom = round(sy + geometry.row_h - stories * geometry.lift)
    at_px = {left, bottom - stamp.height}

    where = fn ->
      image = build.()
      Where.upright(image, image.height, geometry.lift, stories)
    end

    Reveal.paint(
      canvas,
      kind,
      stamp,
      at_px,
      where_of(canvas, atlas, {key, stories, geometry.lift}, where)
    )
  end

  defp with_heading({art, position}), do: {art, position, nil, %{}}
  defp with_heading({art, position, heading}), do: {art, position, heading, %{}}

  defp with_heading({art, position, heading, opts}) when is_map(opts),
    do: {art, position, heading, opts}

  defp pose(_atlas, _art, nil, _turn), do: {:front, false}

  defp pose(atlas, art, heading, turn) do
    {hx, hy} = spun({:math.cos(heading), :math.sin(heading)}, turn)
    Atlas.facing(atlas, art, hy, hx)
  end

  defp squashed(atlas, top, tint, geometry, factor) do
    tile = geometry.tile
    row_h = geometry.row_h
    texture = tinted(atlas, top, tint)

    rgba =
      for y <- 0..(row_h - 1)//1, x <- 0..(tile - 1)//1, into: <<>> do
        Canvas.shade(Canvas.texel(texture, tile, x / tile, y / row_h), factor, atlas.void, 0)
      end

    %{width: tile, height: row_h, rgba: rgba}
  end

  defp wall(atlas, side, tint, geometry, stories) do
    tile = geometry.tile
    height = stories * geometry.lift
    texture = tinted(atlas, side, tint)

    rgba =
      for y <- 0..(height - 1)//1, x <- 0..(tile - 1)//1, into: <<>> do
        v = rem(y, geometry.lift) / geometry.lift
        Canvas.shade(Canvas.texel(texture, tile, x / tile, v), @face_shade, atlas.void, 0)
      end

    %{width: tile, height: height, rgba: rgba}
  end

  defp label(canvas, {text, position, color}, geometry),
    do: label(canvas, {text, position, color, []}, geometry)

  defp label(canvas, {text, position, color, opts}, geometry) do
    rendered =
      Raster.finalize(Linocut.Font.render(text, color, scale: Keyword.get(opts, :scale, 1)))

    {px, py} = place(position, geometry)

    stamp =
      Canvas.stamp(%{
        width: rendered.width,
        height: rendered.height,
        rgba: Raster.to_rgba_binary(rendered)
      })

    Canvas.paint(canvas, stamp, {round(px - rendered.width / 2), round(py - rendered.height / 2)})
  end

  defp stamp(atlas, key, build),
    do:
      Canvas.memo(Atlas.cache(atlas.name), {:oblique, key}, fn -> build.() |> Canvas.stamp() end)

  defp where_of(%{where: _where}, atlas, key, build),
    do:
      Canvas.memo(Atlas.cache(atlas.name), {:oblique_where, key}, fn -> Canvas.stamp(build.()) end)

  defp where_of(_canvas, _atlas, _key, _build), do: nil

  defp face_at(atlas, art, face, at) do
    entry = Atlas.entry(atlas, art)

    case Map.get(entry.faces, face) || Map.get(entry.faces, :side) do
      nil -> Atlas.frame_at(atlas, art, at)
      sprite -> sprite
    end
  end

  defp tinted(_atlas, sprite, nil), do: Raster.to_rgba_binary(sprite.raster)

  defp tinted(atlas, sprite, tint) do
    fun = Map.fetch!(atlas.tints, tint)

    for <<r, g, b, a <- Raster.to_rgba_binary(sprite.raster)>>, into: <<>> do
      {tr, tg, tb, ta} = fun.({r, g, b, a})
      <<tr, tg, tb, ta>>
    end
  end
end
