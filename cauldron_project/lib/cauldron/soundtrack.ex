defmodule Cauldron.Soundtrack do
  @moduledoc """
  What music plays when: pieces, moods, parameters, transitions, stingers and the mood
  of each screen.

      defmodule Emberwick.Soundtrack do
        use Cauldron.Soundtrack

        piece :village, song: Emberwick.Music.Night

        mood :day, piece: :village, section: :day, layers: [melody: 1.0, drums: 0.4, pad: 0.8]
        mood :night, piece: :village, section: :night, layers: [melody: 0.6, drums: 1.0, pad: 1.0]

        parameter :cold, layer: :drums, from: 0.6, to: 1.2
        parameter :cold, cutoff: :pad, from: 4000.0, to: 800.0

        transition :day, :dusk, at: :next_bar, enter: :start, fade: 1.0
        transition :any, :dawn, at: {:marker, :dawn}, through: :bridge

        stinger :bell, piece: :village, section: :bell, at: :next_beat, duck_db: -6.0

        screen :title, :day
      end

  ## Declarations

    * `piece name, song: module` — a `Cauldron.Song`; or `piece name, bundle: path`, a
      baked `TuningFork.Song` bundle under `priv/`, with `bpm:` and `meter:`
    * `mood name, piece:, section:, layers: [layer: level]` — a musical situation
    * `parameter name, layer: layer, from:, to:` — a number from 0 to 1 that rules set
      with `set_music`, driving a layer's level between two values; or `cutoff: layer`,
      that layer's low-pass cutoff in hertz
    * `transition from, to, options` — `from` a mood or `:any`. `:at` when the change
      happens (`:now`, `:next_beat`, `:next_bar`, `{:bars, n}`, `:section_end`,
      `{:marker, name}`; default `:next_bar`); `:enter` where the new mood begins
      (`:start`, `:same_position`, or `{:marker, name}`; default `:start`); `:fade`
      seconds of cross-fade (default `0.5`); `:through` a section played once between
    * `stinger name, piece:, section:, at:, duck_db:, moods: [mood: section]` — a short
      phrase played over the music, at the next beat or bar, the music ducked under it,
      with a section of its own for some moods
    * `screen screen, mood` — the mood for the title, the pause and the summary
    * `snapshot name, bus: [level: level, cutoff: hz], ...` — bus levels and low-pass
      cutoffs (`Cauldron.Audio.Buses`) in force in a scene that names it
      (`Cauldron.Scene`'s `snapshot`) or in a mood that names it (`snapshot:`); the
      scene's wins. The buses are `:music`, `:effects`, `:voice` and `:ambience`
  """

  alias Cauldron.Audio.{Buses, Clock}
  alias Cauldron.Project.Declare

  defmacro __using__(_opts) do
    quote do
      import Cauldron.Soundtrack,
        only: [piece: 2, mood: 2, parameter: 2, transition: 3, stinger: 2, screen: 2, snapshot: 2]

      Module.register_attribute(__MODULE__, :cauldron_snapshots, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_pieces, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_moods, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_parameters, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_transitions, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_stingers, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_screens, accumulate: true)
      @before_compile Cauldron.Soundtrack
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __cauldron__(:role), do: :soundtrack
      def __cauldron__(:pieces), do: Map.new(@cauldron_pieces)
      def __cauldron__(:moods), do: Map.new(@cauldron_moods)

      def __cauldron__(:parameters),
        do: @cauldron_parameters |> Enum.reverse() |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

      def __cauldron__(:transitions), do: Enum.reverse(@cauldron_transitions)
      def __cauldron__(:stingers), do: Map.new(@cauldron_stingers)
      def __cauldron__(:screens), do: Map.new(@cauldron_screens)
      def __cauldron__(:snapshots), do: Map.new(@cauldron_snapshots)
    end
  end

  @doc "A piece: a song module or a baked bundle."
  defmacro piece(name, opts) do
    quote do: @cauldron_pieces({unquote(name), Map.new(unquote(opts))})
  end

  @doc "A mood."
  defmacro mood(name, opts) do
    quote do
      @cauldron_moods {unquote(name),
                       %{
                         piece: Keyword.fetch!(unquote(opts), :piece),
                         section: Keyword.fetch!(unquote(opts), :section),
                         layers: Map.new(Keyword.get(unquote(opts), :layers, [])),
                         snapshot: Keyword.get(unquote(opts), :snapshot)
                       }}
    end
  end

  @doc "A parameter driving a layer's level or a layer's cutoff."
  defmacro parameter(name, opts) do
    quote do
      @cauldron_parameters {unquote(name),
                            %{
                              layer: Keyword.get(unquote(opts), :layer),
                              cutoff: Keyword.get(unquote(opts), :cutoff),
                              from: Keyword.fetch!(unquote(opts), :from) / 1,
                              to: Keyword.fetch!(unquote(opts), :to) / 1
                            }}
    end
  end

  @doc "How the music goes from one mood to another."
  defmacro transition(from, to, opts) do
    quote do
      @cauldron_transitions %{
        from: unquote(from),
        to: unquote(to),
        at: Keyword.get(unquote(opts), :at, :next_bar),
        enter: Keyword.get(unquote(opts), :enter, :start),
        fade: Keyword.get(unquote(opts), :fade, 0.5) / 1,
        through: Keyword.get(unquote(opts), :through)
      }
    end
  end

  @doc "A stinger."
  defmacro stinger(name, opts) do
    quote do
      @cauldron_stingers {unquote(name),
                          %{
                            piece: Keyword.fetch!(unquote(opts), :piece),
                            section: Keyword.fetch!(unquote(opts), :section),
                            at: Keyword.get(unquote(opts), :at, :next_beat),
                            duck_db: Keyword.get(unquote(opts), :duck_db, -6.0) / 1,
                            moods: Map.new(Keyword.get(unquote(opts), :moods, []))
                          }}
    end
  end

  @doc "A snapshot a scene names: `snapshot :cellar, music: 0.4, cutoff: 1200.0`, the music's level and every layer's cutoff there."
  defmacro snapshot(name, opts) do
    line = __CALLER__.line

    quote do
      @cauldron_snapshots {unquote(name),
                           Cauldron.Soundtrack.__snapshot__(
                             unquote(opts),
                             {__ENV__.file, unquote(line)}
                           )}
    end
  end

  @doc false
  def __snapshot__(opts, at) do
    for {bus, settings} <- opts, into: %{} do
      Declare.check!(
        bus in Buses.buses(),
        at,
        "a snapshot names buses, :music, :effects, :voice or :ambience, got #{inspect(bus)}"
      )

      Declare.check!(
        Keyword.keyword?(settings),
        at,
        "a snapshot's bus takes [level: level, cutoff: hz], got #{inspect(settings)}"
      )

      {bus, Map.new(settings)}
    end
  end

  @doc "The mood for a screen outside play."
  defmacro screen(screen, mood),
    do: quote(do: @cauldron_screens({unquote(screen), unquote(mood)}))

  @doc "The transition from `from` to `to`: the pair's own, else one from `:any`, else at the next bar."
  @spec rule_for(module(), atom() | nil, atom()) :: map()
  def rule_for(soundtrack, from, to) do
    transitions = soundtrack.__cauldron__(:transitions)

    Enum.find(transitions, &(&1.from == from and &1.to == to)) ||
      Enum.find(transitions, &(&1.from == :any and &1.to == to)) ||
      %{from: from, to: to, at: :next_bar, enter: :start, fade: 0.5, through: nil}
  end

  @doc "The clock of piece `name`: from its song's tempo, meter, sections and markers, or its bundle's `bpm:` and `meter:`."
  @spec clock(module(), atom()) :: Cauldron.Audio.Clock.t()
  def clock(soundtrack, name) do
    case Map.fetch!(soundtrack.__cauldron__(:pieces), name) do
      %{song: song} -> Cauldron.Song.clock(song)
      %{bpm: bpm} = piece -> Clock.new(bpm: bpm, meter: Map.get(piece, :meter, 4))
    end
  end
end
