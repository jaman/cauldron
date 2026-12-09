defmodule Cauldron.Project.Music do
  @moduledoc """
  The music state in the world value: the mood, the piece and section playing and when
  its first bar began, a transition waiting for its moment, the parameters, the stingers
  due, and the playable stems let sound or muted. Music time is worked out from the
  piece's clock (`Cauldron.Audio.Clock`) and the world's own time, so beats, bars and
  markers fire the same on every machine and in a replay, and every player hears the
  same place.

  A section loops while it plays. A transition lands on the boundary the soundtrack's
  rule for the pair names (`Cauldron.Soundtrack.rule_for/3`): at the next beat or bar,
  some bars on, at the section's end, or at a marker; a bridge section (`through:`) plays
  once between. A project with no soundtrack keeps the mood alone.

  The view carries `view/1`, which the client cues `Cauldron.Audio.Music` from.
  """

  alias Cauldron.Audio.Clock
  alias Cauldron.Project.{Fire, World}
  alias TuningFork.Composer.Arrangement

  @window 0.12

  @doc "`world` going to `mood` as the soundtrack's transition says; option `now: true` changes at once, from the section's start."
  @spec set_mood(World.t(), atom(), keyword()) :: World.t()
  def set_mood(world, mood, opts \\ []) do
    case soundtrack(world) do
      nil -> %{world | music: Map.put(world.music, :mood, mood)}
      soundtrack -> moving(world, soundtrack, mood, opts)
    end
  end

  @doc "`world` with the soundtrack parameter `name` at `value`, held to `0..1`."
  @spec set_parameter(World.t(), atom(), number()) :: World.t()
  def set_parameter(world, name, value),
    do: %{
      world
      | music:
          Map.update(
            world.music,
            :parameters,
            %{name => clamp(value)},
            &Map.put(&1, name, clamp(value))
          )
    }

  @doc "`world` with the stinger `name` due at its next beat or bar."
  @spec stinger(World.t(), atom()) :: World.t()
  def stinger(world, name) do
    with soundtrack when soundtrack != nil <- soundtrack(world),
         {:ok, stinger} <- Map.fetch(soundtrack.__cauldron__(:stingers), name) do
      at = boundary(world, soundtrack, stinger.at)
      section = Map.get(stinger.moods, mood(world), stinger.section)

      due = %{
        name: name,
        piece: stinger.piece,
        section: section,
        at: at,
        duck_db: stinger.duck_db
      }

      %{world | music: Map.update(world.music, :stingers, [due], &(Enum.take(&1, 7) ++ [due]))}
    else
      _none -> world
    end
  end

  @doc "`world` with the playable stem `stem` sounding (`true`) or muted from now."
  @spec stem(World.t(), atom(), boolean()) :: World.t()
  def stem(world, stem, on?),
    do: %{world | music: Map.update(world.music, :stems, %{stem => on?}, &Map.put(&1, stem, on?))}

  @doc "The mood the music is in, or `nil`."
  @spec mood(World.t()) :: atom() | nil
  def mood(world), do: Map.get(world.music, :mood)

  @doc "Where the music is now, in seconds from the piece's bar 1, or `nil` with none playing."
  @spec position(World.t()) :: float() | nil
  def position(world), do: position(world, world.time)

  @doc """
  The next note of the playable track `stem` of the playing song within the timing
  window either side of now: `{seconds, pitch}` in the piece's time, or `nil`.
  """
  @spec note_due(World.t(), atom()) :: {float(), term()} | nil
  def note_due(world, stem) do
    with soundtrack when soundtrack != nil <- soundtrack(world),
         %{song: song} <- Map.get(soundtrack.__cauldron__(:pieces), world.music[:piece]),
         now when now != nil <- position(world) do
      song
      |> notes(stem)
      |> Enum.find(fn {seconds, _pitch} -> abs(seconds - now) <= @window end)
    else
      _none -> nil
    end
  end

  @doc "`world` with music time `dt` seconds on: a transition whose moment came taken, and `beat`, `bar` and `marker` fired for those passed."
  @spec step(World.t(), float()) :: World.t()
  def step(world, dt) do
    case soundtrack(world) do
      nil -> world
      _soundtrack -> world |> beats(world.time, world.time + dt) |> land(world.time + dt)
    end
  end

  @doc "What the clients play: `nil`, or the piece, section, layer levels, cutoffs, the buses' snapshot, where the section began (world seconds), the fade, the stingers and the stems."
  @spec view(World.t()) :: map() | nil
  def view(world) do
    with soundtrack when soundtrack != nil <- soundtrack(world),
         piece when piece != nil <- world.music[:piece] do
      %{
        piece: piece,
        section: world.music.section,
        mood: world.music.mood,
        layers: levels(world, soundtrack),
        cutoffs: cutoffs(world, soundtrack),
        start: world.music.start,
        offset: world.music.offset,
        into: into(world, soundtrack),
        snapshot: snapshot(world, soundtrack),
        fade: Map.get(world.music, :fade, 0.5),
        change: Map.get(world.music, :change, 0),
        stingers: Map.get(world.music, :stingers, []),
        stems: Map.get(world.music, :stems, %{}),
        time: world.time
      }
    else
      _none -> nil
    end
  end

  defp soundtrack(world), do: world.project.__cauldron__(:project).soundtrack

  defp into(world, soundtrack) do
    clock = Cauldron.Soundtrack.clock(soundtrack, world.music.piece)
    (position(world) || 0.0) - section_start(clock, world.music.section)
  end

  defp snapshot(world, soundtrack) do
    named =
      (world.scene && world.scene.__cauldron__(:snapshot)) || mood_snapshot(world, soundtrack)

    if named, do: Map.get(soundtrack.__cauldron__(:snapshots), named)
  end

  defp mood_snapshot(world, soundtrack) do
    case Map.get(soundtrack.__cauldron__(:moods), world.music[:mood]) do
      %{snapshot: name} -> name
      _none -> nil
    end
  end

  defp moving(world, soundtrack, mood, opts) do
    current = mood(world)
    target = Map.fetch!(soundtrack.__cauldron__(:moods), mood)

    cond do
      current == mood and world.music[:piece] != nil ->
        world

      Keyword.get(opts, :now, false) or world.music[:piece] == nil ->
        start(world, mood, target, world.time, 0.0, 0.0)

      true ->
        rule = Cauldron.Soundtrack.rule_for(soundtrack, current, mood)
        at = boundary(world, soundtrack, at_of(rule.at))
        pending = %{to: mood, at: at, enter: rule.enter, fade: rule.fade, through: rule.through}
        %{world | music: Map.put(world.music, :pending, pending)}
    end
  end

  defp at_of(:next_beat), do: :beat
  defp at_of(:next_bar), do: :bar
  defp at_of(other), do: other

  defp boundary(world, soundtrack, at) do
    case {world.music[:piece], position(world)} do
      {nil, _} ->
        world.time

      {piece, now} ->
        clock = Cauldron.Soundtrack.clock(soundtrack, piece)
        world.time + (Clock.next(clock, now, at_of(at), section_length(world, clock)) - now)
    end
  end

  defp land(world, now) do
    case world.music[:pending] do
      %{at: at} = pending when at <= now -> take(world, pending)
      _waiting -> bridge_done(world, now)
    end
  end

  defp take(world, %{through: nil} = pending) do
    soundtrack = soundtrack(world)
    target = Map.fetch!(soundtrack.__cauldron__(:moods), pending.to)
    offset = entry(world, soundtrack, target, pending.enter)

    start(
      %{world | music: Map.delete(world.music, :pending)},
      pending.to,
      target,
      pending.at,
      offset,
      pending.fade
    )
  end

  defp take(world, %{through: bridge} = pending) do
    soundtrack = soundtrack(world)
    clock = Cauldron.Soundtrack.clock(soundtrack, world.music.piece)
    {first, bars} = Map.fetch!(clock.sections, bridge)
    length = bars * Clock.bar_seconds(clock)

    music =
      world.music
      |> Map.merge(%{
        section: bridge,
        start: pending.at,
        offset: Clock.at(clock, first),
        fade: pending.fade,
        change: Map.get(world.music, :change, 0) + 1
      })
      |> Map.put(:pending, %{pending | through: nil, at: pending.at + length})

    %{world | music: music}
  end

  defp bridge_done(world, _now), do: world

  defp start(world, mood, target, at, offset, fade) do
    soundtrack = soundtrack(world)
    clock = Cauldron.Soundtrack.clock(soundtrack, target.piece)
    first = section_start(clock, target.section)

    music =
      Map.merge(world.music, %{
        mood: mood,
        piece: target.piece,
        section: target.section,
        start: at,
        offset: first + offset,
        fade: fade,
        change: Map.get(world.music, :change, 0) + 1
      })

    %{world | music: music}
  end

  defp entry(_world, _soundtrack, _target, :start), do: 0.0

  defp entry(world, soundtrack, target, :same_position) do
    clock = Cauldron.Soundtrack.clock(soundtrack, target.piece)
    length = section_length(world, clock) || 1.0
    now = position(world) || 0.0
    current_first = section_start(clock, world.music.section)
    :math.fmod(now - current_first, length)
  end

  defp entry(_world, soundtrack, target, {:marker, name}) do
    clock = Cauldron.Soundtrack.clock(soundtrack, target.piece)
    {bar, beat} = Map.fetch!(clock.markers, name)
    Clock.at(clock, bar, beat) - section_start(clock, target.section)
  end

  defp position(world, time) do
    with piece when piece != nil <- world.music[:piece],
         soundtrack when soundtrack != nil <- soundtrack(world) do
      clock = Cauldron.Soundtrack.clock(soundtrack, piece)
      first = section_start(clock, world.music.section)
      length = section_length(world, clock)
      into = world.music.offset - first + (time - world.music.start)
      first + if(length, do: :math.fmod(max(into, 0.0), length), else: into)
    else
      _none -> nil
    end
  end

  defp beats(world, from, to) do
    case {position(world, from), position(world, to)} do
      {nil, _} ->
        world

      {start, finish} when finish >= start ->
        clock = Cauldron.Soundtrack.clock(soundtrack(world), world.music.piece)
        clock |> Clock.crossed(start, finish) |> Enum.reduce(world, &fire_beat(&2, &1))

      {_start, _wrapped} ->
        world
    end
  end

  defp fire_beat(world, {_seconds, :beat}), do: Fire.fire(world, :beat)
  defp fire_beat(world, {_seconds, :bar}), do: Fire.fire(world, :bar)
  defp fire_beat(world, {_seconds, {:marker, name}}), do: Fire.fire(world, {:marker, name})

  defp section_start(clock, section) do
    case Map.fetch(clock.sections, section) do
      {:ok, {first, _bars}} -> Clock.at(clock, first)
      :error -> 0.0
    end
  end

  defp section_length(world, clock) do
    case Map.fetch(clock.sections, world.music[:section]) do
      {:ok, {_first, bars}} -> bars * Clock.bar_seconds(clock)
      :error -> nil
    end
  end

  defp levels(world, soundtrack) do
    mood = Map.get(soundtrack.__cauldron__(:moods), world.music.mood, %{layers: %{}})
    parameters = Map.get(world.music, :parameters, %{})

    Enum.reduce(soundtrack.__cauldron__(:parameters), mood.layers, fn {name, drives}, layers ->
      value = Map.get(parameters, name, 0.0)

      Enum.reduce(drives, layers, fn
        %{layer: layer, from: from, to: to}, layers when layer != nil ->
          Map.put(layers, layer, Map.get(layers, layer, 1.0) * (from + (to - from) * value))

        _cutoff, layers ->
          layers
      end)
    end)
  end

  defp cutoffs(world, soundtrack) do
    parameters = Map.get(world.music, :parameters, %{})

    for {name, drives} <- soundtrack.__cauldron__(:parameters),
        %{cutoff: layer, from: from, to: to} <- drives,
        layer != nil,
        into: %{},
        do: {layer, from + (to - from) * Map.get(parameters, name, 0.0)}
  end

  defp notes(song, stem) do
    arrangement = Cauldron.Song.arrangement(song)
    seconds = 60.0 / arrangement.bpm
    name = Atom.to_string(stem)

    with %{} = track <- Enum.find(arrangement.tracks, &(&1.name == name)),
         {:ok, notes} <- Arrangement.notes(arrangement, track) do
      Enum.map(notes, &{&1.beat * seconds, &1.pitch})
    else
      _none -> []
    end
  end

  defp clamp(value), do: value |> max(0.0) |> min(1.0)
end
