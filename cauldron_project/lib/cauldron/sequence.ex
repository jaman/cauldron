defmodule Cauldron.Sequence do
  @moduledoc """
  A sequence: steps, some of which take time, for cutscenes and scripted moments.

      defmodule Emberwick.Dusk do
        use Cauldron.Sequence, holds_players: true

        step play_sound(:bell)
        step move(Emberwick.Marit, to: :inn_door, speed: 1.5)
        step say(Emberwick.Marit, "Shut your doors. The hearth is low tonight.")

        together do
          step play_motion(Emberwick.Sky)
          step set_mood(:dusk)
        end

        if game.warmth < 3 do
          step say(Emberwick.Oda, "It will not last the night.")
        end
      end

  ## Steps

  Each `step` is a palette action (`Cauldron.Rules.Actions`), run at once, or one that
  waits:

    * `wait(seconds)`, `wait_for(action)` (a player presses it), `wait_until(expression)`
    * `move(thing, to: point, speed: tiles_a_second)` — walks it there, waiting to arrive
    * `say(thing, text)` — shows the line until the dialogue key is pressed, or for
      `seconds:`
    * `play_animation(thing, animation)` — waits for the animation's end
    * `converse(talk)` — runs a conversation (`Cauldron.Talk`), waiting for its end
    * `play_motion(motion)` or `play_motion(motion, thing)` — waits for the motion's end

  A thing given as a kind is the first live thing of that kind; a sequence started on a
  thing calls it `self`. `together do ... end` starts its steps at once and waits for
  all of them. `if condition do ... else ... end` and `repeat count do ... end` branch
  and repeat. Outside a step, in a function of the module, `if` is `Kernel.if/2`.

  ## Options

    * `:holds_players` — players' inputs do nothing while it runs, but for the dialogue
      keys. Default `false`
    * `:palettes` — palette modules its steps call by name, after the built-in ones
  """

  import Kernel, except: [if: 2]

  alias Cauldron.Project.Declare
  alias Cauldron.Rules.{Build, Compiler}

  @waiting [:wait, :wait_for, :wait_until, :move, :say, :play_animation, :converse, :play_motion]

  defmacro __using__(opts) do
    quote do
      import Kernel, except: [if: 2]
      import Cauldron.Sequence, only: [step: 1, together: 1, if: 2, repeat: 2]
      Module.register_attribute(__MODULE__, :palette, [])
      Module.register_attribute(__MODULE__, :cauldron_palette, accumulate: true)
      @on_definition Cauldron.Rules.Palette
      @cauldron_options unquote(opts)
      @cauldron_steps []
      @before_compile Cauldron.Sequence
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    opts = Module.get_attribute(env.module, :cauldron_options)
    steps = env.module |> Module.get_attribute(:cauldron_steps) |> Enum.reverse()
    palette = Build.palette(env, Keyword.get(opts, :palettes, []))
    ctx = Compiler.context(env, palette)
    {program, {bodies, ctx}} = program(steps, {[], ctx})

    quote do
      @doc false
      def __cauldron__(:role), do: :sequence
      def __cauldron__(:program), do: unquote(Macro.escape(program))
      def __cauldron__(:holds_players), do: unquote(Keyword.get(opts, :holds_players, false))
      def __cauldron__(:rules), do: []

      unquote(Build.defs(Enum.reverse(bodies), ctx))
    end
  end

  @doc "A step."
  defmacro step(expression) do
    line = __CALLER__.line

    quote(
      do:
        @cauldron_steps([
          {:step, unquote(Macro.escape(expression)), unquote(line)} | @cauldron_steps
        ])
    )
  end

  @doc "Steps started at once, waited for together."
  defmacro together(do: block), do: nested(:together, nil, block)

  @doc "Steps run when `condition` holds, others when it does not; in a function body, `Kernel.if/2`."
  defmacro if(condition, clauses) do
    Kernel.if __CALLER__.function do
      quote do
        Kernel.if(unquote(condition), unquote(clauses))
      end
    else
      then_block = Keyword.get(clauses, :do)
      else_block = Keyword.get(clauses, :else)

      quote do
        outer = @cauldron_steps
        @cauldron_steps []
        unquote(then_block)
        then_steps = Enum.reverse(@cauldron_steps)
        @cauldron_steps []
        unquote(else_block)

        @cauldron_steps [
          {:if, unquote(Macro.escape(condition)), then_steps, Enum.reverse(@cauldron_steps)}
          | outer
        ]
      end
    end
  end

  @doc "Steps run `count` times over."
  defmacro repeat(count, do: block), do: nested(:repeat, count, block)

  defp nested(kind, argument, block) do
    quote do
      outer = @cauldron_steps
      @cauldron_steps []
      unquote(block)
      @cauldron_steps [{unquote(kind), unquote(argument), Enum.reverse(@cauldron_steps)} | outer]
    end
  end

  defp program(steps, acc) do
    {lists, acc} = Enum.map_reduce(steps, acc, &instructions/2)
    {List.flatten(lists), acc}
  end

  defp instructions({:step, {name, meta, args}, line}, {bodies, ctx})
       when name in @waiting and is_list(args) do
    ctx = %{ctx | env: %{ctx.env | line: Keyword.get(meta, :line, line)}}

    {indexes, ctx} =
      Enum.map_reduce(args, ctx, &Compiler.value(&1, %{&2 | bound: MapSet.new([:self])}, [:self]))

    {[{:wait, name, indexes}], {bodies, ctx}}
  end

  defp instructions({:step, expression, line}, {bodies, ctx}) do
    ctx = %{ctx | env: %{ctx.env | line: line}, things: MapSet.new([:self]), bound: MapSet.new()}
    index = 1_000 + length(bodies)
    {body, ctx} = Compiler.body([expression], [:self], ctx)
    {[{:act, index}], {[{index, body} | bodies], ctx}}
  end

  defp instructions({:together, nil, steps}, acc) do
    {branches, acc} = Enum.map_reduce(steps, acc, fn step, acc -> program([step], acc) end)
    {[{:together, branches}], acc}
  end

  defp instructions({:if, condition, then_steps, else_steps}, {bodies, ctx}) do
    {index, ctx} = Compiler.value(condition, %{ctx | bound: MapSet.new([:self])}, [:self])
    {then_program, acc} = program(then_steps, {bodies, ctx})
    {else_program, acc} = program(else_steps, acc)
    {[{:if, index, then_program, else_program}], acc}
  end

  defp instructions({:repeat, count, steps}, acc) do
    Declare.check!(
      is_integer(count) and count > 0,
      {elem(acc, 1).env.file, elem(acc, 1).env.line},
      "repeat takes a whole number of times"
    )

    {body, acc} = program(steps, acc)
    {[{:repeat, count, body}], acc}
  end
end
