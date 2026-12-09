defmodule Cauldron3D.Scene.BlockTest do
  use ExUnit.Case, async: true

  alias Cauldron3D.Scene.{Block, Mesh}
  alias Cauldron3D.Scene.Shape.Query

  test "every block's mesh has a part for each face it names" do
    for block <- [
          Block.box({2, 1, 3}),
          Block.wedge({2, 1, 3}),
          Block.stairs({2, 1.5, 3}, 6),
          Block.cylinder(1, 2),
          Block.arch({4, 4, 1}, 0.5)
        ] do
      assert length(Block.mesh(block).parts) == length(Block.faces(block))

      assert Enum.all?(Block.mesh(block).parts, fn {_first, count} ->
               count > 0 and rem(count, 3) == 0
             end)
    end
  end

  test "a ray down onto stairs lands on the step under it" do
    stairs = Block.shape(Block.stairs({2.0, 1.5, 3.0}, 6))
    front = Query.raycast(stairs, {0.0, 5.0, 1.4}, {0.0, -1.0, 0.0}, 10.0)
    back = Query.raycast(stairs, {0.0, 5.0, -1.4}, {0.0, -1.0, 0.0}, 10.0)
    assert_in_delta front.distance, 5.0 - 0.25, 1.0e-3
    assert_in_delta back.distance, 5.0 - 1.5, 1.0e-3
  end

  test "a ray down the middle of an arch passes under its crown and meets its top" do
    arch = Block.shape(Block.arch({4.0, 4.0, 1.0}, 0.5, 16))

    assert_in_delta Query.raycast(arch, {0.0, 10.0, 0.0}, {0.0, -1.0, 0.0}, 20.0).distance,
                    6.0,
                    1.0e-2

    assert Query.raycast(arch, {0.0, 1.0, 5.0}, {0.0, 0.0, -1.0}, 20.0) == nil
  end

  test "a wedge's slope is half way up at its middle" do
    wedge = Block.shape(Block.wedge({2.0, 1.0, 2.0}))

    assert_in_delta Query.raycast(wedge, {0.0, 5.0, 0.0}, {0.0, -1.0, 0.0}, 10.0).distance,
                    4.5,
                    1.0e-3

    assert Mesh.index_count(Block.mesh(Block.wedge({2.0, 1.0, 2.0}))) == 3 * (2 + 2 + 2 + 1 + 1)
  end
end
