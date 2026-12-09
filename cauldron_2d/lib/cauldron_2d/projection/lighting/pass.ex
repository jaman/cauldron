defmodule Cauldron2D.Projection.Lighting.Pass do
  @moduledoc """
  One picture's lighting as a projection runs it: the world round what the picture shows,
  the light maps and lights that reach it, and the pass that lights a canvas.

      pass = Pass.new(lighting, atlas, cell, {left, top, right, bottom}, {:ground, plan})
      canvas = Pass.shade(pass, canvas)

  `box` is the tiles, inclusive, the picture can show. `plan` is `{:ground, plan}` for a
  projection whose rays start on the ground and all run one way, or `{:eye, plan}` for
  one whose rays start at an eye, `plan` being the `Cauldron2D.Projection.Volume` plan the
  projection draws volumes with.

  A canvas carrying a `:where` canvas (`Cauldron2D.Projection.Lighting.Where`) is lit by
  what each pixel shows. One without is a picture seen from straight above whose every
  pixel shows the top of its tile. `shade/3` lights only pixels not yet lit and marks the
  ones it lights, so a projection that tints part of its picture between painting things,
  as volumes do, lights that part first and the rest at the end.

  ## Options

    * `:fog` — `{color, range, levels}`, mixing a lit pixel towards `color` by its depth
      in `levels` steps, nothing near and all of it at `range`, as first person and
      mode 7 fade. Only for `:eye` plans. Default none
    * `:native` — `false` works in Elixir even where the library built, which is how the
      two are checked against each other. Default `true`
  """

  alias Cauldron2D.Atlas
  alias Cauldron2D.Projection.{Canvas, Light, Lighting}
  alias Cauldron2D.Projection.Lighting.{Lightmap, Native, Shade, World}

  @enforce_keys [:world, :maps, :lights, :upright, :settings, :plan, :fog, :native]
  defstruct [:world, :maps, :lights, :upright, :settings, :plan, :fog, :native]

  @type box :: {integer(), integer(), integer(), integer()}
  @type t :: %__MODULE__{}

  @kinds %{ground: 0, eye: 1}

  @doc """
  The lighting of one picture, or `nil` for `nil`: `lighting` as
  `Cauldron2D.Projection.Lighting.new/1` takes it, `cell` the projection's own
  `fn {x, y} -> cell end`.
  """
  @spec new(
          Lighting.t() | keyword() | map() | nil,
          Atlas.t(),
          ({integer(), integer()} -> term()),
          box(),
          {:ground | :eye, map()},
          keyword()
        ) :: t() | nil
  def new(lighting, atlas, cell, box, plan, opts \\ [])

  def new(nil, _atlas, _cell, _box, _plan, _opts), do: nil

  def new(lighting, atlas, cell, box, plan, opts) do
    lighting = Lighting.new(lighting)
    margin = margin(lighting.baked ++ lighting.live)
    shown = if lighting.baked == [], do: box, else: Lightmap.aligned(box)
    world = World.build(atlas, cell, grown(shown, margin), lighting.ambient, lighting.blend)
    settings = settings(lighting)
    table = atlas.name && Atlas.cache(atlas.name)
    native = Keyword.get(opts, :native, true)
    shape = %{n: lighting.resolution, settings: settings, margin: margin, native: native}

    %__MODULE__{
      world: world,
      maps:
        baked_maps(lighting, world, box, Map.put(shape, :table, table)) ++
          live_map(lighting, world, box, shape),
      lights:
        if(lighting.live_on == :pixels, do: reaching(lighting, lighting.live, box), else: []),
      upright: reaching(lighting, lighting.baked, box),
      settings: settings,
      plan: encode_plan(plan),
      fog: fog(Keyword.get(opts, :fog)),
      native: native
    }
  end

  defp margin([]), do: 0
  defp margin(lights), do: (lights |> Enum.map(& &1.reach) |> Enum.max() |> ceil()) + 1

  defp grown({left, top, right, bottom}, margin),
    do: {left - margin, top - margin, right + margin, bottom + margin}

  defp settings(lighting),
    do:
      {lighting.glow / 1, lighting.shading / 1, lighting.bands,
       if(lighting.filter == :smooth, do: 1, else: 0), if(lighting.shadows, do: 1, else: 0)}

  defp baked_maps(lighting, world, box, shape) do
    lighting.baked
    |> Enum.group_by(& &1.group)
    |> Enum.map(fn {group, lights} -> {Map.get(lighting.levels, group, 1.0), lights} end)
    |> Enum.filter(fn {level, _lights} -> level > 0 end)
    |> Enum.map(fn {level, lights} ->
      encoded = Enum.map(lights, &Light.encode(&1, 1.0))
      {_glow, shading, _bands, _smooth, shadows} = shape.settings
      key = :erlang.phash2({encoded, shape.n, shading, shadows})
      Lightmap.build(encoded, world, box, Map.merge(shape, %{level: level, key: key}))
    end)
  end

  defp live_map(%{live_on: :map, live: [_ | _]} = lighting, world, box, shape) do
    encoded = Enum.map(lighting.live, &Light.encode(&1, Lighting.level(lighting, &1)))
    [Lightmap.build(encoded, world, box, Map.merge(shape, %{level: 1.0, key: nil, table: nil}))]
  end

  defp live_map(_lighting, _world, _box, _shape), do: []

  defp reaching(lighting, lights, {left, top, right, bottom}) do
    for light <- lights,
        level = Lighting.level(lighting, light),
        level > 0,
        {x, y} = light.at,
        nx = x |> max(left) |> min(right + 1),
        ny = y |> max(top) |> min(bottom + 1),
        (x - nx) * (x - nx) + (y - ny) * (y - ny) < light.reach * light.reach,
        do: Light.encode(light, level)
  end

  @doc """
  Rows of `{red, green, blue}` lit as a picture of one pixel a color, read along the
  pass's own rays, each pixel showing the top of its tile seen from straight above, as
  glyphs are lit. `nil` for a pass gives the rows back as they are.
  """
  @spec colors(t() | nil, [[{byte(), byte(), byte()}]]) :: [[{byte(), byte(), byte()}]]
  def colors(nil, rows), do: rows
  def colors(_pass, []), do: []

  def colors(pass, [first | _] = rows) do
    canvas = %{
      width: length(first),
      height: length(rows),
      rows:
        rows
        |> Enum.with_index()
        |> Map.new(fn {row, y} ->
          {y, for({red, green, blue} <- row, into: <<>>, do: <<red, green, blue, 255>>)}
        end)
    }

    lit = shade(pass, canvas)

    for y <- 0..(length(rows) - 1),
        do: for(<<red, green, blue, _alpha <- Map.fetch!(lit.rows, y)>>, do: {red, green, blue})
  end

  @doc """
  The same lighting read along other rays, `plan` as `new/6` takes it, for lighting a
  second picture of the same place, such as a figure drawn over the first.
  """
  @spec looking(t(), {:ground | :eye, map()}) :: t()
  def looking(%__MODULE__{} = pass, plan), do: %{pass | plan: encode_plan(plan)}

  defp encode_plan({kind, plan}) do
    {Map.fetch!(@kinds, kind), triple(plan.origin), triple(plan.origin_x), triple(plan.origin_y),
     triple(plan.direction), triple(plan.direction_x), triple(plan.direction_y)}
  end

  defp triple({x, y, z}), do: {x / 1, y / 1, z / 1}

  defp fog(nil), do: nil
  defp fog({{red, green, blue}, range, levels}), do: {red, green, blue, range / 1, levels}

  @doc """
  `canvas` with the pixels inside `rect` lit, `{left, top, width, height}`, or all of it
  for `nil`. Pixels already lit are left alone. `nil` for a pass leaves the canvas as it
  is.
  """
  @spec shade(t() | nil, Canvas.t(), {integer(), integer(), pos_integer(), pos_integer()} | nil) ::
          Canvas.t()
  def shade(pass, canvas, rect \\ nil)

  def shade(nil, canvas, _rect), do: canvas

  def shade(pass, canvas, nil), do: shade(pass, canvas, {0, 0, canvas.width, canvas.height})

  def shade(pass, canvas, {left, top, width, height}) do
    canvas = Canvas.settled(canvas)
    right = min(left + width, canvas.width)
    bottom = min(top + height, canvas.height)
    left = max(left, 0)
    top = max(top, 0)

    if right <= left or bottom <= top,
      do: canvas,
      else: lit_rect(pass, canvas, {left, top, right - left, bottom - top})
  end

  defp lit_rect(pass, canvas, {left, top, width, height} = rect) do
    pixels = cut(canvas, rect)
    where = if Map.has_key?(canvas, :where), do: cut(canvas.where, rect), else: <<>>
    plan = rebased(pass.plan, left, top)

    {lit, marked} =
      if pass.native and Native.available?(),
        do:
          Native.shade(
            pixels,
            {width, height},
            where,
            plan,
            {World.encode(pass.world), pass.maps, pass.lights, pass.upright, pass.settings},
            pass.fog
          ),
        else: in_elixir(pass, pixels, where, {width, height}, plan)

    canvas
    |> spliced(lit, rect)
    |> then(&if(where == <<>>, do: &1, else: %{&1 | where: spliced(&1.where, marked, rect)}))
  end

  defp cut(canvas, {left, top, width, height}) do
    for y <- top..(top + height - 1)//1,
        into: <<>>,
        do: binary_part(Map.fetch!(canvas.rows, y), left * 4, width * 4)
  end

  defp spliced(%{width: width, height: height} = canvas, binary, {0, 0, width, height}),
    do: %{
      canvas
      | rows: Map.new(0..(height - 1)//1, &{&1, binary_part(binary, &1 * width * 4, width * 4)})
    }

  defp spliced(canvas, binary, {left, top, width, height}) do
    rows =
      Enum.reduce(0..(height - 1)//1, canvas.rows, fn index, acc ->
        segment = binary_part(binary, index * width * 4, width * 4)

        Map.update!(acc, top + index, fn row ->
          <<binary_part(row, 0, left * 4)::binary, segment::binary,
            binary_part(row, (left + width) * 4, (canvas.width - left - width) * 4)::binary>>
        end)
      end)

    %{canvas | rows: rows}
  end

  defp rebased(
         {kind, origin, origin_x, origin_y, direction, direction_x, direction_y},
         left,
         top
       ),
       do:
         {kind, moved(origin, origin_x, origin_y, left, top), origin_x, origin_y,
          moved(direction, direction_x, direction_y, left, top), direction_x, direction_y}

  defp moved({x, y, z}, {ax, ay, az}, {bx, by, bz}, across, down),
    do: {x + ax * across + bx * down, y + ay * across + by * down, z + az * across + bz * down}

  @doc false
  @spec in_elixir(t(), binary(), binary(), {pos_integer(), pos_integer()}, tuple()) ::
          {binary(), binary()}
  def in_elixir(pass, pixels, where, {width, height}, plan) do
    {lit, marked} =
      for row <- 0..(height - 1)//1, column <- 0..(width - 1)//1, reduce: {[], []} do
        {lit, marked} ->
          offset = (row * width + column) * 4
          pixel = binary_part(pixels, offset, 4)
          shown = if where == <<>>, do: nil, else: binary_part(where, offset, 4)
          {pixel, shown} = pixel_lit(pass, plan, {column, row}, pixel, shown)
          {[pixel | lit], [shown || <<>> | marked]}
      end

    {lit |> Enum.reverse() |> IO.iodata_to_binary(),
     marked |> Enum.reverse() |> IO.iodata_to_binary()}
  end

  defp pixel_lit(pass, plan, place, pixel, nil) do
    {pixel, _marked} = pixel_lit(pass, plan, place, pixel, <<1, 0, 0, 255>>)
    {pixel, nil}
  end

  defp pixel_lit(_pass, _plan, _place, pixel, <<code, _::binary>> = shown)
       when code == 0 or code > 7,
       do: {pixel, shown}

  defp pixel_lit(pass, plan, {column, row}, pixel, <<code, high, low, last>> = shown) do
    value = (high * 256 + low) / 256.0
    point = point_of(plan, column, row, value)

    case placed(pass.world, code, point) do
      nil -> {pixel, shown}
      point -> {lit_pixel(pass, plan, pixel, code, point, value), <<0, high, low, last>>}
    end
  end

  defp point_of(
         {kind, origin, origin_x, origin_y, direction, direction_x, direction_y},
         column,
         row,
         value
       ) do
    {sx, sy, sz} = stepped(origin, origin_x, origin_y, column, row)
    {hx, hy, hz} = stepped(direction, direction_x, direction_y, column, row)

    along =
      cond do
        kind == 1 -> value
        hz != 0.0 -> value / hz
        true -> 0.0
      end

    if kind == 0,
      do: {sx + along * hx, sy + along * hy, value},
      else: {sx + along * hx, sy + along * hy, sz + along * hz}
  end

  defp stepped({x, y, z}, {ax, ay, az}, {bx, by, bz}, column, row),
    do: {x + column * ax + row * bx, y + column * ay + row * by, z + column * az + row * bz}

  defp placed(world, 1, {px, py, _pz}) do
    {x, y} = {floor(px), floor(py)}
    if World.missing?(world, x, y), do: nil, else: {px, py, World.stories(world, x, y) / 1}
  end

  defp placed(_world, code, {px, py, pz}) when code in [3, 4], do: {:math.floor(px + 0.5), py, pz}
  defp placed(_world, code, {px, py, pz}) when code in [5, 6], do: {px, :math.floor(py + 0.5), pz}
  defp placed(_world, _code, point), do: point

  defp lit_pixel(
         pass,
         {kind, _o, _ox, _oy, _d, _dx, _dy},
         pixel,
         code,
         {px, py, _pz} = point,
         value
       ) do
    {glow, _shading, bands, smooth, _shadows} = pass.settings
    ambient = World.ambient_at(pass.world, px, py)

    lamps =
      if tabled?(pass.world, code, point),
        do:
          Enum.reduce(
            pass.maps,
            {0.0, 0.0, 0.0},
            &Lightmap.look_up(&1, pass.world, smooth == 1, point, code, &2)
          ),
        else: Shade.gather(pass.upright, pass.world, pass.settings, point, code, {0.0, 0.0, 0.0})

    lamps = Shade.gather(pass.lights, pass.world, pass.settings, point, code, lamps)

    pixel
    |> Shade.pixel(ambient, lamps, {glow, bands})
    |> fogged(pass.fog, kind, value)
  end

  defp tabled?(_world, code, _point) when code in [1, 2], do: true

  defp tabled?(world, code, point) when code in 3..6 do
    {x, y} = Lightmap.owner(code, point)
    World.stories(world, x, y) > 0
  end

  defp tabled?(_world, _code, _point), do: false

  defp fogged(pixel, nil, _kind, _value), do: pixel
  defp fogged(pixel, _fog, 0, _value), do: pixel

  defp fogged(<<red, green, blue, alpha>>, {fr, fg, fb, range, levels}, 1, value) do
    level = min(levels, trunc(max(value, 0.0) / range * levels))
    mix = level / levels

    <<Shade.fogged(red, fr, mix), Shade.fogged(green, fg, mix), Shade.fogged(blue, fb, mix),
      alpha>>
  end
end
