defmodule Cauldron.Rules.Build do
  @moduledoc """
  Compiles a module's declared rules into its functions: what `Cauldron.Rules` and
  `Cauldron.Kind` do before their module compiles.

  The module gets `__cauldron_rule__(index, world, bindings)`, returning `{world,
  matched}`; `__cauldron_later__(index, world, bindings)`, returning the world; and
  `__cauldron_value__(index, world, bindings)`, returning `{value, world}`, for the expressions of
  `every/1`, `becomes/1` and a state's transitions. The rules are described as data,
  in order, by `rules/1`'s result.

  ## Triggers

  A rule's first line may be `on trigger`:

    * `pressed(action)`, `released(action)` — binds `player`
    * `touch_starts(a <- Kind, b <- Kind)`, `touch_ends(...)` — binds both; a kind's own
      rule names one, the other being `self`. A last argument `shapes: [a: :light]`
      counts only those named shapes
    * `made(thing <- Kind)`, `destroyed(thing <- Kind)`
    * `animation_ends(thing <- Kind, animation)`; in a kind, `animation_ends(animation)`
    * `every(seconds)` — an expression, read again each time it fires
    * `becomes(expression)` — each time the expression turns true
    * `scene_starts()`, `player_joins(player)`, `player_leaves(player)`
    * `timer_done(name)`, `signal(name)`, `beat()`, `bar()`, `marker(name)`
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Rules.{Compiler, Palette}

  @built_in [Cauldron.Rules.Actions, Cauldron.Rules.Values]

  @doc "The palette modules every rule sees, before a project's own."
  @spec built_in() :: [module()]
  def built_in, do: @built_in

  @doc """
  The palette for rules compiled in `env`: the built-in entries, then `palettes`', then
  the module's own `@palette` functions.
  """
  @spec palette(Macro.Env.t(), [module()]) :: Compiler.palette()
  def palette(env, palettes) do
    own =
      for {name, arity, kind} <- Module.get_attribute(env.module, :cauldron_palette) || [],
          into: %{},
          do: {{name, arity}, {env.module, kind}}

    (@built_in ++ Cauldron.Abilities.palettes() ++ palettes)
    |> Palette.entries()
    |> Map.merge(own)
  end

  @doc """
  The rules compiled: `{descriptions, defs, ctx}`. `rules` are the declared
  `%{name, body, line, group}`; `kind` is the kind module for a kind's own rules, whose
  lines see `self`.
  """
  @spec rules([map()], Compiler.ctx(), module() | nil) ::
          {[map()], [{non_neg_integer(), Macro.t()}], Compiler.ctx()}
  def rules(declared, ctx, kind) do
    declared
    |> Enum.with_index()
    |> Enum.reduce({[], [], ctx}, fn {rule, index}, {descriptions, bodies, ctx} ->
      ctx = %{ctx | env: %{ctx.env | line: rule.line}}
      {trigger, names, lines, ctx} = trigger(Compiler.block_lines(rule.body), ctx, kind)
      names = if kind, do: Enum.uniq([:self | names]), else: names
      things = names -- [:player | players(trigger)]
      ctx = %{ctx | things: MapSet.new(things), bound: MapSet.new()}
      {body, ctx} = Compiler.body(lines, names, ctx)

      description = %{
        name: rule.name,
        index: index,
        group: rule.group,
        trigger: trigger,
        line: rule.line,
        kind: kind
      }

      {[description | descriptions], [{index, body} | bodies], ctx}
    end)
    |> then(fn {descriptions, bodies, ctx} ->
      {Enum.reverse(descriptions), Enum.reverse(bodies), ctx}
    end)
  end

  @doc "The functions for compiled rules, `later` blocks and values."
  @spec defs([{non_neg_integer(), Macro.t()}], Compiler.ctx()) :: Macro.t()
  def defs(bodies, ctx) do
    rule_clauses =
      Enum.map(bodies, fn {index, body} -> clause(:__cauldron_rule__, index, body, true) end)

    later_clauses =
      ctx.laters
      |> Enum.sort()
      |> Enum.map(fn {index, body} ->
        clause(:__cauldron_later__, index, quote(do: elem(unquote(body), 0)), true)
      end)

    value_clauses =
      ctx.values
      |> Enum.sort()
      |> Enum.map(fn {index, body} -> clause(:__cauldron_value__, index, body, true) end)

    quote do
      unquote_splicing(rule_clauses)
      @doc false
      def __cauldron_rule__(_index, world, _bindings), do: {world, 0}
      unquote_splicing(later_clauses)
      @doc false
      def __cauldron_later__(_index, world, _bindings), do: world
      unquote_splicing(value_clauses)
      @doc false
      def __cauldron_value__(index, _world, _bindings),
        do: raise(ArgumentError, "no value #{index}")
    end
  end

  defp clause(name, index, body, bindings?) do
    world = Compiler.var(:world)

    args =
      if bindings? and Compiler.uses?(body, :bindings),
        do: [index, world, Compiler.var(:bindings)],
        else: [index, world, Macro.var(:_bindings, nil)]

    quote do
      @doc false
      def unquote(name)(unquote_splicing(args)), do: unquote(body)
    end
  end

  defp players({joined, name}) when joined in [:player_joins, :player_leaves], do: [name]
  defp players(_trigger), do: []

  defp trigger([{:on, meta, [call]} | lines], ctx, kind) do
    {trigger, names, ctx} = on(call, ctx, kind, meta)
    {trigger, names, lines, ctx}
  end

  defp trigger(lines, ctx, _kind), do: {nil, [], lines, ctx}

  defp on({action_trigger, _meta, [action]}, ctx, _kind, _at)
       when action_trigger in [:pressed, :released],
       do: {{action_trigger, action}, [:player], ctx}

  defp on({touch, meta, args}, ctx, kind, _at) when touch in [:touch_starts, :touch_ends] do
    {generators, shapes} =
      case List.last(args) do
        [{:shapes, shapes}] -> {Enum.drop(args, -1), shapes}
        _no -> {args, []}
      end

    pair =
      case {Enum.map(generators, &generator(&1, ctx, meta)), kind} do
        {[one], kind} when kind != nil -> [{:self, kind}, one]
        {[first, second], _kind} -> [first, second]
        _other -> fail(ctx, meta, "#{touch} binds two things: #{touch}(a <- Kind, b <- Kind)")
      end

    {{touch, pair, shapes}, Enum.map(pair, &elem(&1, 0)), ctx}
  end

  defp on({life, meta, [gen]}, ctx, _kind, _at) when life in [:made, :destroyed] do
    {name, _kind} = bound = generator(gen, ctx, meta)
    {{life, bound}, [name], ctx}
  end

  defp on({:animation_ends, meta, [gen, animation]}, ctx, _kind, _at) do
    {name, _kind} = bound = generator(gen, ctx, meta)
    {{:animation_ends, bound, animation}, [name], ctx}
  end

  defp on({:animation_ends, _meta, [animation]}, ctx, kind, _at) when kind != nil,
    do: {{:animation_ends, {:self, kind}, animation}, [:self], ctx}

  defp on({timed, _meta, [expression]}, ctx, _kind, _at) when timed in [:every, :becomes] do
    {index, ctx} = Compiler.value(expression, ctx)
    {{timed, index}, [], ctx}
  end

  defp on({:scene_starts, _meta, []}, ctx, _kind, _at), do: {:scene_starts, [], ctx}

  defp on({joined, _meta, [{name, _, context}]}, ctx, _kind, _at)
       when joined in [:player_joins, :player_leaves] and is_atom(context),
       do: {{joined, name}, [name], ctx}

  defp on({named, _meta, [name]}, ctx, _kind, _at) when named in [:timer_done, :signal, :marker],
    do: {{named, name}, [], ctx}

  defp on({music, _meta, []}, ctx, _kind, _at) when music in [:beat, :bar], do: {music, [], ctx}

  defp on(other, ctx, _kind, meta),
    do:
      fail(
        ctx,
        meta,
        "#{Macro.to_string(other)} is not a trigger: pressed, released, touch_starts, touch_ends, made, " <>
          "destroyed, animation_ends, every, becomes, scene_starts, player_joins, player_leaves, " <>
          "timer_done, signal, beat, bar, marker"
      )

  defp generator({:<-, _meta, [{name, _, context}, kind]}, ctx, meta)
       when is_atom(name) and is_atom(context) do
    case Declare.module(kind, ctx.env) do
      nil -> fail(ctx, meta, "a trigger binds a thing of a kind: #{name} <- Kind")
      module -> {name, module}
    end
  end

  defp generator(_other, ctx, meta), do: fail(ctx, meta, "a trigger binds things as name <- Kind")

  defp fail(ctx, meta, message),
    do: Declare.fail!({ctx.env.file, Keyword.get(meta, :line, ctx.env.line)}, message)
end
