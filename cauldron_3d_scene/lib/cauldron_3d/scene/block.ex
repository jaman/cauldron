if Code.ensure_loaded?(Cauldron.Math) do
  defmodule Cauldron3D.Scene.Block do
    @moduledoc """
    Blocks for laying out levels (with `cauldron_core`, whose `Cauldron.Math` gives every
    machine the same round shapes): a box, a wedge, stairs, a cylinder and an arch, each
    standing on `y = 0` and centered on `x = 0, z = 0`, made into a mesh (`mesh/1`) and a
    collision shape (`shape/1`).

    The mesh's parts are the block's faces, in the order `faces/1` names them, so an
    instance gives each face its own material and picture. Texture coordinates run one
    unit of the picture to one unit of the scene, so a picture tiles across a large face.

        stairs = Cauldron3D.Scene.Block.stairs({2.0, 1.5, 3.0}, 6)
        Cauldron3D.Scene.Block.faces(stairs)
        #=> [:treads, :risers, :sides, :back, :bottom]
        Cauldron3D.Scene.Block.mesh(stairs)
        Cauldron3D.Scene.Block.shape(stairs)

      * `box({w, h, d})`
      * `wedge({w, h, d})` — a ramp rising from the front (`+z`) to the back
      * `stairs({w, h, d}, steps)` — rising from the front to the back
      * `cylinder(radius, height, sides)` — `sides` around, 16 by default
      * `arch({w, h, d}, thickness, sides)` — a semicircular arch across `w`, `thickness`
        thick, on legs up to its spring, `sides` segments round, 8 by default
    """

    alias Cauldron3D.Scene.{Mesh, Shape}

    @enforce_keys [:kind, :size]
    defstruct [:kind, :size, steps: 4, sides: 16, thickness: 0.5]

    @type vec :: {float(), float(), float()}
    @type t :: %__MODULE__{
            kind: :box | :wedge | :stairs | :cylinder | :arch,
            size: vec(),
            steps: pos_integer(),
            sides: pos_integer(),
            thickness: float()
          }

    @doc "A box `w` wide, `h` high and `d` deep."
    @spec box({number(), number(), number()}) :: t()
    def box(size), do: %__MODULE__{kind: :box, size: positive(size)}

    @doc "A ramp rising from its front (`+z`) to the top of its back."
    @spec wedge({number(), number(), number()}) :: t()
    def wedge(size), do: %__MODULE__{kind: :wedge, size: positive(size)}

    @doc "Stairs of `steps` steps rising from the front to the back."
    @spec stairs({number(), number(), number()}, pos_integer()) :: t()
    def stairs(size, steps) when is_integer(steps) and steps > 0,
      do: %__MODULE__{kind: :stairs, size: positive(size), steps: steps}

    @doc "A cylinder of `radius` and `height`, `sides` around."
    @spec cylinder(number(), number(), pos_integer()) :: t()
    def cylinder(radius, height, sides \\ 16) when radius > 0 and height > 0 and sides >= 3,
      do: %__MODULE__{
        kind: :cylinder,
        size: {radius * 2.0, height / 1, radius * 2.0},
        sides: sides
      }

    @doc "A semicircular arch across `w`, `thickness` thick, its legs rising to its spring."
    @spec arch({number(), number(), number()}, number(), pos_integer()) :: t()
    def arch({w, h, _d} = size, thickness, sides \\ 8)
        when thickness > 0 and thickness < w / 2 and h >= w / 2 and sides >= 2,
        do: %__MODULE__{kind: :arch, size: positive(size), thickness: thickness / 1, sides: sides}

    @doc "The block's faces, in the order of its mesh's parts."
    @spec faces(t()) :: [atom()]
    def faces(%__MODULE__{kind: :box}), do: [:top, :bottom, :front, :back, :left, :right]
    def faces(%__MODULE__{kind: :wedge}), do: [:slope, :bottom, :back, :left, :right]
    def faces(%__MODULE__{kind: :stairs}), do: [:treads, :risers, :sides, :back, :bottom]
    def faces(%__MODULE__{kind: :cylinder}), do: [:top, :bottom, :side]
    def faces(%__MODULE__{kind: :arch}), do: [:front, :back, :outer, :inner, :bottom]

    @doc "The block as a mesh, one part a face."
    @spec mesh(t()) :: Mesh.t()
    def mesh(%__MODULE__{} = block) do
      by_face = block |> polygons() |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      assemble(Enum.map(faces(block), &Map.get(by_face, &1, [])))
    end

    @doc "The block's collision shape: a box, a hull, or a compound of them."
    @spec shape(t()) :: Shape.t()
    def shape(%__MODULE__{kind: :box, size: {w, h, d}}),
      do: Shape.box({w / 2, h / 2, d / 2}) |> Shape.at({0.0, h / 2, 0.0})

    def shape(%__MODULE__{kind: :stairs} = block) do
      block
      |> step_boxes()
      |> Enum.map(fn {low, high} -> box_between(low, high) end)
      |> Shape.compound()
    end

    def shape(%__MODULE__{kind: :arch, size: {_w, _h, d}} = block),
      do:
        block
        |> arch_pieces()
        |> Enum.map(&Shape.hull(prism_points(&1, d / 2)))
        |> Shape.compound()

    def shape(%__MODULE__{} = block),
      do: Shape.hull(block |> polygons() |> Enum.flat_map(&elem(&1, 1)) |> Enum.uniq())

    defp polygons(%__MODULE__{kind: :box, size: {w, h, d}}),
      do: box_polygons({-w / 2, 0.0, -d / 2}, {w / 2, h, d / 2}, &box_face/1)

    defp polygons(%__MODULE__{kind: :wedge, size: {w, h, d}}) do
      {x1, x2, z1, z2} = {-w / 2, w / 2, -d / 2, d / 2}

      [
        {:slope, [{x1, 0.0, z2}, {x2, 0.0, z2}, {x2, h, z1}, {x1, h, z1}]},
        {:bottom, [{x1, 0.0, z1}, {x2, 0.0, z1}, {x2, 0.0, z2}, {x1, 0.0, z2}]},
        {:back, [{x2, 0.0, z1}, {x1, 0.0, z1}, {x1, h, z1}, {x2, h, z1}]},
        {:left, [{x1, 0.0, z1}, {x1, 0.0, z2}, {x1, h, z1}]},
        {:right, [{x2, 0.0, z2}, {x2, 0.0, z1}, {x2, h, z1}]}
      ]
    end

    defp polygons(%__MODULE__{kind: :stairs} = block) do
      block
      |> step_boxes()
      |> Enum.with_index()
      |> Enum.flat_map(fn {{low, high}, index} ->
        box_polygons(low, high, &stair_face(&1, index, block.steps))
      end)
      |> Enum.reject(&is_nil/1)
    end

    defp polygons(%__MODULE__{kind: :cylinder, size: {width, h, _depth}, sides: sides}) do
      radius = width / 2
      ring = for i <- 0..(sides - 1), do: around(radius, i, sides)
      bottom = Enum.map(ring, fn {x, z} -> {x, 0.0, z} end)
      top = Enum.map(ring, fn {x, z} -> {x, h, z} end)

      sides_faces =
        for i <- 0..(sides - 1) do
          j = rem(i + 1, sides)
          {:side, [Enum.at(bottom, i), Enum.at(bottom, j), Enum.at(top, j), Enum.at(top, i)]}
        end

      [{:top, Enum.reverse(top)}, {:bottom, bottom} | sides_faces]
    end

    defp polygons(%__MODULE__{kind: :arch} = block) do
      {_w, _h, d} = block.size

      Enum.flat_map(arch_pieces(block), fn {outline, names} ->
        front = Enum.map(outline, fn {x, y} -> {x, y, d / 2} end)
        back = outline |> Enum.reverse() |> Enum.map(fn {x, y} -> {x, y, -d / 2} end)
        count = length(outline)

        edges =
          for i <- 0..(count - 1) do
            {ax, ay} = Enum.at(outline, i)
            {bx, by} = Enum.at(outline, rem(i + 1, count))

            {Enum.at(names, i),
             [{ax, ay, d / 2}, {ax, ay, -d / 2}, {bx, by, -d / 2}, {bx, by, d / 2}]}
          end

        [{:front, front}, {:back, back} | edges] |> Enum.reject(fn {name, _} -> name == nil end)
      end)
    end

    defp arch_pieces(%__MODULE__{size: {w, h, _d}, thickness: t, sides: sides}) do
      outer = w / 2
      inner = outer - t
      spring = h - outer

      legs =
        if spring > 0,
          do: [
            {[{-outer, 0.0}, {-inner, 0.0}, {-inner, spring}, {-outer, spring}],
             [:bottom, :inner, nil, :outer]},
            {[{inner, 0.0}, {outer, 0.0}, {outer, spring}, {inner, spring}],
             [:bottom, :outer, nil, :inner]}
          ],
          else: []

      ring =
        for i <- 0..(sides - 1) do
          {c1, s1} = half_turn(i, sides)
          {c2, s2} = half_turn(i + 1, sides)

          {[
             {outer * c2, spring + outer * s2},
             {inner * c2, spring + inner * s2},
             {inner * c1, spring + inner * s1},
             {outer * c1, spring + outer * s1}
           ], [nil, :inner, nil, :outer]}
        end

      legs ++ ring
    end

    defp prism_points({outline, _names}, half),
      do: Enum.flat_map(outline, fn {x, y} -> [{x, y, half}, {x, y, -half}] end)

    defp step_boxes(%__MODULE__{size: {w, h, d}, steps: steps}) do
      for i <- 0..(steps - 1) do
        rise = h / steps * (i + 1)
        front = d / 2 - d / steps * i
        {{-w / 2, 0.0, -d / 2}, {w / 2, rise, front}}
      end
    end

    defp box_between({x1, y1, z1}, {x2, y2, z2}) do
      Shape.box({(x2 - x1) / 2, (y2 - y1) / 2, (z2 - z1) / 2})
      |> Shape.at({(x1 + x2) / 2, (y1 + y2) / 2, (z1 + z2) / 2})
    end

    defp box_polygons({x1, y1, z1}, {x2, y2, z2}, name) do
      [
        {name.(:top), [{x1, y2, z2}, {x2, y2, z2}, {x2, y2, z1}, {x1, y2, z1}]},
        {name.(:bottom), [{x1, y1, z1}, {x2, y1, z1}, {x2, y1, z2}, {x1, y1, z2}]},
        {name.(:front), [{x1, y1, z2}, {x2, y1, z2}, {x2, y2, z2}, {x1, y2, z2}]},
        {name.(:back), [{x2, y1, z1}, {x1, y1, z1}, {x1, y2, z1}, {x2, y2, z1}]},
        {name.(:left), [{x1, y1, z1}, {x1, y1, z2}, {x1, y2, z2}, {x1, y2, z1}]},
        {name.(:right), [{x2, y1, z2}, {x2, y1, z1}, {x2, y2, z1}, {x2, y2, z2}]}
      ]
      |> Enum.reject(fn {face, _points} -> face == nil end)
    end

    defp box_face(side), do: side

    defp stair_face(:top, _index, _steps), do: :treads
    defp stair_face(:front, _index, _steps), do: :risers
    defp stair_face(:bottom, 0, _steps), do: :bottom
    defp stair_face(:back, index, steps) when index == steps - 1, do: :back
    defp stair_face(side, _index, _steps) when side in [:left, :right], do: :sides
    defp stair_face(_side, _index, _steps), do: nil

    defp around(radius, i, sides) do
      {c, s} = turn(i, sides)
      {radius * c, radius * s}
    end

    defp turn(i, sides) do
      {sine, cosine} = Cauldron.Math.sin_cos(2 * Cauldron.Math.pi() * i / sides)
      {cosine, -sine}
    end

    defp half_turn(i, sides) do
      {sine, cosine} = Cauldron.Math.sin_cos(Cauldron.Math.pi() * i / sides)
      {cosine, sine}
    end

    defp assemble(groups) do
      {vertices, indices, parts, _count} =
        Enum.reduce(groups, {[], [], [], 0}, fn polygons, {vertices, indices, parts, count} ->
          first = length(indices)

          {vertices, indices, count} =
            Enum.reduce(polygons, {vertices, indices, count}, fn points,
                                                                 {vertices, indices, count} ->
              normal = normal(points)
              made = Enum.map(points, &%{position: &1, normal: normal, uv: uv(&1, normal)})

              fan =
                Enum.flat_map(1..(length(points) - 2)//1, fn i ->
                  [count, count + i, count + i + 1]
                end)

              {vertices ++ made, indices ++ fan, count + length(points)}
            end)

          {vertices, indices, parts ++ [{first, length(indices) - first}], count}
        end)

      Mesh.new(vertices, indices, parts: parts)
    end

    defp normal([a, b, c | _]) do
      {x, y, z} = cross(sub(b, a), sub(c, a))
      size = :math.sqrt(x * x + y * y + z * z)
      {x / size, y / size, z / size}
    end

    defp uv({x, y, z}, {nx, ny, nz}) do
      cond do
        abs(ny) >= abs(nx) and abs(ny) >= abs(nz) -> {x, z}
        abs(nx) >= abs(nz) -> {z, -y}
        true -> {x, -y}
      end
    end

    defp positive({w, h, d}) when w > 0 and h > 0 and d > 0, do: {w / 1, h / 1, d / 1}

    defp sub({a, b, c}, {d, e, f}), do: {a - d, b - e, c - f}
    defp cross({a, b, c}, {d, e, f}), do: {b * f - c * e, c * d - a * f, a * e - b * d}
  end
end
