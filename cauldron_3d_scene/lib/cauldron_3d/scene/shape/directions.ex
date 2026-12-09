defmodule Cauldron3D.Scene.Shape.Directions do
  @moduledoc """
  162 unit directions spread evenly over the sphere (an icosahedron's faces divided in
  four twice), and the points of a cloud furthest along each of them, which make a hull
  of at most 162 points lying within the cloud's own.

      Cauldron3D.Scene.Shape.Directions.extremes(model_points)
  """

  @phi (1 + :math.sqrt(5)) / 2

  @corners [
    {-1, @phi, 0},
    {1, @phi, 0},
    {-1, -@phi, 0},
    {1, -@phi, 0},
    {0, -1, @phi},
    {0, 1, @phi},
    {0, -1, -@phi},
    {0, 1, -@phi},
    {@phi, 0, -1},
    {@phi, 0, 1},
    {-@phi, 0, -1},
    {-@phi, 0, 1}
  ]

  @faces [
    {0, 11, 5},
    {0, 5, 1},
    {0, 1, 7},
    {0, 7, 10},
    {0, 10, 11},
    {1, 5, 9},
    {5, 11, 4},
    {11, 10, 2},
    {10, 7, 6},
    {7, 1, 8},
    {3, 9, 4},
    {3, 4, 2},
    {3, 2, 6},
    {3, 6, 8},
    {3, 8, 9},
    {4, 9, 5},
    {2, 4, 11},
    {6, 2, 10},
    {8, 6, 7},
    {9, 8, 1}
  ]

  @doc "The 162 directions."
  @spec all() :: [{float(), float(), float()}]
  def all do
    corners = Enum.map(@corners, &unit/1)

    @faces
    |> Enum.map(fn {a, b, c} ->
      {Enum.at(corners, a), Enum.at(corners, b), Enum.at(corners, c)}
    end)
    |> divided()
    |> divided()
    |> Enum.flat_map(fn {a, b, c} -> [a, b, c] end)
    |> Enum.uniq_by(fn {x, y, z} -> {Float.round(x, 9), Float.round(y, 9), Float.round(z, 9)} end)
  end

  @doc "The points of `points` furthest along each direction, without repeats."
  @spec extremes([{number(), number(), number()}]) :: [{number(), number(), number()}]
  def extremes(points) do
    all()
    |> Enum.map(fn {dx, dy, dz} ->
      Enum.max_by(points, fn {x, y, z} -> x * dx + y * dy + z * dz end)
    end)
    |> Enum.uniq()
  end

  defp divided(faces) do
    Enum.flat_map(faces, fn {a, b, c} ->
      ab = middle(a, b)
      bc = middle(b, c)
      ca = middle(c, a)
      [{a, ab, ca}, {b, bc, ab}, {c, ca, bc}, {ab, bc, ca}]
    end)
  end

  defp middle({a, b, c}, {d, e, f}), do: unit({(a + d) / 2, (b + e) / 2, (c + f) / 2})

  defp unit({x, y, z}) do
    size = :math.sqrt(x * x + y * y + z * z)
    {x / size, y / size, z / size}
  end
end
