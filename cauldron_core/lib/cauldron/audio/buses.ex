defmodule Cauldron.Audio.Buses do
  @moduledoc """
  The levels of an audio instance's four buses, `:music`, `:effects`, `:voice` and
  `:ambience`, from the levels the player set, the snapshot in force and the ducking
  under way.

  A snapshot gives a bus a level, scaling the one set, and a low-pass cutoff in hertz:
  `%{music: [level: 0.5, cutoff: 1200.0], effects: [cutoff: 900.0]}`. `nil` clears it.

  A ducking rule `{lowered, under, db}` lowers bus `lowered` by `db` decibels while a sound
  on bus `under` sounds. The level eases down over the attack, holds while the sound
  sounds, and eases back over the release once it ends. While several sounds duck one
  bus, the deepest wins. Times are milliseconds on one clock the caller keeps.

      buses = Cauldron.Audio.Buses.new(ducks: [{:music, :voice, -9.0}])
      buses = Cauldron.Audio.Buses.sound(buses, :voice, {:until, 1_500}, 0)
      Cauldron.Audio.Buses.level(buses, :music, 500)
      #=> 0.124...

  ## Options of `new/1`

    * `:levels` — the set levels, each 0.0 to 1.0, over `%{music: 0.35, effects: 0.85,
      voice: 1.0, ambience: 0.7}`
    * `:ducks` — the ducking rules. Default: music 9 dB and ambience 6 dB under voice
    * `:attack` and `:release` — milliseconds. Defaults 80 and 300
  """

  @buses [:music, :effects, :voice, :ambience]
  @levels %{music: 0.35, effects: 0.85, voice: 1.0, ambience: 0.7}
  @ducks [{:music, :voice, -9.0}, {:ambience, :voice, -6.0}]
  @step 40

  defstruct levels: @levels,
            snapshot: %{},
            ducks: @ducks,
            active: [],
            attack: 80,
            release: 300,
            muted?: false

  @type bus :: :music | :effects | :voice | :ambience
  @type lasting :: {:until, integer()} | {:held, term()}
  @type rule :: {bus(), bus(), number()}
  @type t :: %__MODULE__{
          levels: %{bus() => float()},
          snapshot: %{bus() => %{level: float(), cutoff: float() | nil}},
          ducks: [rule()],
          active: [%{bus: bus(), factor: float(), from: integer(), lasting: lasting()}],
          attack: pos_integer(),
          release: pos_integer(),
          muted?: boolean()
        }

  @doc "The bus names."
  @spec buses() :: [bus()]
  def buses, do: @buses

  @doc "Buses from `opts`; see the module documentation."
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    %__MODULE__{
      levels: Map.merge(@levels, clamped(Keyword.get(opts, :levels, %{}))),
      ducks: Keyword.get(opts, :ducks, @ducks),
      attack: Keyword.get(opts, :attack, 80),
      release: Keyword.get(opts, :release, 300)
    }
  end

  @doc "`buses` with the set levels of the buses in `levels` changed."
  @spec set_levels(t(), map()) :: t()
  def set_levels(%__MODULE__{} = buses, levels),
    do: %{buses | levels: Map.merge(buses.levels, clamped(levels))}

  @doc "The level the player set for `bus`."
  @spec set_level(t(), bus()) :: float()
  def set_level(%__MODULE__{levels: levels}, bus), do: Map.fetch!(levels, bus)

  @doc "`buses` with `spec` as the snapshot in force, or none with `nil`."
  @spec snapshot(t(), map() | nil) :: t()
  def snapshot(%__MODULE__{} = buses, nil), do: %{buses | snapshot: %{}}

  def snapshot(%__MODULE__{} = buses, spec) do
    snapshot =
      for {bus, opts} <- spec, bus in @buses, into: %{} do
        opts = Map.new(opts)
        {bus, %{level: Map.get(opts, :level, 1.0) / 1, cutoff: cutoff_of(Map.get(opts, :cutoff))}}
      end

    %{buses | snapshot: snapshot}
  end

  @doc "`buses` silent, or sounding again at their levels."
  @spec mute(t(), boolean()) :: t()
  def mute(%__MODULE__{} = buses, muted?), do: %{buses | muted?: muted?}

  @doc """
  `buses` with a sound started on `bus` at `now`, lasting until a time or held under a
  key until `stop/3`: every bus its ducking rules lower under `bus` is ducked meanwhile.
  """
  @spec sound(t(), bus(), lasting(), integer()) :: t()
  def sound(%__MODULE__{} = buses, bus, lasting, now) do
    ducked =
      for {lowered, ^bus, db} <- buses.ducks,
          do: %{bus: lowered, factor: :math.pow(10, db / 20), from: now, lasting: lasting}

    %{buses | active: buses.active ++ ducked}
  end

  @doc "`buses` with the sound held under `key` ended at `now`; what it ducked eases back."
  @spec stop(t(), term(), integer()) :: t()
  def stop(%__MODULE__{} = buses, key, now) do
    active =
      Enum.map(buses.active, fn
        %{lasting: {:held, ^key}} = duck -> %{duck | lasting: {:until, now}}
        duck -> duck
      end)

    %{buses | active: active}
  end

  @doc "The level `bus` sounds at, at `now`."
  @spec level(t(), bus(), integer()) :: float()
  def level(%__MODULE__{muted?: true}, _bus, _now), do: 0.0

  def level(%__MODULE__{} = buses, bus, now) do
    snapshot = buses.snapshot |> Map.get(bus, %{}) |> Map.get(:level, 1.0)
    set_level(buses, bus) * snapshot * ducking(buses, bus, now)
  end

  @doc "The low-pass cutoff the snapshot gives `bus`, in hertz, or `nil`."
  @spec cutoff(t(), bus()) :: float() | nil
  def cutoff(%__MODULE__{snapshot: snapshot}, bus),
    do: snapshot |> Map.get(bus, %{}) |> Map.get(:cutoff)

  @doc "`buses` without the ducking that has fully eased back by `now`."
  @spec prune(t(), integer()) :: t()
  def prune(%__MODULE__{} = buses, now),
    do: %{buses | active: Enum.reject(buses.active, &ended?(&1, now, buses.release))}

  @doc """
  Milliseconds from `now` until a level next changes: soon while one is easing, at the
  end of a timed sound, `nil` when nothing will change by itself.
  """
  @spec next_change(t(), integer()) :: non_neg_integer() | nil
  def next_change(%__MODULE__{active: active} = buses, now) do
    active
    |> Enum.map(&next_of(&1, now, buses))
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  defp ducking(buses, bus, now) do
    buses.active
    |> Enum.filter(&(&1.bus == bus))
    |> Enum.map(&factor_at(&1, now, buses))
    |> Enum.min(fn -> 1.0 end)
  end

  defp factor_at(%{factor: factor, from: from, lasting: lasting}, now, buses) do
    down = clamp((now - from) / buses.attack)

    back =
      case lasting do
        {:held, _key} -> 0.0
        {:until, until} -> clamp((now - until) / buses.release)
      end

    1.0 - (1.0 - factor) * down * (1.0 - back)
  end

  defp next_of(%{from: from, lasting: lasting}, now, buses) do
    cond do
      now < from + buses.attack -> @step
      match?({:held, _key}, lasting) -> nil
      elem(lasting, 1) > now -> elem(lasting, 1) - now
      now < elem(lasting, 1) + buses.release -> @step
      true -> nil
    end
  end

  defp ended?(%{lasting: {:until, until}}, now, release), do: now >= until + release
  defp ended?(_duck, _now, _release), do: false

  defp clamp(value), do: value |> max(0.0) |> min(1.0)

  defp clamped(levels) do
    for {bus, level} <- levels, bus in @buses, into: %{}, do: {bus, clamp(level / 1)}
  end

  defp cutoff_of(nil), do: nil
  defp cutoff_of(hz), do: hz / 1
end
