defmodule Cauldron.Song do
  @moduledoc """
  A song: tracks of clips on bars, with sections and markers. It compiles to a
  `TuningFork.Composer.Arrangement` (`arrangement/1`), so the arrangement's render, bake,
  JSON and flattening all apply.

      defmodule Emberwick.Music.Night do
        use Cauldron.Song, bpm: 96, meter: 4, key: {:d, :minor}, kit: "RolandTR808"

        section :day, bars: 1..8
        section :night, bars: 9..16
        marker :dawn, bar: 17

        track :drums, instrument: "kick" do
          clip bars: 1..16, steps: [kick: "x.......x.......", hat: "..x...x...x...x."]
        end

        track :bass, instrument: "bass", gain_db: -3.0 do
          clip bars: 1..16, pattern: "x--.x--.x--.x-x.", pitches: [:d2, :d2, :f2, :a1]
        end

        track :melody, instrument: "gm_flute" do
          clip bars: 9..16, notes: [{0.0, :a4, 1.0}, {1.0, :c5, 0.5}, {1.5, :d5, 1.5}]
        end
      end

  ## `use Cauldron.Song`

  `:bpm` (required), `:meter` (beats a bar, default `4`), `:key` (`{tonic, mode}`),
  `:kit` (`:synth` or a drum machine's name) and `:reverb` (`0.0..1.0`).

  ## Clips

  `clip bars: first..last` and one of: `steps:` (drum name to a compact pattern),
  `pattern:` with `pitches:` or `chords:`, `notes:` (`{beat, pitch, length}` or with a
  velocity, `beat` from the clip's start), `strudel:` (a chain), `loop:` (Sonic Pi
  source) or `recording:` (a file). `step:` is the beats a pattern character lasts
  (default `0.25`). A pitch is a MIDI number or a name: `:c4` is 60, `:bb2` and `:fs3`
  are sharps and flats.
  """

  alias Cauldron.Audio.Clock
  alias TuningFork.Composer.Arrangement
  alias TuningFork.Composer.Arrangement.{Clip, Track}

  @steps %{c: 0, d: 2, e: 4, f: 5, g: 7, a: 9, b: 11}

  defmacro __using__(opts) do
    quote do
      import Cauldron.Song, only: [section: 2, marker: 2, track: 2, track: 3, clip: 1]
      Module.register_attribute(__MODULE__, :cauldron_sections, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_markers, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_tracks, accumulate: true)
      @cauldron_song unquote(opts)
      @cauldron_clips nil
      @before_compile Cauldron.Song
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    module = env.module
    opts = Module.get_attribute(module, :cauldron_song)
    sections = module |> Module.get_attribute(:cauldron_sections) |> Enum.reverse()
    markers = module |> Module.get_attribute(:cauldron_markers) |> Enum.reverse()
    tracks = module |> Module.get_attribute(:cauldron_tracks) |> Enum.reverse()
    arrangement = build(module, opts, sections, markers, tracks)

    quote do
      @doc false
      def __cauldron__(:role), do: :song
      def __cauldron__(:arrangement), do: unquote(Macro.escape(arrangement))
      def __cauldron__(:sections), do: unquote(Macro.escape(sections))
      def __cauldron__(:markers), do: unquote(Macro.escape(markers))
      def __cauldron__(:bpm), do: unquote(Keyword.fetch!(opts, :bpm))
      def __cauldron__(:meter), do: unquote(Keyword.get(opts, :meter, 4))
    end
  end

  @doc "A named section over a range of bars."
  defmacro section(name, bars: bars),
    do: quote(do: @cauldron_sections({unquote(name), unquote(bars)}))

  @doc "A named marker at a bar and beat."
  defmacro marker(name, opts) do
    quote do:
            @cauldron_markers(
              {unquote(name),
               {Keyword.fetch!(unquote(opts), :bar), Keyword.get(unquote(opts), :beat, 0.0) / 1}}
            )
  end

  @doc "A track of clips."
  defmacro track(name, opts \\ [], do: block) do
    quote do
      @cauldron_clips []
      unquote(block)
      @cauldron_tracks {unquote(name), unquote(opts), Enum.reverse(@cauldron_clips)}
      @cauldron_clips nil
    end
  end

  @doc "A clip of the track around it."
  defmacro clip(opts) do
    quote do: @cauldron_clips([unquote(opts) | @cauldron_clips])
  end

  @doc "The song's arrangement."
  @spec arrangement(module()) :: Arrangement.t()
  def arrangement(song), do: song.__cauldron__(:arrangement)

  @doc "The song's music clock (`Cauldron.Audio.Clock`): its tempo, meter, sections and markers."
  @spec clock(module()) :: Cauldron.Audio.Clock.t()
  def clock(song) do
    Clock.new(
      bpm: song.__cauldron__(:bpm),
      meter: song.__cauldron__(:meter),
      markers: song.__cauldron__(:markers),
      sections:
        for(
          {name, first..last//_} <- song.__cauldron__(:sections),
          do: {name, {first, last - first + 1}}
        )
    )
  end

  @doc "A pitch as a MIDI note: a number as it is, a name such as `:a4` or `:bb2` read."
  @spec pitch(atom() | 0..127 | nil) :: 0..127 | nil
  def pitch(nil), do: nil
  def pitch(number) when is_integer(number), do: number

  def pitch(name) when is_atom(name) do
    case Regex.run(~r/^([a-g])(s|b)?(-?\d)$/, Atom.to_string(name)) do
      [_, letter, accidental, octave] ->
        shift = %{"s" => 1, "b" => -1, "" => 0}[accidental]
        (String.to_integer(octave) + 1) * 12 + Map.fetch!(@steps, String.to_atom(letter)) + shift

      _other ->
        raise ArgumentError,
              "#{inspect(name)} is not a pitch: a letter, s or b, and an octave, as :a4 or :bb2"
    end
  end

  defp build(module, opts, sections, markers, tracks) do
    meter = Keyword.get(opts, :meter, 4)
    {tonic, mode} = Keyword.get(opts, :key, {:c, :major})

    Arrangement.new(
      name: module |> Module.split() |> List.last() |> Macro.underscore(),
      bpm: Keyword.fetch!(opts, :bpm),
      meter: meter,
      key: %{
        "tonic" => tonic |> Atom.to_string() |> String.upcase(),
        "mode" => Atom.to_string(mode)
      },
      kit: Keyword.get(opts, :kit, :synth),
      reverb: Keyword.get(opts, :reverb, 0.3),
      sections:
        for(
          {name, first..last//_} <- sections,
          do: %{name: Atom.to_string(name), bar: first, bars: last - first + 1}
        ),
      markers:
        for(
          {name, {bar, beat}} <- markers,
          do: %{name: Atom.to_string(name), bar: bar, beat: beat}
        ),
      tracks:
        for {name, track_opts, clips} <- tracks do
          Track.new(
            name: Atom.to_string(name),
            instrument: Keyword.get(track_opts, :instrument, "piano"),
            gain_db: Keyword.get(track_opts, :gain_db, 0.0) / 1,
            pan: Keyword.get(track_opts, :pan, 0.0) / 1,
            send: Keyword.get(track_opts, :send, 0.0) / 1,
            clips: Enum.map(clips, &clip_of(&1, meter))
          )
        end
    )
  end

  defp clip_of(opts, meter) do
    first..last//_ = Keyword.fetch!(opts, :bars)

    base = [
      bar: first,
      beat: 0.0,
      beats: (last - first + 1) * meter * 1.0,
      step: Keyword.get(opts, :step, 0.25) / 1
    ]

    kind =
      Enum.find(
        [:steps, :pattern, :notes, :strudel, :loop, :recording],
        &Keyword.has_key?(opts, &1)
      ) ||
        raise ArgumentError, "a clip has steps:, pattern:, notes:, strudel:, loop: or recording:"

    Clip.new(base ++ [{:kind, kind} | content(kind, opts)])
  end

  defp content(:steps, opts),
    do: [steps: Map.new(opts[:steps], fn {drum, text} -> {Atom.to_string(drum), text} end)]

  defp content(:pattern, opts) do
    [
      pattern: opts[:pattern],
      pitches: Enum.map(opts[:pitches] || [], &pitch/1),
      chords: Enum.map(opts[:chords] || [], fn chord -> Enum.map(chord, &pitch/1) end)
    ]
  end

  defp content(:notes, opts), do: [notes: Enum.map(opts[:notes], &note/1)]
  defp content(kind, opts), do: [{kind, opts[kind]}]

  defp note({beat, pitch, length}), do: note({beat, pitch, length, 100})

  defp note({beat, pitch, length, velocity}),
    do: %{beat: beat / 1, pitch: pitch(pitch), length: length / 1, velocity: velocity, sound: nil}
end
