defmodule Emberwick.Wood do
  @moduledoc """
  The ground of Emberwick's village in 3D and the land round it, as
  `Cauldron.OpenWorld` cells (`Cauldron.OpenWorld.Store`): flat grass where the village
  stands (`{0, 0}` to `{48, 36}`), the stream's bed running north to south at `x` 39
  with its water at `-0.1`, hills rising away from the village and highest in the wood
  to the north, and pines and oaks standing thick in the wood and scattered on the hills.
  The same `seed` gives the same land.

      {:ok, cell} = Emberwick.Wood.fetch(7, {0, -1})

  Its ground kinds are grass, earth, stone and the wood's floor, in that order.
  """

  @behaviour Cauldron.OpenWorld.Store

  alias Cauldron.Noise
  alias Cauldron.OpenWorld.{Cell, Thing}

  @size 16.0
  @samples 32
  @village {48.0, 36.0}
  @stream 39.0
  @water -0.1
  @bed -0.3
  @bed_half 0.9
  @bank 0.4
  @spots 90

  @impl true
  def fetch(seed, {column, row} = address) when is_integer(column) and is_integer(row) do
    {:ok,
     Cell.sampled(address, @samples, @size, &height(seed, &1),
       kinds: &kinds(seed, &1),
       water: @water,
       things: things(seed, address)
     )}
  end

  defp height(seed, {x, y}), do: x |> carved(hills(seed, x, y)) |> Float.round(3)

  defp hills(seed, x, y) do
    away = outside(x, y)
    rise = smooth(away / 18.0) * (2.5 + north(y) * 6.0)
    roll = Noise.fractal(seed, x / 24.0, y / 24.0, octaves: 3) * 1.6 * smooth(away / 10.0)
    max(rise + roll, 0.0) * smooth(abs(x - @stream) / 9.0)
  end

  defp carved(x, ground) when abs(x - @stream) <= @bed_half, do: min(ground, @bed)

  defp carved(x, ground) when abs(x - @stream) < @bed_half + @bank do
    share = (abs(x - @stream) - @bed_half) / @bank
    min(ground, @bed * (1.0 - share))
  end

  defp carved(_x, ground), do: ground

  defp kinds(seed, {x, y} = point) do
    wood = north(y) * smooth(outside(x, y) / 4.0)

    cond do
      abs(x - @stream) < @bed_half + @bank + 0.6 -> {0, 255, 0, 0}
      steepness(seed, point) > 0.55 -> {0, 60, 195, 0}
      true -> {round(255 * (1.0 - wood)), 0, 0, round(255 * wood)}
    end
  end

  defp steepness(seed, {x, y}) do
    across = (height(seed, {x + 1.0, y}) - height(seed, {x - 1.0, y})) / 2.0
    along = (height(seed, {x, y + 1.0}) - height(seed, {x, y - 1.0})) / 2.0
    :math.sqrt(across * across + along * along)
  end

  defp things(seed, {column, row} = address) do
    for index <- 0..(@spots - 1),
        point =
          {column * @size + spot(seed, address, index, :x) * @size,
           row * @size + spot(seed, address, index, :y) * @size},
        thing = thing(seed, address, index, point),
        thing != nil,
        do: thing
  end

  defp thing(seed, address, index, {x, y} = point) do
    standing? = outside(x, y) > 1.5 and abs(x - @stream) > 2.5
    thick = 0.08 + north(y) * 0.8 + Noise.fractal(seed + 9, x / 30.0, y / 30.0, octaves: 2) * 0.1
    pick = spot(seed, address, index, :pick)
    scale = 0.8 + spot(seed, address, index, :scale) * 0.6
    turn = spot(seed, address, index, :turn) * 2.0 * :math.pi()

    cond do
      not standing? or pick > thick ->
        nil

      spot(seed, address, index, :kind) < 0.6 + north(y) * 0.3 ->
        tree(:pine, point, scale, turn, 0.35)

      true ->
        tree(:oak, point, scale, turn, 0.45)
    end
  end

  defp tree(kind, point, scale, turn, radius),
    do: %Thing{kind: kind, position: point, scale: scale, turn: turn, radius: radius}

  defp outside(x, y) do
    {width, depth} = @village
    across = max(max(-x, x - width), 0.0)
    along = max(max(-y, y - depth), 0.0)
    :math.sqrt(across * across + along * along)
  end

  defp north(y), do: smooth(-y / 24.0)

  defp smooth(amount) do
    clamped = amount |> max(0.0) |> min(1.0)
    clamped * clamped * (3.0 - 2.0 * clamped)
  end

  defp spot(seed, address, index, what),
    do: :erlang.phash2({seed, address, index, what}, 1_000_000) / 1_000_000
end
