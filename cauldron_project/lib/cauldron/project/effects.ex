defmodule Cauldron.Project.Effects do
  @moduledoc """
  Effects in the world value: particles from bursts and from things that emit, the
  players' view shaking, and hit-stop. Every particle is drawn from the world's random
  numbers and moved in world time, so a replay shows the same sparks.

  A particle is `%{at, velocity, left, color, glyph}`: `{x, y}` and `{vx, vy}` in tiles
  and tiles a second, the seconds it has left, an `{r, g, b}` and the character it is
  drawn as. The view draws particles as colored glyphs over the world.

  ## Burst and emit options

    * `:count` — particles in a burst. Default `8`
    * `:rate` — particles a second from a thing that emits. Default `10`
    * `:speed` — tiles a second they leave at, the most. Default `2.0`
    * `:seconds` — how long each lasts. Default `0.6`
    * `:gravity` — tiles a second squared drawing them down. Default `0.0`
    * `:color` — `"#rrggbb"` or `{r, g, b}`. Default `{255, 190, 90}`
    * `:glyph` — the character drawn. Default `"*"`
  """

  alias Cauldron.Project.World

  @most 400

  @doc "`world` with a burst of particles at `{x, y}`."
  @spec burst(World.t(), {number(), number()}, keyword()) :: World.t()
  def burst(world, at, opts) do
    {particles, world} = particles(world, at, Keyword.get(opts, :count, 8), opts)
    put_particles(world, particles ++ world.effects.particles)
  end

  @doc "`world` with `thing` giving off particles each tick until `stop_emitting/2`."
  @spec emit(World.t(), map(), keyword()) :: World.t()
  def emit(world, thing, opts) do
    emitter = %{opts: opts, owed: 0.0}

    %{
      world
      | effects: %{world.effects | emitters: Map.put(world.effects.emitters, thing.id, emitter)}
    }
  end

  @doc "`world` with `thing` no longer giving off particles."
  @spec stop_emitting(World.t(), map()) :: World.t()
  def stop_emitting(world, thing),
    do: %{
      world
      | effects: %{world.effects | emitters: Map.delete(world.effects.emitters, thing.id)}
    }

  @doc "`world` with the view shaking by `tiles`, fading over `seconds`."
  @spec shake(World.t(), number(), number()) :: World.t()
  def shake(world, tiles, seconds),
    do: %{
      world
      | effects: %{
          world.effects
          | shake: %{amplitude: tiles / 1, duration: seconds / 1, elapsed: 0.0}
        }
    }

  @doc "`world` held still for `seconds`."
  @spec hit_stop(World.t(), number()) :: World.t()
  def hit_stop(world, seconds),
    do: %{world | effects: %{world.effects | hold: max(world.effects.hold, seconds / 1)}}

  @doc "Whether hit-stop holds the world still this tick."
  @spec holding?(World.t()) :: boolean()
  def holding?(world), do: world.effects.hold > 0

  @doc "The view's shake offset now, `{dx, dy}` in tiles."
  @spec offset(World.t()) :: {float(), float()}
  def offset(%World{effects: %{shake: nil}}), do: {0.0, 0.0}

  def offset(%World{
        effects: %{shake: %{amplitude: amplitude, duration: duration, elapsed: elapsed}}
      }) do
    strength = amplitude * (1 - elapsed / duration)
    {strength * Cauldron.Math.sin(elapsed * 73.0), strength * Cauldron.Math.cos(elapsed * 61.0)}
  end

  @doc "`{r, g, b}` from `\"#rrggbb\"`, a tuple, or `nil`."
  @spec color(String.t() | {byte(), byte(), byte()} | nil) :: {byte(), byte(), byte()} | nil
  def color(nil), do: nil
  def color({_r, _g, _b} = rgb), do: rgb

  def color("#" <> hex) do
    <<r, g, b>> = Base.decode16!(hex, case: :mixed)
    {r, g, b}
  end

  @doc "`world` with its particles moved, its emitters run and its shake and hit-stop counted down, `dt` seconds on."
  @spec step(World.t(), float()) :: World.t()
  def step(world, dt) do
    world
    |> emitters(dt)
    |> move(dt)
    |> count_down(dt)
  end

  defp emitters(world, dt) do
    Enum.reduce(world.effects.emitters, world, fn {id, emitter}, world ->
      case World.thing(world, id) do
        nil ->
          stop_emitting(world, %{id: id})

        thing ->
          owed = emitter.owed + Keyword.get(emitter.opts, :rate, 10) * dt
          count = trunc(owed)
          {particles, world} = particles(world, thing.at, count, emitter.opts)
          emitters = Map.put(world.effects.emitters, id, %{emitter | owed: owed - count})
          world = %{world | effects: %{world.effects | emitters: emitters}}
          put_particles(world, particles ++ world.effects.particles)
      end
    end)
  end

  defp move(world, dt) do
    particles =
      for %{left: left} = particle <- world.effects.particles, left - dt > 0 do
        {x, y} = particle.at
        {vx, vy} = particle.velocity

        %{
          particle
          | at: {x + vx * dt, y + vy * dt},
            velocity: {vx, vy + particle.gravity * dt},
            left: left - dt
        }
      end

    put_particles(world, particles)
  end

  defp count_down(world, dt) do
    shake =
      case world.effects.shake do
        nil ->
          nil

        %{elapsed: elapsed, duration: duration} = shake ->
          if elapsed + dt >= duration, do: nil, else: %{shake | elapsed: elapsed + dt}
      end

    %{world | effects: %{world.effects | shake: shake, hold: max(0.0, world.effects.hold - dt)}}
  end

  defp put_particles(world, particles),
    do: %{world | effects: %{world.effects | particles: Enum.take(particles, @most)}}

  defp particles(world, _at, count, _opts) when count <= 0, do: {[], world}

  defp particles(world, at, count, opts) do
    speed = Keyword.get(opts, :speed, 2.0)

    base = %{
      left: Keyword.get(opts, :seconds, 0.6) / 1,
      color: color(Keyword.get(opts, :color, {255, 190, 90})),
      glyph: Keyword.get(opts, :glyph, "*"),
      gravity: Keyword.get(opts, :gravity, 0.0) / 1
    }

    Enum.map_reduce(1..count, world, fn _n, world ->
      {turn, world} = World.draw(world, &Cauldron.Rng.between(&1, 0, 3599))
      {push, world} = World.draw(world, &Cauldron.Rng.between(&1, 20, 100))
      {sine, cosine} = Cauldron.Math.sin_cos(turn / 1800 * Cauldron.Math.pi())
      reach = speed * push / 100
      {Map.merge(base, %{at: at, velocity: {cosine * reach, sine * reach}}), world}
    end)
  end
end
