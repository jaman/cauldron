defmodule Cauldron.Abilities.CameraFollows do
  @moduledoc """
  The camera trailing the thing (`Cauldron2D.Camera.Follow`): it closes on the thing,
  the distance halving every `lag` seconds, holds still while the thing moves inside a
  deadzone, and stays inside the scene. The camera follows the player's own thing with
  this ability, or the first.

      ability Cauldron.Abilities.CameraFollows, lag: 0.2, deadzone: {3, 2}

  ## Settings

    * `:lag` — seconds; `0` snaps to the thing. Default `0.15`
    * `:deadzone` — `{width, height}` in tiles, or `nil`. Default `nil`
    * `:bounds` — `true` to keep the view inside the scene. Default `true`
    * `:reach` — `{half_width, half_height}` in tiles the view reaches either side, for
      the bounds. Default `{8, 6}`
  """

  @behaviour Cauldron.Ability

  alias Cauldron2D.Camera.Follow

  @impl true
  def settings,
    do: [
      {:lag, :number, 0.15},
      {:deadzone, :any, nil},
      {:bounds, :boolean, true},
      {:reach, :any, {8, 6}}
    ]

  @impl true
  def start(thing, settings), do: settings |> Map.new() |> Map.put(:follow, Follow.new(thing.at))

  @impl true
  def step(thing, state, dt, world) do
    opts =
      [deadzone: state.deadzone]
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> bounded(state, world)

    follow = state.follow |> Follow.follow(thing.at, dt, state.lag, opts) |> Follow.step(dt)
    {thing, %{state | follow: follow}}
  end

  defp bounded(opts, %{bounds: false}, _world), do: opts

  defp bounded(opts, state, world) do
    case world.scene.__cauldron__(:size) do
      {columns, rows} -> opts ++ [bounds: {0, 0, columns, rows}, reach: state.reach]
      nil -> opts
    end
  end
end
