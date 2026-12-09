defmodule Cauldron3D.WalkGridTest do
  use ExUnit.Case, async: true

  alias Cauldron3D.{Skeleton, WalkGrid}

  @bounds {{0.0, 0.0}, {4.0, 4.0}}

  defp level_quad({x0, z0}, {x1, z1}, y) do
    corners = [{x0, y, z0}, {x1, y, z0}, {x1, y, z1}, {x0, y, z1}]

    positions =
      for {x, y, z} <- corners,
          into: <<>>,
          do: <<x::little-float-32, y::little-float-32, z::little-float-32>>

    indices = for index <- [0, 2, 1, 0, 3, 2], into: <<>>, do: <<index::little-32>>
    {positions, indices, Skeleton.identity()}
  end

  test "a roof 2.5 up blocks only where the ground under it rises into the band" do
    roof = level_quad({1.0, 1.0}, {3.0, 3.0}, 2.5)

    refute WalkGrid.blocked?(WalkGrid.build(@bounds, [roof]), {2.0, 2.0})

    assert WalkGrid.blocked?(
             WalkGrid.build(@bounds, [roof], ground: fn _point -> 1.0 end),
             {2.0, 2.0}
           )
  end

  test "a walker stands on a curb within its climb and the curb blocks nothing" do
    curb = level_quad({1.0, 1.0}, {3.0, 3.0}, 0.15)
    grid = WalkGrid.build(@bounds, [curb])

    assert_in_delta WalkGrid.height(grid, {2.0, 2.0}), 0.15, 0.001
    assert_in_delta WalkGrid.height(grid, {0.5, 0.5}), 0.0, 0.001
    refute WalkGrid.blocked?(grid, {2.0, 2.0})
    refute WalkGrid.blocked?(grid, {0.95, 2.0})
  end
end
