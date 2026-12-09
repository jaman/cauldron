defmodule Cauldron2D.Projection.Lighting.Shade do
  @moduledoc """
  What a light does to a picture, the same arithmetic as `c_src/light_nif.c` in Elixir.

  The light function lights one channel of a pixel from two amounts of light, each
  `0.0` and up, `1.0` leaving a pixel as it is:

      out = clamp(round(value * (ambient + lamps) + glow * 255 * lamps), 0, 255)

  so light multiplies, then the lamps add a little of their own color, then the result
  is clamped. With `bands` above `0` the lamps' light is first rounded to the nearest
  `1 / bands`, which draws a lamp's pool as rings.

  `pixels/3` lights a run of pixels by light the caller worked out, which is how a
  picture a game draws itself is lit the way the projections light theirs. The rest is
  the arithmetic `Cauldron2D.Projection.Lighting.Pass` and `Lighting.Lightmap` work in
  Elixir when the library did not build.

  A surface code says what a point is: `1` the top of its tile seen as the ground, `2` a
  top at the height given, `3` to `6` a face looking east, west, south and north, `7`
  something upright with no face, `0` nothing to light.
  """

  alias Cauldron2D.Projection.Lighting.{Native, World}

  @type light :: tuple()
  @type rgb :: {float(), float(), float()}
  @type settings :: {float(), float(), non_neg_integer(), 0 | 1, 0 | 1}

  @nudge 1 / 1024
  @far 1.0e30
  @normals %{
    0 => {0.0, 0.0, 0.0},
    1 => {0.0, 0.0, 1.0},
    2 => {0.0, 0.0, 1.0},
    3 => {1.0, 0.0, 0.0},
    4 => {-1.0, 0.0, 0.0},
    5 => {0.0, 1.0, 0.0},
    6 => {0.0, -1.0, 0.0},
    7 => {0.0, 0.0, 0.0}
  }

  @doc """
  `pixels`, RGBA, each lit by its own pair of lights: `lights` is `[{ambient, lamps}]`,
  one pair a pixel, each a `{red, green, blue}` of `0.0` and up. `glow` and `bands` are as
  the module documentation describes them.
  """
  @spec pixels(binary(), [{rgb(), rgb()}], number(), non_neg_integer()) :: binary()
  def pixels(pixels, lights, glow, bands) do
    if Native.available?(),
      do: Native.light(pixels, packed(lights), {glow / 1, bands}),
      else: in_elixir(pixels, lights, glow / 1, bands)
  end

  defp packed(lights) do
    for {{ar, ag, ab}, {lr, lg, lb}} <- lights, into: <<>> do
      <<ar / 1::float-native-64, ag / 1::float-native-64, ab / 1::float-native-64,
        lr / 1::float-native-64, lg / 1::float-native-64, lb / 1::float-native-64>>
    end
  end

  @doc false
  @spec in_elixir(binary(), [{rgb(), rgb()}], float(), non_neg_integer()) :: binary()
  def in_elixir(pixels, lights, glow, bands) do
    pixels
    |> then(&for(<<pixel::binary-4 <- &1>>, do: pixel))
    |> Enum.zip(lights)
    |> Enum.map(fn {pixel, {ambient, lamps}} -> pixel(pixel, ambient, lamps, {glow, bands}) end)
    |> IO.iodata_to_binary()
  end

  @doc "One pixel lit by `ambient` and `lamps`, its opacity kept."
  @spec pixel(binary(), rgb(), rgb(), {float(), non_neg_integer()}) :: binary()
  def pixel(<<red, green, blue, alpha>>, {ar, ag, ab}, {lr, lg, lb}, {glow, bands}) do
    <<channel(red, ar, lr, glow, bands), channel(green, ag, lg, glow, bands),
      channel(blue, ab, lb, glow, bands), alpha>>
  end

  @doc "One channel of the light function."
  @spec channel(byte(), float(), float(), float(), non_neg_integer()) :: byte()
  def channel(value, ambient, lamp, glow, bands) do
    lamp = banded(lamp, bands)
    byte(value * (ambient + lamp) + glow * 255.0 * lamp)
  end

  defp banded(lamp, 0), do: lamp
  defp banded(lamp, bands), do: :math.floor(lamp * bands + 0.5) / bands

  @doc "One channel mixed towards `color` by `mix`, as fog is."
  @spec fogged(byte(), byte(), float()) :: byte()
  def fogged(value, color, mix), do: byte(value + (color - value) * mix)

  defp byte(value), do: value |> round() |> max(0) |> min(255)

  @doc "A light's fade at `q`, its distance over its reach."
  @spec falloff(light(), float()) :: float()
  def falloff({_x, _y, _z, _r, _g, _b, _reach, 0, _shadow, _curve}, q), do: 1.0 - q

  def falloff({_x, _y, _z, _r, _g, _b, _reach, 1, _shadow, _curve}, q) do
    w = 1.0 - q * q
    w * w
  end

  def falloff({_x, _y, _z, _r, _g, _b, _reach, 2, _shadow, _curve}, q) do
    w = 1.0 - q
    w * w
  end

  def falloff({_x, _y, _z, _r, _g, _b, _reach, 3, _shadow, curve}, q), do: along(curve, q)

  defp along(curve, q) do
    points = div(byte_size(curve), 8)
    position = q * (points - 1)
    index = trunc(:math.floor(position))

    cond do
      points == 1 ->
        point(curve, 0)

      index >= points - 1 ->
        point(curve, points - 1)

      true ->
        point(curve, index) + (point(curve, index + 1) - point(curve, index)) * (position - index)
    end
  end

  defp point(curve, index) do
    <<value::float-native-64>> = binary_part(curve, index * 8, 8)
    value
  end

  @doc """
  Whether a standing tile rises above the line from `{ax, ay, az}` to `{bx, by, bz}`
  anywhere before the line reaches the tile the second point is in.
  """
  @spec blocked?(World.t(), {float(), float(), float()}, {float(), float(), float()}) :: boolean()
  def blocked?(world, {ax, ay, az}, {bx, by, bz}) do
    x = floor(ax)
    y = floor(ay)
    {dx, dy, dz} = {bx - ax, by - ay, bz - az}
    delta_x = if dx != 0.0, do: abs(1.0 / dx), else: @far
    delta_y = if dy != 0.0, do: abs(1.0 / dy), else: @far

    walk(world, %{
      x: x,
      y: y,
      end_x: floor(bx),
      end_y: floor(by),
      step_x: if(dx > 0.0, do: 1, else: -1),
      step_y: if(dy > 0.0, do: 1, else: -1),
      delta_x: delta_x,
      delta_y: delta_y,
      max_x: first_crossing(dx, x, ax, delta_x),
      max_y: first_crossing(dy, y, ay, delta_y),
      t: 0.0,
      az: az,
      dz: dz,
      left: abs(floor(bx) - x) + abs(floor(by) - y) + 1
    })
  end

  defp first_crossing(d, cell, start, delta) when d > 0.0, do: (cell + 1 - start) * delta
  defp first_crossing(d, cell, start, delta) when d < 0.0, do: (start - cell) * delta
  defp first_crossing(_d, _cell, _start, _delta), do: @far

  defp walk(_world, %{left: left}) when left < 0, do: false
  defp walk(_world, %{x: x, y: y, end_x: x, end_y: y}), do: false

  defp walk(world, ray) do
    leave = min(min(ray.max_x, ray.max_y), 1.0)
    enter_z = ray.az + ray.t * ray.dz
    leave_z = ray.az + leave * ray.dz
    low = min(enter_z, leave_z)

    cond do
      World.stories(world, ray.x, ray.y) > low -> true
      leave >= 1.0 -> false
      true -> walk(world, stepped(ray))
    end
  end

  defp stepped(%{max_x: max_x, max_y: max_y} = ray) when max_x < max_y,
    do: %{ray | t: max_x, max_x: max_x + ray.delta_x, x: ray.x + ray.step_x, left: ray.left - 1}

  defp stepped(ray),
    do: %{
      ray
      | t: ray.max_y,
        max_y: ray.max_y + ray.delta_y,
        y: ray.y + ray.step_y,
        left: ray.left - 1
    }

  @doc """
  The light `lights` give point `point` on a surface of `code`, added to `sum`: each by
  its falloff and by how squarely the surface faces it as `shading` asks. A light that
  casts shadows gives nothing where its shadow falls nor to a surface facing away from
  it; one that does not gives a surface facing away what `shading` leaves.
  """
  @spec gather([light()], World.t(), settings(), {float(), float(), float()}, 0..7, rgb()) ::
          rgb()
  def gather(lights, world, {_glow, shading, _bands, _smooth, shadows}, point, code, sum) do
    normal = Map.fetch!(@normals, code)
    faced? = code >= 1 and code <= 6

    Enum.reduce(lights, sum, fn light, acc ->
      add(acc, contribution(light, world, {shading, shadows, faced?}, point, normal))
    end)
  end

  defp add(sum, nil), do: sum

  defp add({sr, sg, sb}, {red, green, blue, weight}),
    do: {sr + red * weight, sg + green * weight, sb + blue * weight}

  defp contribution(light, world, rules, {px, py, pz}, normal) do
    {lx, ly, lz, red, green, blue, reach, _kind, _shadow, _curve} = light
    {dx, dy, dz} = {lx - px, ly - py, lz - pz}
    distance_squared = dx * dx + dy * dy + dz * dz

    if distance_squared >= reach * reach do
      nil
    else
      distance = :math.sqrt(distance_squared)
      strength = falloff(light, distance / reach)

      weighed(
        light,
        world,
        rules,
        {{px, py, pz}, {dx, dy, dz}, distance, normal},
        strength,
        {red, green, blue}
      )
    end
  end

  defp weighed(_light, _world, _rules, _geometry, strength, _color) when strength <= 0.0, do: nil

  defp weighed(light, world, {shading, shadows, faced?}, geometry, strength, {red, green, blue}) do
    {point, offset, distance, normal} = geometry
    casts? = shadows == 1 and elem(light, 8) == 1
    facing = facing(faced?, casts?, shading, offset, distance, normal)

    cond do
      facing <= 0.0 -> nil
      casts? and shadowed?(light, world, point, normal) -> nil
      true -> {red, green, blue, strength * facing}
    end
  end

  defp facing(false, _casts?, _shading, _offset, _distance, _normal), do: 1.0

  defp facing(true, casts?, shading, {dx, dy, dz}, distance, {nx, ny, nz}) do
    along = if distance > 0.0, do: (nx * dx + ny * dy + nz * dz) / distance, else: 1.0

    cond do
      along < 0.0 and casts? -> 0.0
      shading > 0.0 -> 1.0 - shading * (1.0 - max(along, 0.0))
      true -> 1.0
    end
  end

  defp shadowed?({lx, ly, lz, _r, _g, _b, _reach, _kind, _shadow, _curve}, world, point, normal) do
    {px, py, pz} = point
    {nx, ny, nz} = normal
    blocked?(world, {px + nx * @nudge, py + ny * @nudge, pz + nz * @nudge}, {lx, ly, lz})
  end
end
