defmodule Cauldron3D.Scene.ShapeTest do
  use ExUnit.Case, async: true

  alias Cauldron3D.Scene.{Quat, Shape}
  alias Cauldron3D.Scene.Shape.{Convex, Query}

  defp supported(shape), do: {shape.position, &Shape.support(shape, &1)}

  test "two boxes a gap of 2 apart are 2 apart" do
    a = Shape.box({0.5, 0.5, 0.5})
    b = Shape.box({0.5, 0.5, 0.5}) |> Shape.at({3.0, 0.0, 0.0})
    assert {:separated, gap, _on_a, _on_b} = Convex.distance(supported(a), supported(b))
    assert_in_delta gap, 2.0, 1.0e-9
  end

  test "spheres overlap when their centers are closer than their radii added" do
    a = Shape.sphere(1.0)
    assert Query.overlap?(a, Shape.sphere(1.0) |> Shape.at({1.9, 0.0, 0.0}))
    refute Query.overlap?(a, Shape.sphere(1.0) |> Shape.at({2.1, 0.0, 0.0}))
  end

  test "a capsule reaches a sphere beside the end of its segment" do
    capsule = Shape.capsule(1.0, 0.5)
    assert Query.overlap?(capsule, Shape.sphere(0.25) |> Shape.at({0.0, 1.7, 0.0}))
    refute Query.overlap?(capsule, Shape.sphere(0.25) |> Shape.at({0.0, 1.8, 0.0}))
  end

  test "a box turned 45 degrees reaches half its diagonal along x" do
    box =
      Shape.box({1.0, 1.0, 1.0})
      |> Shape.at({0.0, 0.0, 0.0}, Quat.axis_angle({0.0, 1.0, 0.0}, :math.pi() / 4))

    {x, _y, _z} = Shape.support(box, {1.0, 0.0, 0.0})
    assert_in_delta x, :math.sqrt(2.0), 1.0e-9
  end

  test "a ray down meets the top of a box with the box's top as its normal" do
    box = Shape.box({1.0, 0.5, 1.0}) |> Shape.at({0.0, 0.5, 0.0})
    hit = Query.raycast(box, {0.2, 5.0, 0.1}, {0.0, -1.0, 0.0}, 10.0)
    assert_in_delta hit.distance, 4.0, 1.0e-3
    {nx, ny, nz} = hit.normal
    assert_in_delta ny, 1.0, 1.0e-3
    assert_in_delta nx, 0.0, 1.0e-3
    assert_in_delta nz, 0.0, 1.0e-3
  end

  test "a ray that passes a box meets nothing" do
    box = Shape.box({1.0, 0.5, 1.0})
    assert Query.raycast(box, {3.0, 5.0, 0.0}, {0.0, -1.0, 0.0}, 10.0) == nil
  end

  test "a sphere swept at a box stops where their surfaces meet" do
    sphere = Shape.sphere(0.5)
    wall = Shape.box({0.5, 0.5, 0.5}) |> Shape.at({3.0, 0.0, 0.0})

    trace =
      Query.sweep(sphere, {4.0, 0.0, 0.0}, [Shape.sphere(0.1) |> Shape.at({0.0, 9.0, 0.0}), wall])

    assert_in_delta trace.fraction, 0.5, 1.0e-3
    assert trace.index == 1
    {nx, _ny, _nz} = trace.normal
    assert_in_delta nx, -1.0, 1.0e-3
  end

  test "a mesh floor stops a ray and a falling box" do
    floor =
      Shape.mesh([
        {{-5.0, 0.0, -5.0}, {5.0, 0.0, -5.0}, {-5.0, 0.0, 5.0}},
        {{5.0, 0.0, -5.0}, {5.0, 0.0, 5.0}, {-5.0, 0.0, 5.0}}
      ])

    assert_in_delta Query.raycast(floor, {1.0, 3.0, 1.0}, {0.0, -1.0, 0.0}, 10.0).distance,
                    3.0,
                    1.0e-9

    crate = Shape.box({0.5, 0.5, 0.5}) |> Shape.at({0.0, 2.5, 0.0})
    trace = Query.sweep(crate, {0.0, -4.0, 0.0}, [floor])
    assert_in_delta trace.fraction, 0.5, 1.0e-3
    refute Query.overlap?(crate, floor)
    assert Query.overlap?(Shape.moved(crate, {0.0, -2.2, 0.0}), floor)
  end
end
