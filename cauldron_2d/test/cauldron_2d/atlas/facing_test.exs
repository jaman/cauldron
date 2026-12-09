defmodule Cauldron2D.Atlas.FacingTest do
  use ExUnit.Case, async: true

  alias Cauldron2D.Atlas.Facing

  doctest Facing

  @eight %{front: [], front_side: [], side: [], back_side: [], back: []}
  @three %{front: [], side: [], back: []}

  defp heading(degrees) do
    radians = degrees * :math.pi() / 180
    {:math.cos(radians), :math.sin(radians)}
  end

  defp choose(degrees, poses, mode \\ :upright) do
    {toward, across} = heading(degrees)
    Facing.choose(toward, across, poses, mode)
  end

  test "an art with three-quarter poses shows eight directions, the left ones mirrored" do
    assert for(degrees <- [0, 45, 90, 135, 180], do: choose(degrees, @eight)) == [
             {:front, false},
             {:front_side, false},
             {:side, false},
             {:back_side, false},
             {:back, false}
           ]

    assert for(degrees <- [-45, -90, -135], do: choose(degrees, @eight)) == [
             {:front_side, true},
             {:side, true},
             {:back_side, true}
           ]

    assert choose(22.0, @eight) == {:front, false}
    assert choose(23.0, @eight) == {:front_side, false}
  end

  test "a left-facing picture replaces the mirrored one" do
    poses = Map.merge(@eight, %{side_left: [], front_side_left: []})

    assert choose(-90, poses) == {:side_left, false}
    assert choose(-45, poses) == {:front_side_left, false}
    assert choose(-135, poses) == {:back_side, true}
  end

  test "an art with front, back and side keeps 60 degree cones" do
    assert choose(59, @three) == {:front, false}
    assert choose(61, @three) == {:side, false}
    assert choose(-61, @three) == {:side, true}
    assert choose(119, @three) == {:side, false}
    assert choose(121, @three) == {:back, false}
    assert choose(-30, @three) == {:front, false}
  end

  test "a diagonal view picks front or back and mirrors both" do
    assert choose(90, @three, :diagonal) == {:front, false}
    assert choose(-80, @three, :diagonal) == {:front, true}
    assert choose(100, @three, :diagonal) == {:back, false}
    assert choose(-100, @three, :diagonal) == {:back, true}
    assert choose(-90, @eight, :diagonal) == {:side, true}
  end
end
