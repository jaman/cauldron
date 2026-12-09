defmodule Cauldron3D.WalkGrid do
  @moduledoc """
  Where something walking on the ground can go, and how high it stands there, as a grid of
  square cells seen from above.

  A cell's standing height is the highest of the ground there and every surface no more
  than `:climb` above the ground, so a walker stands on curbs, steps and bridges and
  walks under roofs. A cell is blocked when a triangle crosses it between `:low` and
  `:high` above its standing height, so walls, pillars and furniture block. A cell is
  also blocked where the ground rises more steeply than `:steepest`, where water stands
  deeper than `:wade` over the standing height, and inside a disc. Outside the grid's
  bounds is blocked.

      grid = Cauldron3D.WalkGrid.build({{-20.0, -10.0}, {20.0, 10.0}}, [{positions, indices, transform}])
      Cauldron3D.WalkGrid.slide(grid, {0.0, 0.0}, {0.1, 0.0}, 0.3)
      Cauldron3D.WalkGrid.height(grid, {0.1, 0.0})

  A source is `{positions, indices, transform}`: positions as little-endian 32-bit floats,
  three a vertex; indices as little-endian unsigned 32-bit integers, three a triangle;
  and the transform placing them (`Cauldron3D.Skeleton.transform/2` form). Points are
  `{x, z}`.

  ## Options

    * `:cell` — the side of a cell in meters. Default `0.1`
    * `:floor` — the ground's height where there is no `:ground`. Default `0.0`
    * `:ground` — `fn {x, z} -> height end`, the ground's height at a point, or `nil` there
      for the `:floor`
    * `:low`, `:high` — the band above the standing height that blocks. Default `0.3` and
      `1.8`
    * `:climb` — how far above the ground a surface may be for a walker to stand on it.
      Default `:low`
    * `:steepest` — the steepest rise over run of the ground a walker climbs, or `nil` for
      any. Default `nil`
    * `:water` — `fn {x, z} -> height end`, the water's surface at a point, or `nil` there
      for none
    * `:wade` — the deepest water a walker goes into. Default `0.5`
    * `:discs` — `{{x, z}, radius}` areas blocked as well
  """

  alias Cauldron3D.Skeleton

  @millimeters 1000
  @flat 0.3

  @type point :: {float(), float()}
  @type source :: {binary(), binary(), Skeleton.transform()}
  @type t :: %__MODULE__{
          origin: point(),
          cell: float(),
          columns: pos_integer(),
          rows: pos_integer(),
          blocked: binary(),
          heights: binary()
        }

  @enforce_keys [:origin, :cell, :columns, :rows, :blocked, :heights]
  defstruct [:origin, :cell, :columns, :rows, :blocked, :heights]

  @doc "The grid over `bounds` (`{{min_x, min_z}, {max_x, max_z}}`) with `sources` on it."
  @spec build({point(), point()}, [source()], keyword()) :: t()
  def build({{min_x, min_z}, {max_x, max_z}}, sources, opts \\ []) do
    cell = Keyword.get(opts, :cell, 0.1)
    columns = max(1, ceil((max_x - min_x) / cell))
    rows = max(1, ceil((max_z - min_z) / cell))

    grid = %__MODULE__{
      origin: {min_x, min_z},
      cell: cell,
      columns: columns,
      rows: rows,
      blocked: <<>>,
      heights: <<>>
    }

    settings = settings(opts)
    ground = grounds(grid, settings)
    stand = :atomics.new(columns * rows, signed: true)
    Enum.each(1..(columns * rows), &:atomics.put(stand, &1, :atomics.get(ground, &1)))
    marks = :atomics.new(columns * rows, signed: false)
    triangles = Enum.flat_map(sources, &triangles/1)

    Enum.each(
      triangles,
      &each_sample(grid, &1, settings, fn index, y -> stood(stand, ground, index, y, settings) end)
    )

    Enum.each(
      triangles,
      &each_sample(grid, &1, settings, fn index, y -> walled(marks, stand, index, y, settings) end)
    )

    mark_steep(grid, marks, ground, stand, settings)
    mark_water(grid, marks, stand, settings)
    Enum.each(settings.discs, &mark_disc(grid, marks, &1))

    %{
      grid
      | blocked:
          for(index <- 1..(columns * rows), into: <<>>, do: <<:atomics.get(marks, index)>>),
        heights:
          for(
            index <- 1..(columns * rows),
            into: <<>>,
            do: <<:atomics.get(stand, index) / @millimeters::little-float-32>>
          )
    }
  end

  @doc "Whether the cell under `point` is blocked."
  @spec blocked?(t(), point()) :: boolean()
  def blocked?(%__MODULE__{} = grid, point) do
    case cell_of(grid, point) do
      nil -> true
      {column, row} -> :binary.at(grid.blocked, row * grid.columns + column) != 0
    end
  end

  @doc "How high a walker stands at `point`, or `nil` outside the grid."
  @spec height(t(), point()) :: float() | nil
  def height(%__MODULE__{} = grid, point) do
    case cell_of(grid, point) do
      nil ->
        nil

      {column, row} ->
        <<height::little-float-32>> =
          binary_part(grid.heights, (row * grid.columns + column) * 4, 4)

        height
    end
  end

  @doc "Whether a body of `radius` fits at `point`."
  @spec free?(t(), point(), float()) :: boolean()
  def free?(%__MODULE__{cell: cell} = grid, {x, z}, radius) do
    steps = ceil(radius / cell)

    Enum.all?(for(dx <- -steps..steps, dz <- -steps..steps, do: {dx * cell, dz * cell}), fn
      {ox, oz} when ox * ox + oz * oz > (radius + cell / 2) * (radius + cell / 2) -> true
      {ox, oz} -> not blocked?(grid, {x + ox, z + oz})
    end)
  end

  @doc """
  Where a body of `radius` moving from `from` towards `to` ends up: at `to` when it fits,
  else as far as it fits along X alone or Z alone, else at `from`.
  """
  @spec slide(t(), point(), point(), float()) :: point()
  def slide(%__MODULE__{} = grid, {fx, fz} = from, {tx, tz} = to, radius) do
    Enum.find([to, {tx, fz}, {fx, tz}], from, &free?(grid, &1, radius))
  end

  @doc """
  The farthest point from `from` towards `to` that a body of `radius` reaches without
  meeting a blocked cell; `from` itself when it is already in one.
  """
  @spec reach(t(), point(), point(), float()) :: point()
  def reach(%__MODULE__{cell: cell} = grid, {fx, fz} = from, {tx, tz}, radius) do
    length = :math.sqrt((tx - fx) * (tx - fx) + (tz - fz) * (tz - fz))
    steps = max(1, ceil(length / (cell / 2)))

    1..steps
    |> Enum.reduce_while(from, fn step, reached ->
      t = step / steps
      point = {fx + (tx - fx) * t, fz + (tz - fz) * t}
      if free?(grid, point, radius), do: {:cont, point}, else: {:halt, reached}
    end)
  end

  defp settings(opts) do
    low = Keyword.get(opts, :low, 0.3)
    high = Keyword.get(opts, :high, 1.8)

    %{
      floor: Keyword.get(opts, :floor, 0.0),
      ground: Keyword.get(opts, :ground),
      low: low,
      high: high,
      climb: Keyword.get(opts, :climb, low),
      steepest: Keyword.get(opts, :steepest),
      water: Keyword.get(opts, :water),
      wade: Keyword.get(opts, :wade, 0.5),
      discs: Keyword.get(opts, :discs, []),
      across: Keyword.get(opts, :cell, 0.1) / 2,
      upward: (high - low) / 2
    }
  end

  defp grounds(grid, settings) do
    ground = :atomics.new(grid.columns * grid.rows, signed: true)

    for row <- 0..(grid.rows - 1), column <- 0..(grid.columns - 1) do
      height = ground_at(settings, center(grid, column, row))
      :atomics.put(ground, row * grid.columns + column + 1, round(height * @millimeters))
    end

    ground
  end

  defp ground_at(%{ground: nil, floor: floor}, _point), do: floor

  defp ground_at(%{ground: ground, floor: floor}, point) do
    case ground.(point) do
      nil -> floor
      height -> height
    end
  end

  defp center(%__MODULE__{origin: {ox, oz}, cell: cell}, column, row),
    do: {ox + (column + 0.5) * cell, oz + (row + 0.5) * cell}

  defp stood(stand, ground, index, y, settings) do
    height = round(y * @millimeters)

    if height <= :atomics.get(ground, index) + round(settings.climb * @millimeters) and
         height > :atomics.get(stand, index),
       do: :atomics.put(stand, index, height)

    :ok
  end

  defp walled(marks, stand, index, y, settings) do
    standing = :atomics.get(stand, index) / @millimeters

    if y >= standing + settings.low and y <= standing + settings.high,
      do: :atomics.put(marks, index, 1)

    :ok
  end

  defp each_sample(grid, triangle, settings, visit) do
    if flat?(triangle) do
      each_cell(grid, triangle, visit)
      each_edge_sample(grid, triangle, settings, visit)
    else
      each_surface_sample(grid, triangle, settings, visit)
    end
  end

  defp flat?({{ax, ay, az}, {bx, by, bz}, {cx, cy, cz}}) do
    {ux, uy, uz} = {bx - ax, by - ay, bz - az}
    {vx, vy, vz} = {cx - ax, cy - ay, cz - az}
    {nx, ny, nz} = {uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx}
    length = :math.sqrt(nx * nx + ny * ny + nz * nz)
    length > 0 and abs(ny) / length > @flat
  end

  defp each_cell(grid, {{ax, ay, az}, {bx, by, bz}, {cx, cy, cz}}, visit) do
    {ox, oz} = grid.origin
    area = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
    first_column = max(floor((Enum.min([ax, bx, cx]) - ox) / grid.cell), 0)
    last_column = min(floor((Enum.max([ax, bx, cx]) - ox) / grid.cell), grid.columns - 1)
    first_row = max(floor((Enum.min([az, bz, cz]) - oz) / grid.cell), 0)
    last_row = min(floor((Enum.max([az, bz, cz]) - oz) / grid.cell), grid.rows - 1)

    for column <- first_column..last_column//1, row <- first_row..last_row//1 do
      {px, pz} = center(grid, column, row)
      first = ((bz - cz) * (px - cx) + (cx - bx) * (pz - cz)) / area
      second = ((cz - az) * (px - cx) + (ax - cx) * (pz - cz)) / area
      third = 1.0 - first - second

      if first >= 0 and second >= 0 and third >= 0,
        do: visit.(row * grid.columns + column + 1, first * ay + second * by + third * cy)
    end

    :ok
  end

  defp each_edge_sample(grid, {a, b, c}, settings, visit) do
    for {from, to} <- [{a, b}, {b, c}, {c, a}] do
      {{fx, fy, fz}, {tx, ty, tz}} = {from, to}
      steps = steps({tx - fx, ty - fy, tz - fz}, settings)

      for step <- 0..steps do
        t = step / steps
        visit_point(grid, {fx + (tx - fx) * t, fz + (tz - fz) * t}, fy + (ty - fy) * t, visit)
      end
    end

    :ok
  end

  defp each_surface_sample(grid, {a, b, c}, settings, visit) do
    [{a, b, c}, {b, c, a}, {c, a, b}]
    |> Enum.map(fn {from, first, second} ->
      {from, first, second, steps(apart(first, from), settings),
       steps(apart(second, from), settings)}
    end)
    |> Enum.min_by(fn {_from, _first, _second, along_b, along_c} -> along_b * along_c end)
    |> sample_surface(grid, visit)
  end

  defp apart({x, y, z}, {from_x, from_y, from_z}), do: {x - from_x, y - from_y, z - from_z}

  defp sample_surface(
         {{ax, ay, az}, {bx, by, bz}, {cx, cy, cz}, along_b, along_c},
         grid,
         visit
       ) do
    for i <- 0..along_b, j <- 0..div(along_c * (along_b - i), along_b) do
      {u, v} = {i / along_b, j / along_c}
      point = {ax + (bx - ax) * u + (cx - ax) * v, az + (bz - az) * u + (cz - az) * v}
      visit_point(grid, point, ay + (by - ay) * u + (cy - ay) * v, visit)
    end

    :ok
  end

  defp visit_point(grid, point, y, visit) do
    case cell_of(grid, point) do
      nil -> :ok
      {column, row} -> visit.(row * grid.columns + column + 1, y)
    end
  end

  defp steps({dx, dy, dz}, settings) do
    max(1, ceil(max(:math.sqrt(dx * dx + dz * dz) / settings.across, abs(dy) / settings.upward)))
  end

  defp triangles({positions, indices, transform}) do
    for <<a::little-32, b::little-32, c::little-32 <- indices>> do
      {vertex(positions, a, transform), vertex(positions, b, transform),
       vertex(positions, c, transform)}
    end
  end

  defp vertex(positions, index, transform) do
    <<x::little-float-32, y::little-float-32, z::little-float-32>> =
      binary_part(positions, index * 12, 12)

    Skeleton.apply(transform, {x, y, z})
  end

  defp mark_steep(_grid, _marks, _ground, _stand, %{steepest: nil}), do: :ok

  defp mark_steep(grid, marks, ground, stand, settings) do
    most = round(settings.steepest * grid.cell * @millimeters)

    for row <- 0..(grid.rows - 1),
        column <- 0..(grid.columns - 1),
        index = row * grid.columns + column + 1,
        :atomics.get(stand, index) == :atomics.get(ground, index),
        steep?(grid, ground, column, row, most) do
      :atomics.put(marks, index, 1)
    end

    :ok
  end

  defp steep?(grid, ground, column, row, most) do
    here = :atomics.get(ground, row * grid.columns + column + 1)

    Enum.any?([{column + 1, row}, {column, row + 1}, {column - 1, row}, {column, row - 1}], fn
      {next_column, next_row}
      when next_column >= 0 and next_column < grid.columns and next_row >= 0 and
             next_row < grid.rows ->
        abs(:atomics.get(ground, next_row * grid.columns + next_column + 1) - here) > most

      _outside ->
        false
    end)
  end

  defp mark_water(_grid, _marks, _stand, %{water: nil}), do: :ok

  defp mark_water(grid, marks, stand, settings) do
    for row <- 0..(grid.rows - 1),
        column <- 0..(grid.columns - 1),
        index = row * grid.columns + column + 1,
        deep?(settings.water.(center(grid, column, row)), stand, index, settings.wade) do
      :atomics.put(marks, index, 1)
    end

    :ok
  end

  defp deep?(nil, _stand, _index, _wade), do: false

  defp deep?(surface, stand, index, wade),
    do: surface - :atomics.get(stand, index) / @millimeters > wade

  defp cell_of(%__MODULE__{origin: {ox, oz}, cell: cell, columns: columns, rows: rows}, {x, z}) do
    column = floor((x - ox) / cell)
    row = floor((z - oz) / cell)
    if column >= 0 and column < columns and row >= 0 and row < rows, do: {column, row}
  end

  defp mark(grid, marks, point) do
    case cell_of(grid, point) do
      nil -> :ok
      {column, row} -> :atomics.put(marks, row * grid.columns + column + 1, 1)
    end
  end

  defp mark_disc(%__MODULE__{cell: cell} = grid, marks, {{x, z}, radius}) do
    steps = ceil(radius / cell)

    for dx <- -steps..steps,
        dz <- -steps..steps,
        (dx * dx + dz * dz) * cell * cell <= radius * radius do
      mark(grid, marks, {x + dx * cell, z + dz * cell})
    end

    :ok
  end
end
