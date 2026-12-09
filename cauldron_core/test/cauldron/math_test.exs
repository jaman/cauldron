defmodule Cauldron.MathTest do
  use ExUnit.Case, async: true

  alias Cauldron.Math

  @angles for step <- -3000..3000, do: step * 0.0173

  defp within?(ours, theirs, units),
    do: abs(ours - theirs) <= units * 2.220446049250313e-16 * max(1.0, abs(theirs))

  test "trigonometry agrees with the C library to two units in the last place" do
    for angle <- @angles do
      assert within?(Math.sin(angle), :math.sin(angle), 2)
      assert within?(Math.cos(angle), :math.cos(angle), 2)
      assert within?(Math.atan(angle), :math.atan(angle), 2)
      assert within?(Math.atan2(angle, 1.3 - angle), :math.atan2(angle, 1.3 - angle), 2)
    end
  end

  test "exp and log agree with the C library to four units in the last place" do
    for power <- @angles, do: assert(within?(Math.exp(power / 8), :math.exp(power / 8), 4))
    for value <- 1..6000, do: assert(within?(Math.log(value * 0.11), :math.log(value * 0.11), 4))
  end

  test "whole powers multiply, and atan2 keeps its quadrants" do
    assert Math.pow(2, 10) == 1024.0
    assert Math.pow(0.5, -3) == 8.0
    assert Math.atan2(0.0, -1.0) == Math.pi()
    assert Math.atan2(-1.0, 0) == -Math.pi() / 2
  end
end
