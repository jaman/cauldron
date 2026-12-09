defmodule Cauldron.Sounds do
  @moduledoc """
  A project's sound effects: each `sound` an event, each line in it a variant, one
  picked per play. It compiles to a `Cauldron.SFX` bank (`bank/1`).

      defmodule Emberwick.Sounds do
        use Cauldron.Sounds, dir: "priv/sounds"

        sound :crackle, gain: 0.7 do
          noise decay: 0.09, cutoff: 0.6, gain: 0.5
          noise decay: 0.06, cutoff: 0.7, gain: 0.45
        end

        sound :step, gain: 0.4 do
          tone :triangle, freq: 140.0, decay: 0.04, sweep: 0.7, gain: 0.4
        end

        sound :roar, priority: 2 do
          layers do
            part 0, noise(decay: 0.6, cutoff: 0.35, gain: 0.6)
            part 20, tone(:saw, freq: 70.0, decay: 0.5, sweep: 0.6, gain: 0.4)
          end
        end
      end

  A variant is `tone shape, options` (`:sine`, `:square`, `:saw`, `:triangle`, with
  `Cauldron.SFX`'s `freq`, `decay`, `sweep`, `gain`, `cutoff`, `highpass`, `attack`,
  `sustain`, `hold`, `release`, `fm`, `fmh`, `fmattack`, `detune`, `pan`), `noise
  options`, `sample name` (one of `TuningFork.Kit`'s), `recording file` (a file in
  `:dir`), or `layers do part ms, variant end`. A sound takes `:gain`, `:pan`,
  `:space`, `:priority` and `:bus`, the audio bus it sounds on (`:effects`, the
  default, `:voice` or `:ambience`; `Cauldron.Audio.Buses`).

  `play_sound :crackle, at: ember` plays it placed in the world: `Cauldron.Audio` pans it
  and quiets it with distance from the listener.
  """

  alias Cauldron.Project.Declare

  defmacro __using__(opts) do
    quote do
      import Cauldron.Sounds,
        only: [
          sound: 2,
          sound: 3,
          tone: 1,
          tone: 2,
          noise: 1,
          sample: 1,
          recording: 1,
          layers: 1,
          part: 2
        ]

      Module.register_attribute(__MODULE__, :cauldron_sounds, accumulate: true)
      @cauldron_dir Keyword.get(unquote(opts), :dir, "priv/sounds")
      @cauldron_app Mix.Project.config()[:app]
      @cauldron_variants nil
      @cauldron_parts nil
      @before_compile Cauldron.Sounds
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __cauldron__(:role), do: :sounds
      def __cauldron__(:sounds), do: Enum.reverse(@cauldron_sounds)
      def __cauldron__(:dir), do: @cauldron_dir
      def __cauldron__(:app), do: @cauldron_app
    end
  end

  @doc "A sound event with its variants."
  defmacro sound(name, opts \\ [], do: block) do
    line = __CALLER__.line

    quote do
      unquote(Declare).check!(
        Keyword.get(unquote(opts), :bus, :effects) in [:effects, :voice, :ambience],
        {__ENV__.file, unquote(line)},
        "a sound's bus is :effects, :voice or :ambience"
      )

      @cauldron_variants []
      unquote(block)
      @cauldron_sounds {unquote(name), unquote(opts), Enum.reverse(@cauldron_variants)}
      @cauldron_variants nil
    end
  end

  @doc "A tone variant, or inside `layers` a tone recipe."
  defmacro tone(shape, opts \\ []),
    do: variant(quote(do: Cauldron.Sounds.recipe(:tone, unquote(shape), unquote(opts))))

  @doc "A noise variant."
  defmacro noise(opts), do: variant(quote(do: Cauldron.Sounds.recipe(:noise, nil, unquote(opts))))

  @doc "A variant playing one of `TuningFork.Kit`'s recordings."
  defmacro sample(name),
    do: variant(quote(do: %{kind: "sample", sound: to_string(unquote(name))}))

  @doc "A variant playing a file of the sounds directory."
  defmacro recording(file), do: variant(quote(do: %{kind: "sample", file: {:dir, unquote(file)}}))

  @doc "A variant of layers, each `part ms, recipe`."
  defmacro layers(do: block) do
    quote do
      outer = @cauldron_variants
      @cauldron_variants nil
      @cauldron_parts []
      unquote(block)
      @cauldron_variants [%{kind: "layers", parts: Enum.reverse(@cauldron_parts)} | outer]
      @cauldron_parts nil
    end
  end

  @doc "A part of the layers around it, `ms` after the sound starts."
  defmacro part(ms, recipe) do
    recipe =
      Macro.prewalk(recipe, fn
        {:tone, meta, args} ->
          {{:., meta, [Cauldron.Sounds, :recipe]}, meta, [:tone | pad(args)]}

        {:noise, meta, [opts]} ->
          {{:., meta, [Cauldron.Sounds, :recipe]}, meta, [:noise, nil, opts]}

        other ->
          other
      end)

    quote do: @cauldron_parts([%{at_ms: unquote(ms), recipe: unquote(recipe)} | @cauldron_parts])
  end

  @doc false
  def recipe(:tone, shape, opts),
    do: opts |> Map.new() |> Map.merge(%{kind: "tone", shape: to_string(shape)})

  def recipe(:noise, nil, opts), do: opts |> Map.new() |> Map.put(:kind, "noise")

  @doc "The sounds of a sounds module that sound on a bus other than `:effects`, by name."
  @spec buses(module()) :: %{atom() => :voice | :ambience}
  def buses(module) do
    for {name, opts, _variants} <- module.__cauldron__(:sounds),
        bus = Keyword.get(opts, :bus, :effects),
        bus != :effects,
        into: %{},
        do: {name, bus}
  end

  @doc "The `Cauldron.SFX` bank of a sounds module, its recordings read from the project's `priv/`."
  @spec bank(module()) :: Cauldron.SFX.t()
  def bank(module) do
    "priv/" <> under = module.__cauldron__(:dir)
    dir = Path.join(:code.priv_dir(module.__cauldron__(:app)), under)

    events =
      Map.new(module.__cauldron__(:sounds), fn {name, opts, variants} ->
        {Atom.to_string(name),
         %{
           gain: Keyword.get(opts, :gain, 1.0) / 1,
           pan: Keyword.get(opts, :pan, 0.0) / 1,
           space: Keyword.get(opts, :space, 0.0) / 1,
           priority: Keyword.get(opts, :priority, 1),
           variants: Enum.map(variants, &located(&1, dir))
         }}
      end)

    Cauldron.SFX.new(events: events)
  end

  defp variant(recipe) do
    quote do
      case @cauldron_variants do
        nil -> unquote(recipe)
        found -> @cauldron_variants [unquote(recipe) | found]
      end
    end
  end

  defp pad([shape]), do: [shape, []]
  defp pad(args), do: args

  defp located(%{file: {:dir, file}} = recipe, dir), do: %{recipe | file: Path.join(dir, file)}

  defp located(%{kind: "layers", parts: parts} = recipe, dir),
    do: %{recipe | parts: Enum.map(parts, &%{&1 | recipe: located(&1.recipe, dir)})}

  defp located(recipe, _dir), do: recipe
end
