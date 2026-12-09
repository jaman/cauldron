defmodule Cauldron2D.Projection.FirstPersonNativeTest do
  @moduledoc """
  First person drawn in C and in Elixir gives the same picture, byte for byte: walls of
  several stories, tops seen from above, walls with see-through texels, figures, cells that
  are not there, lit and with a volume.
  """

  use ExUnit.Case, async: false

  alias Cauldron2D.Atlas
  alias Cauldron2D.Projection.FirstPerson
  alias Cauldron2D.Projection.FirstPerson.Native
  alias FrenchCurve.Raster

  @tile 8

  defp pattern(seed, {width, height} \\ {@tile, @tile}, open? \\ fn _x, _y -> false end) do
    pixels =
      for y <- 0..(height - 1), x <- 0..(width - 1), into: <<>> do
        alpha = if open?.(x, y), do: 0, else: 255

        <<rem(x * 31 + seed * 17, 256), rem(y * 47 + seed * 29, 256), rem(x * y + seed * 53, 256),
          alpha>>
      end

    Raster.from_rgba(width, height, pixels)
  end

  setup_all do
    Atlas.new(:fp_native_test, tile: @tile, void: {6, 7, 11})
    |> Atlas.put(:floor, pattern(1))
    |> Atlas.put(:wall, pattern(2),
      height: 1,
      faces: %{north: pattern(3), east: pattern(4), top: pattern(5)}
    )
    |> Atlas.put(:grille, pattern(6, {@tile, @tile}, fn x, _y -> rem(x, 2) == 1 end), height: 1)
    |> Atlas.put(:post, pattern(7, {@tile, 12}))
    |> Atlas.put(:hero, pattern(8, {@tile, 12}, fn x, y -> x == 0 and y < 3 end))
    |> Atlas.install()

    :ok
  end

  @doc false
  def cell({x, y}) when x < 0 or y < 0 or x > 15 or y > 15, do: :void
  def cell({x, y}) when x in [0, 15] or y in [0, 15], do: {:floor, [:wall, :wall], nil}
  def cell({6, y}) when y in 2..4, do: {:floor, [:wall, :wall], nil}
  def cell({4, 6}), do: {:floor, [:wall], nil}
  def cell({9, y}) when y in 5..7, do: {:floor, [:grille], nil}
  def cell({3, 3}), do: {:floor, [:post], nil}
  def cell({12, 12}), do: :void
  def cell(_position), do: {:floor, [], nil}

  defp drawn(opts) do
    base = [
      position: {2.5, 5.5},
      cell: &__MODULE__.cell/1,
      size: {96, 64},
      movers: [{:hero, {7.5, 7.5}, 0.0}, {:hero, {11.5, 4.5}, 2.0}]
    ]

    native = FirstPerson.render(:fp_native_test, base ++ opts)
    elixir = FirstPerson.render(:fp_native_test, base ++ opts ++ [native: false])
    {Raster.to_rgba_binary(native), Raster.to_rgba_binary(elixir)}
  end

  test "the library is built, so both are being compared" do
    assert Native.available?()
  end

  for eye <- [0.6, 1.4], heading <- [0.0, 1.2, 2.9, -2.0] do
    test "agree with the eye at #{eye}, heading #{heading}" do
      {native, elixir} = drawn(eye: unquote(eye), heading: unquote(heading))
      assert native == elixir
    end

    test "agree lit, with the eye at #{eye}, heading #{heading}" do
      lighting = [
        ambient: {40, 48, 90},
        baked: [[at: {5.5, 5.5}, height: 1.5, reach: 6.0, color: {255, 190, 120}]],
        live: [[at: {2.5, 6.5}, height: 0.9, reach: 4.0]]
      ]

      {native, elixir} = drawn(eye: unquote(eye), heading: unquote(heading), lighting: lighting)
      assert native == elixir
    end

    test "agree through a volume, with the eye at #{eye}, heading #{heading}" do
      volumes = [%{at: {5.0, 6.0}, shape: {:sphere, 1.5, 0.5}, color: {120, 232, 96}}]
      {native, elixir} = drawn(eye: unquote(eye), heading: unquote(heading), volumes: volumes)
      assert native == elixir
    end
  end
end
