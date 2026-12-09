defmodule Cauldron.Audio.Clock do
  @moduledoc """
  A piece's music time worked out from its tempo and meter: which bar and beat a moment
  falls in, which markers and section ends lie ahead, and the beats, bars and markers
  passed between two moments. Seconds are measured from the start of bar 1, beat 0, so a
  world that counts its own ticks hears the same beats on every machine.

      clock = Cauldron.Audio.Clock.new(bpm: 120, meter: 4, markers: [fall: {17, 0.0}], sections: [road: {1, 8}])
      Cauldron.Audio.Clock.position(clock, 5.25)
      #=> %{bar: 3, beat: 2.5, beats: 10.5}
      Cauldron.Audio.Clock.next(clock, 5.25, :bar)
      #=> 6.0

  Bars count from 1, beats within a bar from `0.0`. A marker or section start is
  `{bar, beat}`; a section is `{first_bar, bars}`.
  """

  @enforce_keys [:bpm, :meter]
  defstruct [:bpm, :meter, markers: %{}, sections: %{}]

  @type boundary ::
          :now
          | :beat
          | :bar
          | {:bars, pos_integer()}
          | :section_end
          | {:marker, atom()}
          | {:at, number()}
  @type t :: %__MODULE__{
          bpm: number(),
          meter: pos_integer(),
          markers: %{atom() => {pos_integer(), number()}},
          sections: %{atom() => {pos_integer(), pos_integer()}}
        }

  @doc "A clock of `:bpm` beats a minute and `:meter` beats a bar, with `:markers` and `:sections` by name."
  @spec new(keyword()) :: t()
  def new(opts) do
    %__MODULE__{
      bpm: Keyword.fetch!(opts, :bpm),
      meter: Keyword.fetch!(opts, :meter),
      markers: Map.new(Keyword.get(opts, :markers, [])),
      sections: Map.new(Keyword.get(opts, :sections, []))
    }
  end

  @doc "Seconds a beat lasts."
  @spec beat_seconds(t()) :: float()
  def beat_seconds(%__MODULE__{bpm: bpm}), do: 60.0 / bpm

  @doc "Seconds a bar lasts."
  @spec bar_seconds(t()) :: float()
  def bar_seconds(%__MODULE__{meter: meter} = clock), do: meter * beat_seconds(clock)

  @doc "The seconds at which `bar` (from 1) and `beat` (from 0.0) fall."
  @spec at(t(), pos_integer(), number()) :: float()
  def at(%__MODULE__{} = clock, bar, beat \\ 0.0),
    do: ((bar - 1) * clock.meter + beat) * beat_seconds(clock)

  @doc "Where `seconds` falls: the bar (from 1), the beat within it (from 0.0) and the beats since the start."
  @spec position(t(), number()) :: %{bar: integer(), beat: float(), beats: float()}
  def position(%__MODULE__{meter: meter} = clock, seconds) do
    beats = seconds / beat_seconds(clock)
    bar = floor(beats / meter)
    %{bar: bar + 1, beat: beats - bar * meter, beats: beats}
  end

  @doc """
  The first moment at or after `seconds` that is `boundary`: `:now` (`seconds` itself),
  the next `:beat` or `:bar` line, `{:bars, n}` (the bar line `n` bars on from the next),
  `:section_end` (the end of the section `seconds` falls in, by `:sections`),
  `{:marker, name}` (the marker's next time, the piece read as a loop of `length`
  seconds when given), or `{:at, seconds}`. A moment exactly on a line is that line.
  """
  @spec next(t(), number(), boundary(), number() | nil) :: float()
  def next(clock, seconds, boundary, length \\ nil)
  def next(_clock, seconds, :now, _length), do: seconds / 1
  def next(clock, seconds, :beat, _length), do: line(seconds, beat_seconds(clock))
  def next(clock, seconds, :bar, _length), do: line(seconds, bar_seconds(clock))

  def next(clock, seconds, {:bars, count}, _length),
    do: line(seconds, bar_seconds(clock)) + (count - 1) * bar_seconds(clock)

  def next(clock, seconds, :section_end, _length) do
    %{bar: bar} = position(clock, seconds)

    clock.sections
    |> Map.values()
    |> Enum.find(fn {first, bars} -> bar >= first and bar < first + bars end)
    |> case do
      {first, bars} -> at(clock, first + bars)
      nil -> next(clock, seconds, :bar)
    end
  end

  def next(clock, seconds, {:marker, name}, length) do
    {bar, beat} = Map.fetch!(clock.markers, name)
    mark = at(clock, bar, beat)

    cond do
      mark >= seconds -> mark
      length -> mark + Float.ceil((seconds - mark) / length) * length
      true -> mark
    end
  end

  def next(_clock, seconds, {:at, when_seconds}, _length), do: max(seconds, when_seconds) / 1

  @doc """
  The beats, bars and markers whose moment lies after `from` and at or before `to`, in
  time order: `{seconds, :beat}`, `{seconds, :bar}` and `{seconds, {:marker, name}}`,
  a bar line also a beat.
  """
  @spec crossed(t(), number(), number()) :: [{float(), :beat | :bar | {:marker, atom()}}]
  def crossed(_clock, from, to) when to <= from, do: []

  def crossed(clock, from, to) do
    beat = beat_seconds(clock)
    first = floor(from / beat) + 1
    last = floor(to / beat)

    lines =
      for index <- first..last//1, index * beat > from do
        seconds = index * beat

        if rem(index, clock.meter) == 0,
          do: [{seconds, :bar}, {seconds, :beat}],
          else: [{seconds, :beat}]
      end

    marks =
      for {name, {bar, mark_beat}} <- clock.markers,
          seconds = at(clock, bar, mark_beat),
          seconds > from and seconds <= to,
          do: {seconds, {:marker, name}}

    (List.flatten(lines) ++ marks)
    |> Enum.sort_by(fn {seconds, kind} -> {seconds, order(kind)} end)
  end

  defp order(:bar), do: 0
  defp order(:beat), do: 1
  defp order({:marker, _name}), do: 2

  defp line(seconds, size) do
    count = Float.ceil(seconds / size - 1.0e-9)
    max(count, 0.0) * size
  end
end
