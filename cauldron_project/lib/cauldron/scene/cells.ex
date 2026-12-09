defmodule Cauldron.Scene.Cells do
  @moduledoc """
  A tile map's legend entries that place a thing as well as a tile (`Cauldron.Scene`'s
  `tiles`): `{tile, Kind, fields}`, `tile` being `nil` for none. Every cell of the entry's
  character gets the tile and a thing of `Kind` with `fields`: a kind with no look as a
  zone covering the cell, any other at the cell's middle. `point: name` in the fields
  names a scene point one step inside the cells, on their one open side (the neighboring
  cell with a tile that blocks nothing), or on the side `point: {name, side}` gives
  (`:up`, `:down`, `:left` or `:right`); for several cells, the middle of their steps.

      legend: [
        "#": :wall,
        .: :floor,
        d: {:door, Emberwick.Door, to: Emberwick.Square, arrive: :smithy_out, point: :door}
      ]
  """

  alias Cauldron.Project.Declare

  @steps %{up: {0, -1}, down: {0, 1}, left: {-1, 0}, right: {1, 0}}

  @type position :: {non_neg_integer(), non_neg_integer()}

  @doc "Raises at `at` unless `entry` is a tile of `known` or `{tile | nil, Kind, fields}` with such a tile."
  @spec check!(term(), module(), map(), {String.t(), pos_integer()}) :: :ok
  def check!(name, set, known, at) when is_atom(name) and name != nil do
    Declare.check!(Map.has_key?(known, name), at, "#{inspect(set)} has no tile #{inspect(name)}")

    Declare.check!(
      known |> Map.fetch!(name) |> Map.get(:picture) == nil,
      at,
      "#{inspect(set)}'s tile #{inspect(name)} has a picture of its own size; only a sector map shows it"
    )
  end

  def check!({tile, kind, fields}, set, known, at) when is_list(fields) do
    if tile != nil, do: check!(tile, set, known, at)
    Declare.check!(Declare.is?(kind, :kind), at, "#{inspect(kind)} is not a Cauldron.Kind")
    Cauldron.Scene.__fields__!(kind, Keyword.delete(fields, :point), at)
    check_point!(Keyword.get(fields, :point), at)
  end

  def check!(_entry, _set, _known, at),
    do: Declare.fail!(at, "a legend entry is a tile, or {tile, Kind, fields}")

  @doc "The tile in each cell of `cells`, a map of cell to legend entry; cells of an entry with no tile are left out."
  @spec tiles(%{position() => term()}) :: %{position() => atom()}
  def tiles(cells) do
    for {position, entry} <- cells,
        tile = tile(entry),
        tile != nil,
        into: %{},
        do: {position, tile}
  end

  @doc """
  `layer` with a thing or zone in each cell of `cells` whose entry places one, and the
  points those entries name, `[{name, {x, y}}]`. `tiles` are the layer's tiles, read for
  the open side of a cell.
  """
  @spec placed(
          map(),
          %{position() => term()},
          %{position() => atom()},
          module(),
          {
            pos_integer(),
            pos_integer()
          },
          {String.t(), pos_integer()}
        ) :: {map(), [{atom(), {float(), float()}}]}
  def placed(layer, cells, tiles, set, size, at) do
    cells
    |> Enum.filter(fn {_position, entry} -> match?({_tile, _kind, _fields}, entry) end)
    |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))
    |> Enum.sort_by(fn {_entry, positions} -> Enum.min_by(positions, fn {x, y} -> {y, x} end) end)
    |> Enum.reduce({layer, []}, fn {{_tile, kind, fields}, positions}, {layer, points} ->
      positions = Enum.sort_by(positions, fn {x, y} -> {y, x} end)
      {point, fields} = Keyword.pop(fields, :point)
      layer = Enum.reduce(positions, layer, &put_thing(&2, kind, fields, &1, at))

      case point do
        nil -> {layer, points}
        point -> {layer, points ++ [inside(point, positions, tiles, set, size, at)]}
      end
    end)
  end

  defp tile({tile, _kind, _fields}), do: tile
  defp tile(tile), do: tile

  defp check_point!(nil, _at), do: :ok
  defp check_point!(name, _at) when is_atom(name), do: :ok
  defp check_point!({name, side}, _at) when is_atom(name) and is_map_key(@steps, side), do: :ok

  defp check_point!(_point, at),
    do:
      Declare.fail!(at, "point: is a name, or {name, side} with side :up, :down, :left or :right")

  defp put_thing(layer, kind, fields, {x, y}, at) do
    if kind.__cauldron__(:kind).look.art == nil do
      zone = %{
        kind: kind,
        name: nil,
        box: {x / 1, y / 1, x + 1.0, y + 1.0},
        fields: fields,
        ambience: nil,
        fade: 2.0
      }

      %{layer | zones: [zone | layer.zones]}
    else
      thing = %{kind: kind, fields: [at: {x + 0.5, y + 0.5}] ++ fields, line: elem(at, 1)}
      %{layer | things: [thing | layer.things]}
    end
  end

  defp inside(point, positions, tiles, set, size, at) do
    {name, side} = if is_tuple(point), do: point, else: {point, nil}
    side = side || open_side(name, positions, tiles, set, size, at)
    {dx, dy} = Map.fetch!(@steps, side)
    count = length(positions)
    {sum_x, sum_y} = Enum.reduce(positions, {0, 0}, fn {x, y}, {sx, sy} -> {sx + x, sy + y} end)
    {name, {sum_x / count + dx + 0.5, sum_y / count + dy + 0.5}}
  end

  defp open_side(name, positions, tiles, set, size, at) do
    own = MapSet.new(positions)

    sides =
      for {x, y} = position <- positions, uniq: true do
        case open_sides(position, own, tiles, set, size) do
          [side] ->
            side

          [] ->
            Declare.fail!(
              at,
              "#{inspect(name)}: the cell #{x},#{y} opens onto nothing; say which side: point: {#{inspect(name)}, :down}"
            )

          several ->
            Declare.fail!(
              at,
              "#{inspect(name)}: the cell #{x},#{y} opens to #{Enum.map_join(several, " and ", &Atom.to_string/1)}; say which: point: {#{inspect(name)}, :#{hd(several)}}"
            )
        end
      end

    case sides do
      [side] ->
        side

      _differ ->
        Declare.fail!(
          at,
          "#{inspect(name)}: its cells open to different sides; say which: point: {#{inspect(name)}, side}"
        )
    end
  end

  defp open_sides({x, y}, own, tiles, set, {columns, rows}) do
    for {side, {dx, dy}} <- Enum.sort(@steps),
        neighbor = {x + dx, y + dy},
        not MapSet.member?(own, neighbor),
        open?(neighbor, tiles, set, columns, rows),
        do: side
  end

  defp open?({x, y}, _tiles, _set, columns, rows)
       when x < 0 or y < 0 or x >= columns or y >= rows,
       do: false

  defp open?(position, tiles, set, _columns, _rows) do
    case Map.fetch(tiles, position) do
      {:ok, name} -> Cauldron.Tiles.rule(set, name) == nil
      :error -> false
    end
  end
end
