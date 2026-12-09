defmodule Cauldron2D.Projection.CanvasNativeTest do
  @moduledoc """
  Stamps laid on a deferred canvas in C and in Elixir give the same rows, opaque or mixed
  in, clipped at every edge.
  """

  use ExUnit.Case, async: true

  alias Cauldron2D.Projection.Canvas
  alias Cauldron2D.Projection.Canvas.Native

  defp image(width, height) do
    rgba =
      for _pixel <- 1..(width * height), into: <<>> do
        <<:rand.uniform(256) - 1, :rand.uniform(256) - 1, :rand.uniform(256) - 1,
          Enum.random([0, 90, 200, 255])>>
      end

    %{width: width, height: height, rgba: rgba}
  end

  test "the library is built, so both are being compared" do
    assert Native.available?()
  end

  for opacities <- [[1.0], [0.35], [1.0, 0.5, 0.0, 0.8], [{:veil, 0.3}, 1.0, {:veil, 0.6}]] do
    test "agree on stamps at #{inspect(opacities)}" do
      :rand.seed(:exsss, {1, 2, length(unquote(opacities))})
      stamps = for _index <- 1..40, do: Canvas.stamp(image(:rand.uniform(30), :rand.uniform(30)))

      deferred =
        stamps
        |> Enum.with_index()
        |> Enum.reduce(Canvas.deferred(Canvas.new(64, 48, {20, 30, 40})), fn {stamp, index},
                                                                             acc ->
          at = {:rand.uniform(90) - 30, :rand.uniform(80) - 30}

          Canvas.paint(
            acc,
            stamp,
            at,
            Enum.at(unquote(opacities), rem(index, length(unquote(opacities))))
          )
        end)

      assert Canvas.settled(deferred).rows == Canvas.settled(deferred, native: false).rows
    end
  end
end
