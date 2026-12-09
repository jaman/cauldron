defmodule Cauldron.Audio.Music do
  @moduledoc """
  Music in sections and layers, switched on bar boundaries and mixed per listener.

  A game declares a piece — its tempo, its layer names, and for each section what every
  layer plays — and then cues it from its own state. The names are the game's; nothing
  here knows what a section or a layer is for.

      Cauldron.Audio.Music.piece(audio, "orbit", %{
        bpm: 112,
        beats_per_bar: 4,
        layers: [:drums, :bass, :pad],
        sections: %{
          calm: %{drums: calm_drums, bass: calm_bass, pad: pad},
          tense: %{drums: tense_drums, bass: tense_bass, pad: pad}
        },
        fingerprint: "3"
      })

      Cauldron.Audio.Music.cue(audio, %{piece: "orbit", section: :tense, layers: %{drums: 1.0, bass: 1.0, pad: 0.4}})

  What a layer plays is either performed live or rendered once:

    * a Strudel chain as a string — `~s|s("bd*4").bank("RolandTR909")|` — is performed
      live on the listener's stage. A section's chains play as one `stack`, each layer's
      level applied to its chain as its `velocity` — multiplying whatever `gain` the
      chain sets, never replacing it — and the music level to the whole, sounding notes
      included, at the piece's `bpm / beats_per_bar / 60` cycles per second. Nothing is rendered ahead, so a cue takes effect at once:
      a new section at the next cycle line, new gains on the next block. Every layer of
      a section must be a chain for the section to play this way
    * a `Cauldron.Audio.Score`, a zero-arity function returning PCM, PCM already at the
      stage's rate and channels as `{:pcm, binary}`, or a recording at any rate and channels
      as `{:pcm, binary, rate, channels}` (resampled to the stage's) is rendered once,
      two stems at a time in tasks, and kept in the game's
      music directory under
      `piece/section/layer` and a fingerprint of the piece's own, what was written, the
      tempo, the rate and channels — so a changed layer is rendered again. A cue moves its section to the front of
      what is still to render and takes effect when the section is ready — at the next
      bar boundary of the playing section, with a cross-fade; new gains at once

  A piece whose audio is already rendered — a song bundle, loaded by
  `TuningFork.Song.to_piece/2` — sets `render: :ready`: every layer is taken as it stands,
  nothing is rendered and nothing is kept, and a cue takes effect at once. A bundle baked at
  another rate or channel count is resampled the longer way, once.

  A piece of long recordings — whole tracks rather than loops — sets `render: :on_cue`:
  then a section is rendered only when it is first cued, and once another section of the
  piece plays, the one before leaves memory (its render stays in the cache, so cueing it
  again reads it back).

  The music level from `Cauldron.Audio.levels/3` scales either.

  A director made static (`Cauldron.Audio` started with `static_music: true`) plays
  the first section it is cued and no other: the section's chains are rendered once,
  as one pattern, over the piece's `:loop` cycles (default 8) — whatever still sounds at
  the end folded back over the start, so it loops with no break — kept
  in the music directory under `piece/section/static` and the fingerprint, and looped as a
  bed. Every later cue is ignored until `stop/1`. Rendering costs once a section and
  rate on a node; playing it back costs a copy a chunk.
  """

  alias TuningFork.{Cache, Stage}
  alias TuningFork.Pattern.Player

  @type renderable ::
          String.t()
          | TuningFork.Score.t()
          | (-> binary())
          | {:pcm, binary()}
          | {:pcm, binary(), pos_integer(), pos_integer()}
  @type spec :: %{
          required(:bpm) => number(),
          required(:beats_per_bar) => pos_integer(),
          required(:layers) => [atom()],
          required(:sections) => %{atom() => %{atom() => renderable()}},
          optional(:fingerprint) => String.t(),
          optional(:render) => :ahead | :on_cue | :ready
        }
  @type stinger :: %{
          required(:name) => term(),
          required(:piece) => String.t(),
          required(:section) => term(),
          required(:at) => number(),
          optional(:duck_db) => number()
        }
  @type cue :: %{
          required(:piece) => String.t(),
          required(:section) => atom(),
          optional(:layers) => %{atom() => number()},
          optional(:at) => :now | :next_bar,
          optional(:fade) => number(),
          optional(:from) => number(),
          optional(:change) => term(),
          optional(:cutoffs) => %{term() => number()},
          optional(:scale) => number(),
          optional(:stingers) => [stinger()],
          optional(:time) => number()
        }
  @type t :: %{
          pieces: map(),
          rendered: map(),
          wanted: cue() | nil,
          playing: {String.t(), atom()} | nil
        }

  @fade_ms 250
  @prefetch_cycles 64

  @doc """
  Fetch every recording and soundfont `pieces` play, in the background, so that their
  first bars are not synthesized while the files arrive. Walks the first 64
  cycles of every chain; a chain that does not read is skipped. Returns at once.
  """
  @spec prefetch([{String.t(), spec()}]) :: :ok
  def prefetch(pieces) when is_list(pieces) do
    chains =
      for {_name, spec} <- pieces,
          {_section, layers} <- spec.sections,
          {_layer, chain} <- layers,
          do: chain

    Task.start(fn -> Enum.each(chains, &prefetch_chain/1) end)
    :ok
  end

  defp prefetch_chain(chain) do
    case TuningFork.Strudel.pattern(chain) do
      {:ok, pattern} ->
        TuningFork.Strudel.defaults(wait: true)

        pattern
        |> TuningFork.Pattern.query({0, @prefetch_cycles})
        |> Enum.map(& &1.value)
        |> TuningFork.Kit.prefetch()

      {:error, _unreadable} ->
        :ok
    end
  end

  @doc "Declare a piece and start rendering every section of it."
  @spec piece(Cauldron.Audio.instance(), String.t(), spec()) :: :ok
  def piece(audio \\ Cauldron.Audio, name, spec) when is_binary(name) and is_map(spec) do
    call(audio, {:piece, name, spec})
  end

  @doc "Ask for a section of a piece with the given layer gains; see the module rules."
  @spec cue(Cauldron.Audio.instance(), cue()) :: :ok
  def cue(audio \\ Cauldron.Audio, %{piece: _, section: _} = cue), do: call(audio, {:cue, cue})

  @doc "Stop the music."
  @spec stop(Cauldron.Audio.instance()) :: :ok
  def stop(audio \\ Cauldron.Audio), do: call(audio, :stop)

  @doc """
  Declare the piece a song bundle describes, with its audio taken as it is.

      {:ok, song} = TuningFork.Song.read("priv/music/night")
      Cauldron.Audio.Music.from_song(audio, song, "priv/music/night")

  The same as `piece/3` with `TuningFork.Song.to_piece/2`'s spec, which is already
  rendered: nothing is rendered again and nothing is kept. `{:error, reason}` when a file
  the manifest names cannot be read.
  """
  @spec from_song(Cauldron.Audio.instance(), TuningFork.Song.t(), Path.t()) ::
          :ok | {:error, term()}
  def from_song(audio, song, dir) do
    case TuningFork.Song.to_piece(song, dir) do
      {:ok, spec} -> piece(audio, song.id, spec)
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "The piece and section playing, as `{piece, section}`, or `nil`."
  @spec current(Cauldron.Audio.instance()) :: {String.t(), atom()} | nil
  def current(audio \\ Cauldron.Audio), do: call(audio, :current)

  defp call(audio, request) do
    case GenServer.whereis(audio) do
      nil -> if request == :current, do: nil, else: :ok
      pid -> GenServer.call(pid, {:music, request})
    end
  end

  @workers 2

  @loop_cycles 8

  @doc false
  def new(opts \\ []),
    do: %{
      pieces: %{},
      rendered: %{},
      wanted: nil,
      playing: nil,
      queue: [],
      requested: MapSet.new(),
      rendering: 0,
      live: false,
      static: Keyword.get(opts, :static, false),
      change: nil,
      duck: 1.0,
      duck_token: nil,
      seen: MapSet.new(),
      filtered: %{},
      filtering: MapSet.new(),
      cap: nil
    }

  @doc false
  def handle({:piece, name, spec}, director, owner, state) do
    director = %{director | pieces: Map.put(director.pieces, name, spec)}

    director =
      cond do
        ready?(spec) ->
          ready(director, name, spec, state)

        on_cue?(spec) ->
          director

        true ->
          %{director | queue: director.queue ++ stems(name, spec, Map.keys(spec.sections))}
      end

    {:ok, director |> prioritize() |> start_renders(owner, state)}
  end

  def handle({:cue, _cue}, %{static: true, playing: playing} = director, _owner, _state)
      when playing != nil,
      do: {:ok, director}

  def handle({:cue, cue}, %{static: true} = director, owner, state) do
    director = %{director | wanted: cue}

    case Map.fetch(director.rendered, {cue.piece, cue.section}) do
      {:ok, %{static: _}} -> {:ok, apply_cue(director, state)}
      _not_yet -> {:ok, render_static(director, cue, owner, state)}
    end
  end

  def handle({:cue, cue}, director, owner, state) do
    director =
      %{director | wanted: cue} |> request(cue) |> prioritize() |> start_renders(owner, state)

    director = director |> filter_wanted(owner, state) |> apply_cue(state)
    {:ok, stingers(director, cue, owner, state)}
  end

  def handle({:cap, hz}, director, owner, state) do
    director = %{director | cap: hz} |> filter_wanted(owner, state) |> apply_cue(state)
    {:ok, director}
  end

  def handle({:level, _music}, %{live: false} = director, _owner, _state), do: {:ok, director}

  def handle({:level, music}, director, _owner, state) do
    if state.stage, do: Stage.pattern_gain(state.stage, music)
    {:ok, director}
  end

  def handle(:stop, director, _owner, state) do
    if state.stage do
      Stage.clear_bed(state.stage)
      if director.live, do: Stage.stop_pattern(state.stage)
    end

    {:ok, %{director | wanted: nil, playing: nil, live: false}}
  end

  def handle(:current, director, _owner, _state), do: {director.playing, director}

  @doc false
  def handle_info({:unduck, token}, %{duck_token: token} = director, _owner, state) do
    director = %{director | duck: 1.0, duck_token: nil}
    regain(director, state)
    director
  end

  def handle_info({:unduck, _old}, director, _owner, _state), do: director

  def handle_info({:filtered, key, layer, hz, pcm}, director, _owner, state) do
    director = %{
      director
      | filtered: Map.put(director.filtered, {key, layer, hz}, pcm),
        filtering: MapSet.delete(director.filtering, {key, layer, hz})
    }

    if director.playing == key and wanted_cutoff(director, layer) == hz and state.stage,
      do:
        Stage.layers(state.stage, %{layer => pcm},
          keep: true,
          gains: %{layer => gain_of(director, layer)}
        )

    director
  end

  def handle_info({:stem, piece, section, layer, pcm}, director, owner, state) do
    key = {piece, section}
    stems = director.rendered |> Map.get(key, %{}) |> Map.put(layer, pcm)

    %{
      director
      | rendered: Map.put(director.rendered, key, stems),
        rendering: director.rendering - 1
    }
    |> start_renders(owner, state)
    |> apply_cue(state)
  end

  defp ready?(spec), do: Map.get(spec, :render) == :ready

  # The audio is already rendered, so it is taken as it stands rather than queued, rendered
  # again and kept beside the copy the bundle already has. A bundle at another rate or
  # channel count goes the slower way, through the cache, once.
  defp ready(director, name, spec, state) do
    if fits?(spec, state) do
      rendered =
        Map.new(spec.sections, fn {section, layers} ->
          {{name, section},
           Map.new(layers, fn {layer, renderable} ->
             {layer, to_pcm(renderable, state.rate, state.channels)}
           end)}
        end)

      %{director | rendered: Map.merge(director.rendered, rendered)}
    else
      %{director | queue: director.queue ++ stems(name, spec, Map.keys(spec.sections))}
    end
  end

  defp fits?(spec, state) do
    spec.sections
    |> Enum.flat_map(fn {_section, layers} -> Map.values(layers) end)
    |> Enum.all?(&at_rate?(&1, state))
  end

  defp at_rate?({:pcm, _pcm}, _state), do: true

  defp at_rate?({:pcm, _pcm, rate, channels}, state),
    do: rate == state.rate and channels == state.channels

  defp at_rate?(_other, _state), do: false

  defp stems(name, spec, sections) do
    for section <- sections,
        layers = Map.fetch!(spec.sections, section),
        not live?(layers),
        {layer, renderable} <- layers,
        do: {name, section, layer, renderable, spec}
  end

  defp on_cue?(spec), do: Map.get(spec, :render, :ahead) == :on_cue

  defp request(director, %{piece: piece, section: section}) do
    key = {piece, section}

    with {:ok, spec} <- Map.fetch(director.pieces, piece),
         true <- on_cue?(spec) and is_map_key(spec.sections, section),
         false <- MapSet.member?(director.requested, key) do
      %{
        director
        | queue: director.queue ++ stems(piece, spec, [section]),
          requested: MapSet.put(director.requested, key)
      }
    else
      _ahead_or_requested -> director
    end
  end

  defp forget_others(director, {piece, _section} = key) do
    case Map.fetch(director.pieces, piece) do
      {:ok, spec} -> if on_cue?(spec), do: drop_others(director, key), else: director
      :error -> director
    end
  end

  defp drop_others(director, {piece, _section} = key) do
    others = for {{^piece, _} = other, _stems} <- director.rendered, other != key, do: other

    %{
      director
      | rendered: Map.drop(director.rendered, others),
        requested: Enum.reduce(others, director.requested, &MapSet.delete(&2, &1))
    }
  end

  defp prioritize(%{wanted: nil} = director), do: director

  defp prioritize(%{wanted: %{piece: piece, section: section}, queue: queue} = director) do
    {first, rest} = Enum.split_with(queue, fn {p, s, _, _, _} -> p == piece and s == section end)
    %{director | queue: first ++ rest}
  end

  defp start_renders(%{queue: []} = director, _owner, _state), do: director

  defp start_renders(%{rendering: busy} = director, _owner, _state) when busy >= @workers,
    do: director

  defp start_renders(
         %{queue: [{piece, section, layer, renderable, spec} | rest]} = director,
         owner,
         state
       ) do
    render(owner, piece, section, layer, renderable, spec, state)
    start_renders(%{director | queue: rest, rendering: director.rendering + 1}, owner, state)
  end

  defp render(owner, piece, section, layer, renderable, spec, state) do
    key = "#{piece}/#{section}/#{layer}"
    {rate, channels} = {state.rate, state.channels}
    fingerprint = fingerprint(spec, renderable, rate, channels)

    Task.start(fn ->
      pcm =
        Cache.fetch(key, fingerprint, fn -> to_pcm(renderable, rate, channels) end,
          dir: state.music_dir
        )

      send(owner, {:music, {:stem, piece, section, layer, pcm}})
    end)
  end

  defp render_static(%{rendering: busy} = director, _cue, _owner, _state) when busy > 0,
    do: director

  defp render_static(director, cue, owner, state) do
    with {:ok, spec} <- Map.fetch(director.pieces, cue.piece),
         {:ok, layers} <- Map.fetch(spec.sections, cue.section),
         true <- live?(layers) do
      {rate, channels} = {state.rate, state.channels}

      dir = state.music_dir

      Task.start(fn ->
        pcm = render_static(cue.piece, spec, cue.section, rate, channels, dir: dir)
        send(owner, {:music, {:stem, cue.piece, cue.section, :static, pcm}})
      end)

      %{director | rendering: 1}
    else
      _not_chains -> director
    end
  end

  @doc """
  The section of `spec` a static director loops for `piece`, as PCM at `rate` and
  `channels`: rendered now and kept if it was not before, read back if it was, in
  `:dir` (default `Cauldron.Audio.cache_dir/0`; a game's is
  `Cauldron.Client.Game.music_dir/1`). A server that will play static music calls
  this for its pieces as it starts, so the first listener does not wait for the
  rendering.
  """
  @spec render_static(String.t(), spec(), atom(), pos_integer(), 1 | 2, keyword()) :: binary()
  def render_static(piece, spec, section, rate, channels, opts \\ []) do
    cue = %{piece: piece, section: section, layers: %{}}
    key = "#{piece}/#{section}/static"
    cycles = Map.get(spec, :loop, @loop_cycles)
    cps = spec.bpm / spec.beats_per_bar / 60
    pattern = live_pattern(%{pieces: %{piece => spec}}, cue)

    Cache.fetch(
      key,
      fingerprint(spec, Map.fetch!(spec.sections, section), rate, channels),
      fn ->
        Player.render(pattern, rate,
          cycles: cycles,
          cps: cps,
          channels: channels
        )
      end,
      dir: Keyword.get(opts, :dir, Cache.dir())
    )
  end

  defp fingerprint(spec, written, rate, channels),
    do:
      "#{Map.get(spec, :fingerprint, "0")}-#{:erlang.phash2({written, spec.bpm, spec.beats_per_bar, Map.get(spec, :loop)})}-#{rate}x#{channels}"

  defp to_pcm(%TuningFork.Score{} = score, rate, channels),
    do: TuningFork.Score.render(score, rate, channels: channels)

  defp to_pcm(render, _rate, _channels) when is_function(render, 0), do: render.()
  defp to_pcm({:pcm, pcm}, _rate, _channels) when is_binary(pcm), do: pcm

  defp to_pcm({:pcm, pcm, from_rate, from_channels}, rate, channels) when is_binary(pcm),
    do: TuningFork.Mixer.fit(pcm, from_rate, from_channels, rate, channels)

  defp apply_cue(%{wanted: nil} = director, _state), do: director
  defp apply_cue(director, %{stage: nil}), do: director

  defp apply_cue(%{static: true, wanted: cue} = director, state) do
    key = {cue.piece, cue.section}

    case Map.get(director.rendered, key) do
      %{static: _} = stems ->
        play(director, key, stems, state)

      _not_ready ->
        director
    end
  end

  defp apply_cue(%{wanted: cue} = director, state) do
    key = {cue.piece, cue.section}

    with {:ok, spec} <- Map.fetch(director.pieces, cue.piece),
         {:ok, wanted} <- Map.fetch(spec.sections, cue.section) do
      if live?(wanted),
        do: perform(director, spec, key, cue, state),
        else: play_rendered(director, key, wanted, state)
    else
      _unknown -> director
    end
  end

  defp play_rendered(director, key, wanted, state) do
    case Map.get(director.rendered, key) do
      stems when is_map(stems) and map_size(stems) == map_size(wanted) ->
        play(director, key, stems, state)

      _not_ready ->
        director
    end
  end

  defp live?(layers),
    do: layers != %{} and Enum.all?(layers, fn {_layer, what} -> is_binary(what) end)

  defp perform(%{playing: key} = director, _spec, key, cue, state) do
    Stage.update_pattern(state.stage, live_pattern(director, cue), at: :now)
    director
  end

  defp perform(director, spec, key, cue, state) do
    pattern = live_pattern(director, cue)
    cps = spec.bpm / spec.beats_per_bar / 60

    if director.live and director.playing != nil do
      Stage.pattern_cps(state.stage, cps)
      Stage.update_pattern(state.stage, pattern, at: :cycle)
    else
      Stage.clear_bed(state.stage)
      Stage.pattern_gain(state.stage, state.music)
      Stage.start_pattern(state.stage, pattern, cps: cps, parallel: state.parallel)
    end

    %{director | playing: key, live: true}
  end

  defp live_pattern(director, cue) do
    spec = Map.fetch!(director.pieces, cue.piece)
    layers = Map.fetch!(spec.sections, cue.section)
    gains = Map.get(cue, :layers, %{})

    chains =
      for {layer, chain} <- layers do
        gain = Map.get(gains, layer, 1.0)
        "(" <> chain <> ").velocity(" <> Float.to_string(gain / 1) <> ")"
      end

    {:ok, pattern} = TuningFork.Strudel.pattern("stack(" <> Enum.join(chains, ",\n") <> ")")
    pattern
  end

  defp play(%{playing: key, wanted: cue} = director, key, stems, state) do
    if Map.has_key?(cue, :change) and cue.change != director.change,
      do: start(director, key, stems, cue, state),
      else: regain(director, state)

    if Map.has_key?(cue, :change), do: %{director | change: cue.change}, else: director
  end

  defp play(%{wanted: cue} = director, key, stems, state) do
    if director.live, do: Stage.stop_pattern(state.stage)
    start(director, key, stems, cue, state)
    forget_others(%{director | playing: key, live: false, change: Map.get(cue, :change)}, key)
  end

  defp start(director, key, stems, cue, state) do
    stems = stems |> with_filters(director, key) |> from(Map.get(cue, :from), state)
    fade_ms = cue |> Map.get(:fade, @fade_ms / 1000) |> Kernel.*(1000) |> round()

    opts =
      [gains: layer_gains(director, cue), fade_ms: fade_ms, from_start: Map.has_key?(cue, :from)] ++
        if(Map.get(cue, :at) == :now, do: [], else: bar_opt(director, state.rate))

    Stage.layers(state.stage, stems, opts)
  end

  defp regain(%{wanted: nil}, _state), do: :ok
  defp regain(_director, %{stage: nil}), do: :ok

  defp regain(director, state),
    do: Stage.layer_gains(state.stage, layer_gains(director, director.wanted))

  defp layer_gains(%{static: true}, _cue), do: %{}
  defp layer_gains(director, cue), do: gains(director, cue)

  defp gains(director, cue) do
    scale = Map.get(cue, :scale, 1.0) * director.duck
    cue |> Map.get(:layers, %{}) |> Map.new(fn {layer, gain} -> {layer, gain * scale} end)
  end

  defp gain_of(director, layer),
    do: director |> gains(director.wanted) |> Map.get(layer, director.duck)

  defp from(stems, nil, _state), do: stems

  defp from(stems, seconds, state) do
    frame = state.channels * 2

    Map.new(stems, fn {layer, pcm} ->
      size = byte_size(pcm)
      offset = if size == 0, do: 0, else: rem(round(seconds * state.rate) * frame, size)
      {layer, binary_part(pcm, offset, size - offset) <> binary_part(pcm, 0, offset)}
    end)
  end

  defp with_filters(stems, director, key) do
    Map.new(stems, fn {layer, pcm} ->
      case wanted_cutoff(director, layer) do
        nil -> {layer, pcm}
        hz -> {layer, Map.get(director.filtered, {key, layer, hz}, pcm)}
      end
    end)
  end

  defp wanted_cutoff(%{wanted: nil}, _layer), do: nil

  defp wanted_cutoff(%{wanted: cue, cap: cap}, layer) do
    case Enum.reject([cue |> Map.get(:cutoffs, %{}) |> Map.get(layer), cap], &is_nil/1) do
      [] -> nil
      cutoffs -> cutoffs |> Enum.min() |> step()
    end
  end

  defp step(hz) do
    places = hz |> :math.log10() |> floor()
    unit = :math.pow(10, places - 1)
    round(Float.round(hz / unit) * unit)
  end

  defp filter_wanted(%{wanted: %{} = cue} = director, owner, state) do
    key = {cue.piece, cue.section}

    case Map.get(director.rendered, key) do
      stems when is_map(stems) ->
        Enum.reduce(stems, director, &filter_stem(&2, key, &1, owner, state))

      _not_ready ->
        director
    end
  end

  defp filter_wanted(director, _owner, _state), do: director

  defp filter_stem(director, key, {layer, pcm}, owner, state) do
    hz = wanted_cutoff(director, layer)
    job = {key, layer, hz}

    if hz == nil or Map.has_key?(director.filtered, job) or
         MapSet.member?(director.filtering, job) do
      director
    else
      {rate, channels} = {state.rate, state.channels}

      Task.start(fn ->
        send(owner, {:music, {:filtered, key, layer, hz, lowpass(pcm, hz, rate, channels)}})
      end)

      %{director | filtering: MapSet.put(director.filtering, job)}
    end
  end

  @doc false
  @spec lowpass(binary(), number(), pos_integer(), 1 | 2) :: binary()
  def lowpass(pcm, hz, rate, channels) do
    filter = TuningFork.Filter.new(hz: hz, q: 0.8, poles: 2)
    states = List.duplicate(TuningFork.Filter.start(filter), channels)

    {out, _states} =
      for <<sample::signed-little-16 <- pcm>>, reduce: {[], {states, 0}} do
        {acc, {[state | rest], index}} ->
          {value, state} = TuningFork.Filter.step(filter, sample / 32_768, state, 0.0, rate)
          clipped = value |> max(-1.0) |> min(1.0) |> Kernel.*(32_767) |> round()
          {[<<clipped::signed-little-16>> | acc], {rest ++ [state], index + 1}}
      end

    out |> Enum.reverse() |> IO.iodata_to_binary()
  end

  defp stingers(director, cue, owner, state) do
    due =
      for stinger <- Map.get(cue, :stingers, []),
          not MapSet.member?(director.seen, {stinger.name, stinger.at}),
          stinger.at <= Map.get(cue, :time, stinger.at),
          do: stinger

    Enum.reduce(due, director, &sting(&2, &1, owner, state))
  end

  defp sting(director, stinger, owner, state) do
    director = %{director | seen: MapSet.put(director.seen, {stinger.name, stinger.at})}

    case Map.get(director.rendered, {stinger.piece, stinger.section}) do
      stems when is_map(stems) and map_size(stems) > 0 and state.stage != nil ->
        mixed = stems |> Map.values() |> TuningFork.Mixer.mix()
        Stage.play_pcm(state.stage, mixed)
        token = make_ref()
        length_ms = div(byte_size(mixed) * 1000, state.rate * state.channels * 2)
        Process.send_after(owner, {:music, {:unduck, token}}, length_ms)

        director = %{
          director
          | duck: :math.pow(10, Map.get(stinger, :duck_db, -6.0) / 20),
            duck_token: token
        }

        regain(director, state)
        director

      _not_ready ->
        director
    end
  end

  defp bar_opt(%{playing: nil}, _rate), do: []

  defp bar_opt(%{playing: {piece, _section}, pieces: pieces}, rate) do
    case Map.fetch(pieces, piece) do
      {:ok, playing_spec} -> [at: {:bar, bar_frames(playing_spec, rate)}]
      :error -> []
    end
  end

  defp bar_frames(spec, rate), do: max(1, round(rate * 60 / spec.bpm * spec.beats_per_bar))
end
