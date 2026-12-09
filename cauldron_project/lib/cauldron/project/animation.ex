defmodule Cauldron.Project.Animation do
  @moduledoc """
  Things' animations advancing in world time: each playing thing's milliseconds into
  its animation grow by the tick times its `:animation_rate`, its `:frame` becomes the place in the play order
  showing then (`Cauldron2D.Art.frame_at/2`), and `animation_ends` fires once when an
  animation that does not loop has played through.
  """

  alias Cauldron.Project.{Fire, Shapes, World}

  @doc "`world` with every playing animation `dt` seconds further on."
  @spec step(World.t(), float()) :: World.t()
  def step(world, dt) do
    world
    |> World.things()
    |> Enum.filter(&(&1.playing and &1.animation != nil))
    |> Enum.reduce(world, fn thing, world -> advance(world, thing, dt) end)
  end

  defp advance(world, thing, dt) do
    case Shapes.look_art(world, thing) do
      nil ->
        world

      art ->
        case Map.fetch(art.animations, thing.animation) do
          {:ok, %{still: true}} ->
            world

          {:ok, animation} ->
            played(world, thing, animation, thing.since + dt * 1000 * rate(thing))

          :error ->
            world
        end
    end
  end

  defp rate(%{animation_rate: rate}), do: rate
  defp rate(_made_before_rates), do: 1.0

  defp played(world, thing, animation, since) do
    {position, _frame} = Cauldron2D.Art.frame_at(animation, since)
    ended? = Cauldron2D.Art.ended?(animation, since)

    world =
      World.update_thing(
        world,
        thing.id,
        &%{&1 | since: since, frame: position, playing: not ended?}
      )

    if ended?,
      do: Fire.fire(world, {:animation_ends, World.thing(world, thing.id), thing.animation}),
      else: world
  end
end
