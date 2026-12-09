defmodule Cauldron.Project.Motions do
  @moduledoc """
  Running motions (`Cauldron.Motion`) and tweens in world time: each tick a motion's
  tracks set their values on its thing or on the view, and the signals, sounds, moods
  and stingers it passed happen; a tween moves one value of a thing along an easing
  curve. A motion's time comes from the world's ticks, so a moving platform is in the
  same place on every machine.
  """

  alias Cauldron.Project.{Music, World}

  @doc "`world` with `motion` playing from its start, on `thing` or (`nil`) on the scene; one already playing on it starts again."
  @spec play(World.t(), module(), map() | nil) :: World.t()
  def play(world, motion, thing) do
    target = thing && thing.id
    running = Enum.reject(world.motions, &(&1[:motion] == motion and &1.target == target))

    %{world | motions: running ++ [%{motion: motion, target: target, time: 0.0}]}
    |> apply_tracks(motion, target, 0.0)
  end

  @doc "`world` with `motion` stopped where it is, on every target."
  @spec stop(World.t(), module()) :: World.t()
  def stop(world, motion),
    do: %{world | motions: Enum.reject(world.motions, &(&1[:motion] == motion))}

  @doc "`world` with `thing`'s `key` moving to `to` over `seconds` along `curve`; a tween already moving that key is replaced."
  @spec tween(World.t(), map(), atom(), term(), number(), atom()) :: World.t()
  def tween(world, thing, key, to, seconds, curve) do
    from = Map.fetch!(thing, key)
    tween = Cauldron.Tween.new(from, Cauldron.Motion.value(to), seconds / 1, curve)

    running =
      Enum.reject(world.motions, &(&1[:tween] != nil and &1.target == thing.id and &1.key == key))

    %{world | motions: running ++ [%{tween: tween, target: thing.id, key: key}]}
  end

  @doc "Whether `motion` is playing."
  @spec playing?(World.t(), module()) :: boolean()
  def playing?(world, motion), do: Enum.any?(world.motions, &(&1[:motion] == motion))

  @doc "`world` with every motion and tween `dt` seconds on; finished ones end."
  @spec step(World.t(), float()) :: World.t()
  def step(world, dt) do
    {running, world} =
      Enum.flat_map_reduce(world.motions, %{world | motions: []}, fn running, world ->
        advance(world, running, dt)
      end)

    %{world | motions: world.motions ++ running}
  end

  defp advance(world, %{tween: tween} = running, dt) do
    tween = Cauldron.Tween.step(tween, dt)

    world =
      World.update_thing(
        world,
        running.target,
        &Map.put(&1, running.key, Cauldron.Tween.value(tween))
      )

    cond do
      World.thing(world, running.target) == nil -> {[], world}
      Cauldron.Tween.done?(tween) -> {[], world}
      true -> {[%{running | tween: tween}], world}
    end
  end

  defp advance(world, %{motion: motion, target: target, time: time} = running, dt) do
    length = motion.__cauldron__(:length)
    later = time + dt
    world = events(world, motion, target, time, min(later, length))

    cond do
      target != nil and World.thing(world, target) == nil ->
        {[], world}

      later < length ->
        {[%{running | time: later}], apply_tracks(world, motion, target, later)}

      motion.__cauldron__(:loop) and length > 0 ->
        looped = later - length
        world = events(world, motion, target, -1.0, looped)
        {[%{running | time: looped}], apply_tracks(world, motion, target, looped)}

      true ->
        {[], apply_tracks(world, motion, target, length)}
    end
  end

  defp apply_tracks(world, motion, target, seconds) do
    Enum.reduce(motion.__cauldron__(:tracks), world, fn {name, keys}, world ->
      value = Cauldron.Motion.at(keys, seconds)

      case target do
        nil -> %{world | camera: Map.put(world.camera, name, value)}
        id -> World.update_thing(world, id, &Map.put(&1, name, value))
      end
    end)
  end

  defp events(world, motion, target, from, to) do
    motion.__cauldron__(:events)
    |> Enum.filter(fn {at, _event} -> at > from and at <= to end)
    |> Enum.reduce(world, fn {_at, event}, world -> happen(world, event, target) end)
  end

  defp happen(world, {:signal, name}, _target), do: %{world | signals: world.signals ++ [name]}

  defp happen(world, {:sound, name}, nil), do: World.event(world, name)

  defp happen(world, {:sound, name}, id) do
    case World.thing(world, id) do
      nil -> world
      thing -> World.event(world, {name, thing.at})
    end
  end

  defp happen(world, {:mood, mood}, _target), do: Music.set_mood(world, mood)
  defp happen(world, {:stinger, name}, _target), do: Music.stinger(world, name)
end
