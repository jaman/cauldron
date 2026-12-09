defmodule Cauldron2D.Projection.LightingNativeTest do
  @moduledoc """
  The light function, the bake of a light map and the pass over a picture, each in C and
  in Elixir, agree to the byte.
  """

  use ExUnit.Case, async: false

  alias Cauldron2D.Atlas
  alias Cauldron2D.Projection.{Light, Lighting, Volume}
  alias Cauldron2D.Projection.Lighting.{Lightmap, Native, Pass, Shade, World}
  alias FrenchCurve.Raster

  @tile 8

  setup_all do
    Atlas.new(:lighting_native_test, tile: @tile, void: {6, 7, 11})
    |> Atlas.put(:stone, Raster.new(@tile, @tile, background: {120, 120, 120, 255}))
    |> Atlas.put(:wall, Raster.new(@tile, @tile, background: {160, 120, 80, 255}), height: 2)
    |> Atlas.put(:pillar, Raster.new(@tile, @tile, background: {200, 200, 210, 255}), height: 1)
    |> Atlas.install()

    :ok
  end

  defp atlas, do: Atlas.fetch(:lighting_native_test)

  defp cell({x, 2}) when x in [3, 4], do: {:stone, [:wall], nil}
  defp cell({5, 5}), do: {:stone, [:pillar], nil}
  defp cell({1, 6}), do: {:stone, [:pillar, :pillar], nil}
  defp cell({x, _y}) when x < -2, do: :void
  defp cell(_position), do: {:stone, [], nil}

  defp lights do
    [
      Light.new(at: {2.5, 4.5}, height: 0.6, color: {255, 200, 120}, reach: 5.0),
      Light.new(
        at: {6.2, 1.4},
        height: 2.5,
        color: {120, 160, 255},
        reach: 4.0,
        falloff: :linear
      ),
      Light.new(
        at: {4.0, 6.5},
        height: 0.2,
        color: {255, 80, 80},
        reach: 3.0,
        falloff: :sharp,
        shadow: false
      ),
      Light.new(
        at: {0.5, 0.5},
        height: 1.0,
        color: {80, 255, 120},
        intensity: 1.6,
        reach: 6.0,
        falloff: {:curve, [1.0, 0.8, 0.3, 0.1, 0.0]},
        group: :far
      )
    ]
  end

  defp encoded, do: Enum.map(lights(), &Light.encode(&1, 1.0))

  defp random_pixels(count) do
    for _index <- 1..count, into: <<>> do
      <<:rand.uniform(256) - 1, :rand.uniform(256) - 1, :rand.uniform(256) - 1,
        :rand.uniform(256) - 1>>
    end
  end

  defp random_light, do: {:rand.uniform() * 1.4, :rand.uniform() * 1.4, :rand.uniform() * 1.4}

  test "the library is built, so both are being compared" do
    assert Native.available?()
  end

  describe "the light function" do
    for {glow, bands} <- [{0.0, 0}, {0.1, 0}, {0.35, 0}, {0.1, 4}, {0.2, 7}] do
      test "agrees with glow #{glow} and #{bands} bands" do
        :rand.seed(:exsss, {7, 11, 13})
        pixels = random_pixels(400)
        lights = for _index <- 1..400, do: {random_light(), random_light()}

        packed =
          for {{ar, ag, ab}, {lr, lg, lb}} <- lights, into: <<>> do
            <<ar::float-native-64, ag::float-native-64, ab::float-native-64, lr::float-native-64,
              lg::float-native-64, lb::float-native-64>>
          end

        assert Native.light(pixels, packed, {unquote(glow), unquote(bands)}) ==
                 Shade.in_elixir(pixels, lights, unquote(glow), unquote(bands))
      end
    end
  end

  describe "the bake" do
    for {shading, shadows, n} <- [{0.5, 1, 4}, {0.0, 1, 2}, {1.0, 0, 3}, {0.7, 1, 8}] do
      test "agrees with shading #{shading}, shadows #{shadows}, #{n} samples" do
        world = World.build(atlas(), &cell/1, {-10, -10, 18, 18}, {30, 40, 60}, true)
        spec = %{n: unquote(n), settings: {0.1, unquote(shading), 0, 1, unquote(shadows)}}

        for chunk <- [{0, 0}, {-1, 0}, {0, -1}, {-1, -1}] do
          {cx, cy} = chunk

          assert Native.bake(
                   {cx, cy, Lightmap.chunk()},
                   World.encode(world),
                   encoded(),
                   spec.n,
                   spec.settings
                 ) ==
                   Lightmap.in_elixir(encoded(), world, chunk, spec),
                 "chunk #{inspect(chunk)} differs"
        end
      end
    end
  end

  defp ground_plan do
    {:ground,
     Volume.ground_plan(
       fn {px, py} -> {px / 6 - 1.5, py / 6 - 1.0} end,
       Volume.eyeline({8.0, 4.0}, {-8.0, 4.0}, 8.0)
     )}
  end

  defp eye_plan do
    {:eye,
     Volume.eye_plan({2.5, 4.5, 0.6}, fn {px, py} ->
       side = (px - 24) / 30
       {1.0 - 0.2 * side, 0.3 + side, (20 - py) / 30}
     end)}
  end

  defp where(count, top) do
    for _index <- 1..count, into: <<>> do
      value = :rand.uniform(top * 256) - 1
      <<:rand.uniform(8) - 1, div(value, 256), rem(value, 256), 255>>
    end
  end

  defp canvas(width, height, where) do
    pixels = random_pixels(width * height)
    rows = Map.new(0..(height - 1), &{&1, binary_part(pixels, &1 * width * 4, width * 4)})
    canvas = %{width: width, height: height, rows: rows}

    case where do
      nil ->
        canvas

      binary ->
        where_rows =
          Map.new(0..(height - 1), &{&1, binary_part(binary, &1 * width * 4, width * 4)})

        Map.put(canvas, :where, %{width: width, height: height, rows: where_rows})
    end
  end

  defp both(lighting, plan, canvas, opts) do
    box = {-3, -3, 10, 10}
    native = Pass.new(lighting, atlas(), &cell/1, box, plan, opts)
    elixir = Pass.new(lighting, atlas(), &cell/1, box, plan, [native: false] ++ opts)
    {Pass.shade(native, canvas), Pass.shade(elixir, canvas)}
  end

  defp lighting(fields) do
    {lit, unlit} = Enum.split_with(lights(), &(&1.reach > 3.5))

    Lighting.new(
      [
        ambient: {40, 50, 90},
        baked: lit,
        live: unlit ++ [Light.new(at: {3.3, 3.1}, height: 0.9, reach: 4.5)]
      ] ++
        fields
    )
  end

  @variants [
    [],
    [filter: :nearest],
    [live_on: :map],
    [bands: 5, glow: 0.3],
    [shading: 0.0],
    [shadows: false],
    [levels: %{far: 0.4}],
    [resolution: 1],
    [ambient: &__MODULE__.region/1, blend: true],
    [ambient: &__MODULE__.region/1, blend: false]
  ]

  @doc false
  def region({x, _y}) when x < 4, do: {20, 30, 70}
  def region(_tile), do: {90, 70, 40}

  describe "the pass" do
    for {fields, index} <- Enum.with_index(@variants) do
      test "agrees for rays from the ground, variant #{index}" do
        :rand.seed(:exsss, {3, 5, unquote(index)})
        canvas = canvas(48, 40, where(48 * 40, 3))

        {native, elixir} =
          both(lighting(unquote(Macro.escape(fields))), ground_plan(), canvas, [])

        assert native.rows == elixir.rows
        assert native.where.rows == elixir.where.rows
      end

      test "agrees for rays from an eye, with fog, variant #{index}" do
        :rand.seed(:exsss, {5, 7, unquote(index)})
        canvas = canvas(48, 40, where(48 * 40, 20))
        fog = [fog: {{24, 30, 58}, 12.0, 6}]
        {native, elixir} = both(lighting(unquote(Macro.escape(fields))), eye_plan(), canvas, fog)

        assert native.rows == elixir.rows
        assert native.where.rows == elixir.where.rows
      end

      test "agrees seen from straight above, variant #{index}" do
        :rand.seed(:exsss, {11, 13, unquote(index)})
        canvas = canvas(40, 40, nil)

        plan =
          {:ground,
           Volume.ground_plan(fn {px, py} -> {px / 4 - 2.0, py / 4 - 2.0} end, {0.0, 0.0, 1.0})}

        {native, elixir} = both(lighting(unquote(Macro.escape(fields))), plan, canvas, [])

        assert native.rows == elixir.rows
      end
    end

    test "agrees over part of a picture, and lights nothing twice" do
      :rand.seed(:exsss, {17, 19, 23})
      canvas = canvas(48, 40, where(48 * 40, 3))
      box = {-3, -3, 10, 10}
      native = Pass.new(lighting([]), atlas(), &cell/1, box, ground_plan())
      elixir = Pass.new(lighting([]), atlas(), &cell/1, box, ground_plan(), native: false)

      twice = fn pass ->
        pass |> Pass.shade(canvas, {10, 8, 20, 14}) |> then(&Pass.shade(pass, &1))
      end

      once = Pass.shade(native, canvas)

      assert twice.(native).rows == twice.(elixir).rows
      assert twice.(native).rows == once.rows
    end
  end
end
