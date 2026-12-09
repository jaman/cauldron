defmodule Cauldron3D.Scene.LightRig do
  @moduledoc """
  Generic dynamic lighting and `%Cauldron3D.Scene.Environment{}` mood controller.

  Interpolates smoothly between lighting presets (environment color, fog, exposure, bloom,
  and indexed `%Cauldron3D.Scene.Light{}` maps), supports deterministic per-light flicker
  (candles, firelight, failing batteries) and decaying transient pulses (lightning, sparks,
  flares), and emits ready-to-submit `Cauldron3D.Scene.Stream` changes.
  """

  alias Cauldron3D.Scene.{Environment, Light}

  @type light_id :: pos_integer()
  @type flicker :: %{amplitude: float(), speed: float(), phase: float()}
  @type pulse :: %{
          id: light_id(),
          color: {float(), float(), float()},
          peak_intensity: float(),
          remaining: float(),
          duration: float(),
          position: {float(), float(), float()},
          direction: {float(), float(), float()},
          kind: :directional | :point | :spot,
          range: float()
        }

  @type t :: %__MODULE__{
          environment: Environment.t(),
          target_environment: Environment.t(),
          lights: %{light_id() => Light.t()},
          target_lights: %{light_id() => Light.t()},
          flickers: %{light_id() => flicker()},
          flicker_enabled?: boolean(),
          pulses: [pulse()],
          transition_speed: float(),
          clock: float()
        }

  defstruct environment: %Environment{},
            target_environment: %Environment{},
            lights: %{},
            target_lights: %{},
            flickers: %{},
            flicker_enabled?: true,
            pulses: [],
            transition_speed: 3.0,
            clock: 0.0

  @doc "Creates a light rig with an initial `%Environment{}` and map of `%{id => %Light{}}`."
  @spec new(Environment.t(), %{light_id() => Light.t()}, keyword()) :: t()
  def new(%Environment{} = env \\ %Environment{}, lights \\ %{}, opts \\ []) do
    %__MODULE__{
      environment: env,
      target_environment: env,
      lights: lights,
      target_lights: lights,
      flicker_enabled?: Keyword.get(opts, :flicker_enabled?, true),
      transition_speed: Keyword.get(opts, :transition_speed, 3.0) * 1.0
    }
  end

  @doc "Smoothly transitions to a new `%Environment{}` and `%{id => %Light{}}` target mood."
  @spec transition(t(), Environment.t(), %{light_id() => Light.t()}, keyword()) :: t()
  def transition(%__MODULE__{} = rig, %Environment{} = env, lights, opts \\ []) do
    speed = Keyword.get(opts, :speed, rig.transition_speed) * 1.0
    %{rig | target_environment: env, target_lights: lights, transition_speed: speed}
  end

  @doc "Updates or adds a single target light by `id`."
  @spec set_light(t(), light_id(), Light.t()) :: t()
  def set_light(%__MODULE__{} = rig, id, %Light{} = light) do
    %{rig | target_lights: Map.put(rig.target_lights, id, light)}
  end

  @doc """
  Attaches a deterministic organic flicker curve to light `id` (e.g., candle or torch).
  Pass `amplitude: 0.0` to remove flicker.
  """
  @spec set_flicker(t(), light_id(), keyword()) :: t()
  def set_flicker(%__MODULE__{} = rig, id, opts) do
    amp = Keyword.get(opts, :amplitude, 0.12) * 1.0

    if amp <= 0.0 do
      %{rig | flickers: Map.delete(rig.flickers, id)}
    else
      flicker = %{
        amplitude: amp,
        speed: Keyword.get(opts, :speed, 7.5) * 1.0,
        phase: Keyword.get(opts, :phase, id * 1.37) * 1.0
      }

      %{rig | flickers: Map.put(rig.flickers, id, flicker)}
    end
  end

  @doc "Enables or pauses configured light flickers without removing their definitions."
  @spec set_flicker_enabled(t(), boolean()) :: t()
  def set_flicker_enabled(%__MODULE__{} = rig, enabled?) when is_boolean(enabled?) do
    %{rig | flicker_enabled?: enabled?}
  end

  @doc """
  Triggers a decaying transient light pulse (e.g., lightning flash, flare burst, spark).
  Options: `:kind` (`:point` | `:directional` | `:spot`), `:color`, `:intensity`,
  `:duration`, `:position`, `:direction`, `:range`.
  """
  @spec pulse(t(), light_id(), keyword()) :: t()
  def pulse(%__MODULE__{} = rig, id, opts \\ []) do
    duration = max(0.05, Keyword.get(opts, :duration, 0.35) * 1.0)
    {cr, cg, cb} = Keyword.get(opts, :color, {0.85, 0.92, 1.0})
    {px, py, pz} = Keyword.get(opts, :position, {0.0, 3.0, 0.0})
    {dx, dy, dz} = Keyword.get(opts, :direction, {0.0, -1.0, 0.0})

    entry = %{
      id: id,
      kind: Keyword.get(opts, :kind, :directional),
      color: {cr * 1.0, cg * 1.0, cb * 1.0},
      peak_intensity: Keyword.get(opts, :intensity, 4.0) * 1.0,
      remaining: duration,
      duration: duration,
      position: {px * 1.0, py * 1.0, pz * 1.0},
      direction: {dx * 1.0, dy * 1.0, dz * 1.0},
      range: Keyword.get(opts, :range, 16.0) * 1.0
    }

    pulses = [entry | Enum.reject(rig.pulses, &(&1.id == id))]
    %{rig | pulses: pulses}
  end

  @doc "Advances mood interpolation, flicker clock, and transient pulses by `dt` seconds."
  @spec step(t(), number()) :: t()
  def step(%__MODULE__{} = rig, dt) when dt <= 0, do: rig

  def step(%__MODULE__{} = rig, dt) do
    if idle?(rig) do
      rig
    else
      dt = dt * 1.0
      alpha = 1.0 - :math.exp(-rig.transition_speed * dt)
      env = lerp_env(rig.environment, rig.target_environment, alpha)
      lights = lerp_lights(rig.lights, rig.target_lights, alpha)

      pulses =
        rig.pulses
        |> Enum.map(&%{&1 | remaining: &1.remaining - dt})
        |> Enum.filter(&(&1.remaining > 0.0))

      env = if env_close?(env, rig.target_environment), do: rig.target_environment, else: env
      lights = if lights_close?(lights, rig.target_lights), do: rig.target_lights, else: lights

      %{rig | environment: env, lights: lights, pulses: pulses, clock: rig.clock + dt}
    end
  end

  @doc """
  Advances by `dt` seconds and returns `{next_rig, changes}`.
  Returns `{rig, []}` when already `idle?/1` so callers skip redundant submits.
  """
  @spec step_changes(t(), number()) :: {t(), [Environment.t() | {:light, light_id(), Light.t()}]}
  def step_changes(%__MODULE__{} = rig, dt) do
    if idle?(rig) do
      {rig, []}
    else
      next = step(rig, dt)
      {next, changes(next)}
    end
  end

  @doc "True when no active flicker, pulse, or mood transition is currently changing."
  @spec idle?(t()) :: boolean()
  def idle?(
        %__MODULE__{flickers: flickers, flicker_enabled?: flicker_enabled?, pulses: pulses} = rig
      ) do
    (not flicker_enabled? or map_size(flickers) == 0) and pulses == [] and
      env_close?(rig.environment, rig.target_environment) and
      lights_close?(rig.lights, rig.target_lights)
  end

  @doc "Produces `Cauldron3D.Scene.Stream` changes (`[%Environment{} | {:light, id, %Light{}}]`)."
  @spec changes(t()) :: [Environment.t() | {:light, light_id(), Light.t()}]
  def changes(%__MODULE__{} = rig) do
    base_lights =
      Enum.map(rig.lights, fn {id, light} ->
        flicker = if rig.flicker_enabled?, do: Map.get(rig.flickers, id), else: nil
        {:light, id, apply_flicker(light, flicker, rig.clock)}
      end)

    pulse_lights =
      Enum.map(rig.pulses, fn p ->
        frac = p.remaining / p.duration
        intensity = p.peak_intensity * frac * frac

        {:light, p.id,
         %Light{
           kind: p.kind,
           color: p.color,
           intensity: intensity,
           position: p.position,
           direction: p.direction,
           range: p.range
         }}
      end)

    [rig.environment | base_lights ++ pulse_lights]
  end

  defp apply_flicker(light, nil, _clock), do: light

  defp apply_flicker(%Light{} = light, %{amplitude: amp, speed: speed, phase: phase}, clock) do
    t = clock * speed + phase
    wave = 0.6 * :math.sin(t) + 0.3 * :math.sin(t * 2.31 + 0.7) + 0.1 * :math.cos(t * 4.7)
    %{light | intensity: max(0.0, light.intensity * (1.0 + wave * amp))}
  end

  defp lerp_env(a, b, t) do
    %{
      b
      | sky_top: lerp3(a.sky_top, b.sky_top, t),
        sky_horizon: lerp3(a.sky_horizon, b.sky_horizon, t),
        sky_ground: lerp3(a.sky_ground, b.sky_ground, t),
        ambient: lerp3(a.ambient, b.ambient, t),
        ambient_intensity: lerp(a.ambient_intensity, b.ambient_intensity, t),
        fog_color: lerp3(a.fog_color, b.fog_color, t),
        fog_density: lerp(a.fog_density, b.fog_density, t),
        exposure: lerp(a.exposure, b.exposure, t),
        bloom_strength: lerp(a.bloom_strength, b.bloom_strength, t),
        bloom_threshold: lerp(a.bloom_threshold, b.bloom_threshold, t)
    }
  end

  defp lerp_lights(current, target, alpha) do
    ids = Enum.uniq(Map.keys(current) ++ Map.keys(target))

    Enum.reduce(ids, %{}, fn id, acc ->
      merge_light(acc, id, Map.get(current, id), Map.get(target, id), alpha)
    end)
  end

  defp merge_light(acc, id, nil, tgt, alpha),
    do: Map.put(acc, id, %{tgt | intensity: lerp(0.0, tgt.intensity, alpha)})

  defp merge_light(acc, id, cur, nil, alpha) do
    next_i = lerp(cur.intensity, 0.0, alpha)
    if next_i < 1.0e-3, do: acc, else: Map.put(acc, id, %{cur | intensity: next_i})
  end

  defp merge_light(acc, id, cur, tgt, alpha),
    do: Map.put(acc, id, lerp_light(cur, tgt, alpha))

  defp lerp_light(a, b, t) do
    %{
      b
      | color: lerp3(a.color, b.color, t),
        intensity: lerp(a.intensity, b.intensity, t),
        position: lerp3(a.position, b.position, t),
        direction: lerp3(a.direction, b.direction, t),
        range: lerp(a.range, b.range, t),
        inner_cone: lerp(a.inner_cone, b.inner_cone, t),
        outer_cone: lerp(a.outer_cone, b.outer_cone, t)
    }
  end

  defp env_close?(a, b) do
    vec_err(a.ambient, b.ambient) < 1.0e-3 and
      abs(a.ambient_intensity - b.ambient_intensity) < 1.0e-3 and
      abs(a.fog_density - b.fog_density) < 1.0e-4 and
      abs(a.exposure - b.exposure) < 1.0e-3
  end

  defp lights_close?(a, b) do
    map_size(a) == map_size(b) and
      Enum.all?(a, fn {id, la} ->
        case Map.get(b, id) do
          nil -> false
          lb -> abs(la.intensity - lb.intensity) < 1.0e-3 and vec_err(la.color, lb.color) < 1.0e-3
        end
      end)
  end

  defp lerp(a, b, t), do: a + (b - a) * t

  defp lerp3({ax, ay, az}, {bx, by, bz}, t) do
    {ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t}
  end

  defp vec_err({ax, ay, az}, {bx, by, bz}), do: abs(ax - bx) + abs(ay - by) + abs(az - bz)
end
