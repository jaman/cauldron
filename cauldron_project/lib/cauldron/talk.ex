defmodule Cauldron.Talk do
  @moduledoc """
  A conversation: lines, choices with conditions, and effects, compiled to functions.

      defmodule Emberwick.Mill.Talk do
        use Cauldron.Talk

        line :greet, speaker: Emberwick.Oda, text: "Keeper! My wheel is stuck fast.", next: :ask
        choice :ask do
          option "I'll clear it.", go: :thanks
          option "I have oak to fetch.", when: game.wheel_free, go: :oak
          option "Not now.", go: :later
        end

        line :thanks, speaker: Emberwick.Oda, text: "Bless you. There's a branch in the race."
        line :oak, speaker: Emberwick.Oda, text: "Take what you can carry.", then: set_game(oak: 3)
        line :later, speaker: Emberwick.Oda, text: "Don't be long."
      end

  A conversation starts at its first line (`converse Emberwick.Mill.Talk`) or a named one.
  A line shows its speaker (a kind: the first live thing of it) and its text until the
  dialogue key is pressed; then its `then:` lines run and it goes to `next:`, or to the
  choice of the same name, or ends. A choice shows the options whose `when:` holds;
  the player moves between them with the dialogue's up and down keys and picks with the
  dialogue key, and the conversation goes to that option's `go:` (`nil` ends it).

  Text and conditions are expressions run when the line shows, so `gettext/1` gives the
  player's language. Conditions and effects are palette entries (`Cauldron.Rules.Values`,
  `Cauldron.Rules.Actions`, and `palettes:`).
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Rules.{Build, Compiler}

  defmacro __using__(opts) do
    quote do
      import Cauldron.Talk, only: [line: 2, choice: 2, option: 2]
      Module.register_attribute(__MODULE__, :palette, [])
      Module.register_attribute(__MODULE__, :cauldron_palette, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_lines, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_choices, accumulate: true)
      @on_definition Cauldron.Rules.Palette
      @cauldron_options unquote(opts)
      @cauldron_options_found nil
      @before_compile Cauldron.Talk
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    opts = Module.get_attribute(env.module, :cauldron_options)
    lines = env.module |> Module.get_attribute(:cauldron_lines) |> Enum.reverse()
    choices = env.module |> Module.get_attribute(:cauldron_choices) |> Enum.reverse()
    Declare.check!(lines != [], env, "a conversation has at least one line")
    palette = Build.palette(env, Keyword.get(opts, :palettes, []))
    ctx = Compiler.context(env, palette)

    {lines, {bodies, ctx}} =
      Enum.map_reduce(lines, {[], ctx}, fn {name, line_opts, at_line}, {bodies, ctx} ->
        ctx = %{ctx | env: %{ctx.env | line: at_line}}

        text =
          Keyword.get(line_opts, :text) ||
            Declare.fail!({env.file, at_line}, "line #{inspect(name)} needs text:")

        {text_index, ctx} = Compiler.value(text, ctx)
        {then, bodies, ctx} = effect(Keyword.get(line_opts, :then), bodies, ctx)

        line = %{
          name: name,
          speaker: Declare.module(Keyword.get(line_opts, :speaker), env),
          pose: Keyword.get(line_opts, :pose),
          text: text_index,
          then: then,
          next: Keyword.get(line_opts, :next)
        }

        {line, {bodies, ctx}}
      end)

    {choices, ctx} =
      Enum.map_reduce(choices, ctx, fn {name, options}, ctx ->
        {compiled, ctx} = Enum.map_reduce(options, ctx, &choice_option/2)
        {{name, compiled}, ctx}
      end)

    quote do
      @doc false
      def __cauldron__(:role), do: :talk
      def __cauldron__(:first), do: unquote(hd(lines).name)
      def __cauldron__(:lines), do: unquote(Macro.escape(Map.new(lines, &{&1.name, &1})))
      def __cauldron__(:choices), do: unquote(Macro.escape(Map.new(choices)))
      def __cauldron__(:rules), do: []

      unquote(Build.defs(Enum.reverse(bodies), ctx))
    end
  end

  @doc "A line of the conversation."
  defmacro line(name, opts) do
    line = __CALLER__.line
    quote(do: @cauldron_lines({unquote(name), unquote(Macro.escape(opts)), unquote(line)}))
  end

  @doc "A choice of options, shown after the line of the same name or gone to by name."
  defmacro choice(name, do: block) do
    quote do
      @cauldron_options_found []
      unquote(block)
      @cauldron_choices {unquote(name), Enum.reverse(@cauldron_options_found)}
      @cauldron_options_found nil
    end
  end

  @doc "An option of the choice around it."
  defmacro option(text, opts) do
    quote(
      do:
        @cauldron_options_found([
          {unquote(Macro.escape(text)), unquote(Macro.escape(opts))} | @cauldron_options_found
        ])
    )
  end

  defp choice_option({text, opts}, ctx) do
    {text_index, ctx} = Compiler.value(text, ctx)

    {condition, ctx} =
      case Keyword.fetch(opts, :when) do
        {:ok, condition} -> Compiler.value(condition, ctx)
        :error -> {nil, ctx}
      end

    {%{text: text_index, when: condition, go: Keyword.get(opts, :go)}, ctx}
  end

  defp effect(nil, bodies, ctx), do: {nil, bodies, ctx}

  defp effect(lines, bodies, ctx) do
    index = length(bodies)
    ctx = %{ctx | things: MapSet.new(), bound: MapSet.new()}
    {body, ctx} = Compiler.body(Compiler.block_lines(lines), [], ctx)
    {index, [{index, body} | bodies], ctx}
  end
end
