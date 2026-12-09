defmodule Cauldron.Rules.Compiler do
  @moduledoc """
  Turns a rule's lines into a function of the world: what `Cauldron.Rules`,
  `Cauldron.Kind` and `Cauldron.Sequence` compile their rules, states and steps with.

  A compiled rule body is an expression of the world (bound as `world`) and of what
  its trigger bound, whose value is `{world, matched}`: the world after the rule ran,
  and how many times its statements ran to the end, which `otherwise` reads.

  ## Lines

    * `thing <- Kind` — a generator: the lines after it run once for each live thing of
      the kind or family, in creation order; the right side may also be a palette
      generator or any expression giving a list of things
    * `where expression` — a filter: the lines after it run when it holds
    * `where expression do ... end` — a sub-rule, its lines run when it holds; it may
      hold generators and filters of its own
    * `otherwise do ... end` — right after a sub-rule: runs when the sub-rule ran to
      its end no times
    * `later seconds do ... end` — the lines run that many seconds later, in world time
    * a palette action, `destroy wisp` — the world is passed first and the result is
      the world
    * `world = expression` — the world replaced
    * anything else — an expression, whose bindings later lines see

  Palette conditions and values are called with the world passed first; palette draws
  are drawn before the line they are in. After every line that changes the world, the
  things bound by generators and triggers are read again, and `game` with them.
  """

  alias Cauldron.Project.{Declare, Trace, World}
  alias Cauldron.Rules.Run

  @type palette :: %{{atom(), non_neg_integer()} => {module(), atom()}}
  @type ctx :: %{
          env: Macro.Env.t(),
          palette: palette(),
          things: MapSet.t(atom()),
          bound: MapSet.t(atom()),
          laters: [{non_neg_integer(), Macro.t()}],
          next_later: non_neg_integer(),
          values: [{non_neg_integer(), Macro.t()}],
          next_value: non_neg_integer(),
          stale: MapSet.t(atom())
        }

  @doc "A fresh compile context for `env` with `palette`'s entries."
  @spec context(Macro.Env.t(), palette(), keyword()) :: ctx()
  def context(env, palette, opts \\ []) do
    %{
      env: env,
      palette: palette,
      things: MapSet.new(Keyword.get(opts, :things, [])),
      bound: MapSet.new(Keyword.get(opts, :bound, [])),
      laters: [],
      next_later: Keyword.get(opts, :next_later, 0),
      values: [],
      next_value: Keyword.get(opts, :next_value, 0),
      stale: MapSet.new([:game])
    }
  end

  @doc "The variable `name` as a rule's lines see it."
  @spec var(atom()) :: Macro.t()
  def var(name), do: Macro.var(name, nil)

  @doc """
  The body of a rule taking `world` and a `bindings` map: binds each of `names` from
  the map (and `game`) where the lines use it, then runs `lines`. Returns the body's
  AST and the context with any `later` blocks and value functions it made.
  """
  @spec body([Macro.t()], [atom()], ctx()) :: {Macro.t(), ctx()}
  def body(lines, names, ctx) do
    ctx = %{ctx | bound: MapSet.union(ctx.bound, MapSet.new(names)), stale: MapSet.new([:game])}
    {run, ctx} = lines(lines, ctx)

    prelude =
      for name <- names, uses?(lines, name) do
        quote do: unquote(var(name)) = Map.fetch!(unquote(var(:bindings)), unquote(name))
      end

    {quote do
       unquote_splicing(prelude)
       unquote(run)
     end, ctx}
  end

  @doc """
  A value function body: `expression` of `world` (and `game`, and each of `names` from
  a `bindings` map), with draws drawn first, giving `{value, world}`. Returns the
  context with the function recorded under a new index and that index.
  """
  @spec value(Macro.t(), ctx(), [atom()]) :: {non_neg_integer(), ctx()}
  def value(expression, ctx, names \\ []) do
    {draws, expression} = rewrite(expression, ctx)
    index = ctx.next_value
    used = [expression | Enum.map(draws, &elem(&1, 1))]

    prelude =
      for name <- names, uses?(used, name) do
        quote do: unquote(var(name)) = Map.fetch!(unquote(var(:bindings)), unquote(name))
      end

    body =
      quote do
        unquote_splicing(prelude)
        unquote_splicing(game_binding(used))
        unquote_splicing(draw_lines(draws))
        {unquote(expression), unquote(var(:world))}
      end

    {index, %{ctx | values: [{index, body} | ctx.values], next_value: index + 1}}
  end

  @doc "The lines compiled to an expression giving `{world, matched}`."
  @spec lines([Macro.t()], ctx()) :: {Macro.t(), ctx()}
  def lines([], ctx), do: {quote(do: {unquote(var(:world)), 1}), ctx}

  def lines([{:<-, _meta, [{name, _, context}, source]} | rest], ctx)
      when is_atom(name) and is_atom(context),
      do: generator(name, source, rest, ctx)

  def lines([{:<-, meta, _args} | _rest], ctx),
    do: fail(ctx, meta, "a generator binds a name: thing <- Kind")

  def lines([{:where, _meta, [condition, [do: block]]} | rest], ctx),
    do: sub_rule(condition, block, rest, ctx)

  def lines([{:where, _meta, [condition]} | rest], ctx) do
    {fresh, ctx} = refresh(condition, ctx)
    {draws, condition} = rewrite(condition, ctx)
    {after_filter, ctx} = lines(rest, ctx)

    {quote do
       unquote_splicing(fresh)
       unquote_splicing(draw_lines(draws))

       if unquote(condition),
         do: unquote(after_filter),
         else: {unquote(var(:world)), 0}
     end, ctx}
  end

  def lines([{:otherwise, meta, _args} | _rest], ctx),
    do: fail(ctx, meta, "otherwise follows a sub-rule: where condition do ... end")

  def lines([{:later, meta, [seconds, [do: block]]} | rest], ctx),
    do: later(meta, seconds, block, rest, ctx)

  def lines([{:on, meta, _args} | _rest], ctx),
    do: fail(ctx, meta, "a trigger comes first in a rule, at most once")

  def lines([{:=, meta, [pattern, {name, call_meta, args}]} = line | rest], ctx)
      when is_atom(name) and is_list(args) do
    case {pattern, Map.get(ctx.palette, {name, length(args)})} do
      {{:world, _, context}, _entry} when is_atom(context) ->
        world_line(line, rest, ctx)

      {_pattern, {module, :action}} ->
        given(meta, pattern, module, name, call_meta, args, rest, ctx)

      _other ->
        expression(line, rest, ctx)
    end
  end

  def lines([{:=, _meta, [{:world, _, context}, _expression]} = line | rest], ctx)
      when is_atom(context),
      do: world_line(line, rest, ctx)

  def lines([{name, meta, args} = line | rest], ctx) when is_atom(name) and is_list(args) do
    case Map.get(ctx.palette, {name, length(args)}) do
      {module, :action} -> action(module, name, meta, args, rest, ctx)
      _other -> expression(line, rest, ctx)
    end
  end

  def lines([line | rest], ctx), do: expression(line, rest, ctx)

  @doc "Whether any of `lines` uses the variable `name`."
  @spec uses?(Macro.t() | [Macro.t()], atom()) :: boolean()
  def uses?(lines, name) do
    {_ast, found} =
      Macro.prewalk(lines, false, fn
        {^name, _meta, context} = node, _found when is_atom(context) -> {node, true}
        node, found -> {node, found}
      end)

    found
  end

  @doc """
  `expression` with palette conditions and values given the world, and palette draws
  taken out to be drawn first: `{draws, expression}`, each draw `{variable, call}`.
  """
  @spec rewrite(Macro.t(), ctx()) :: {[{Macro.t(), Macro.t()}], Macro.t()}
  def rewrite(expression, ctx) do
    {expression, {draws, _depth}} =
      Macro.traverse(expression, {[], 0}, &enter/2, fn node, acc -> leave(node, acc, ctx) end)

    {Enum.reverse(draws), expression}
  end

  defp enter({kind, _meta, _args} = node, {draws, depth}) when kind in [:fn, :&],
    do: {node, {draws, depth + 1}}

  defp enter(node, acc), do: {node, acc}

  defp leave({kind, _meta, _args} = node, {draws, depth}, _ctx) when kind in [:fn, :&],
    do: {node, {draws, depth - 1}}

  defp leave({name, meta, args} = node, {draws, depth} = acc, ctx)
       when is_atom(name) and is_list(args) do
    case Map.get(ctx.palette, {name, length(args)}) do
      {module, kind} when kind in [:condition, :value, :generator] ->
        {remote(module, name, meta, [var(:world) | args]), acc}

      {_module, :draw} when depth > 0 ->
        fail(
          ctx,
          meta,
          "#{name}/#{length(args)} draws random numbers and cannot be called inside a function"
        )

      {module, :draw} ->
        drawn = Macro.unique_var(:drawn, __MODULE__)
        {drawn, {[{drawn, remote(module, name, meta, [var(:world) | args])} | draws], depth}}

      {_module, :action} ->
        fail(ctx, meta, "#{name} is an action: a line of its own, not part of an expression")

      nil ->
        {node, acc}
    end
  end

  defp leave(node, acc, _ctx), do: {node, acc}

  defp remote(module, name, meta, args), do: {{:., meta, [module, name]}, meta, args}

  defp draw_lines(draws) do
    for {drawn, call} <- draws do
      quote do: {unquote(drawn), unquote(var(:world))} = unquote(call)
    end
  end

  defp generator(name, source, rest, ctx) do
    {fresh, ctx} = refresh(source, ctx)

    {draws, list} =
      case Declare.module(source, ctx.env) do
        nil ->
          rewrite(source, ctx)

        kind ->
          {[], quote(do: unquote(World).of_kind(unquote(var(:world)), unquote(kind)))}
      end

    stale = ctx.things |> MapSet.delete(name) |> MapSet.put(:game)

    inner_ctx = %{
      ctx
      | things: MapSet.put(ctx.things, name),
        bound: MapSet.put(ctx.bound, name),
        stale: stale
    }

    {inner, inner_ctx} = lines(rest, inner_ctx)

    ctx = %{
      ctx
      | laters: inner_ctx.laters,
        next_later: inner_ctx.next_later,
        values: inner_ctx.values,
        next_value: inner_ctx.next_value,
        stale: everything(ctx)
    }

    {quote do
       unquote_splicing(fresh)
       unquote_splicing(draw_lines(draws))

       unquote(Run).each(unquote(var(:world)), unquote(list), fn unquote(var(:world)),
                                                                 unquote(var(name)) ->
         unquote(inner)
       end)
     end, ctx}
  end

  defp sub_rule(condition, block, rest, ctx) do
    {fresh, ctx} = refresh(condition, ctx)
    {draws, condition} = rewrite(condition, ctx)
    entering = ctx.stale
    {inner, ctx} = lines(block_lines(block), ctx)
    ctx = %{ctx | stale: entering}

    {otherwise, rest} =
      case rest do
        [{:otherwise, _meta, [[do: other]]} | after_otherwise] ->
          {block_lines(other), after_otherwise}

        _no ->
          {nil, rest}
      end

    {otherwise_ast, ctx} =
      if otherwise, do: lines(otherwise, %{ctx | stale: everything(ctx)}), else: {nil, ctx}

    matched = Macro.unique_var(:matched, __MODULE__)

    run =
      quote do
        unquote_splicing(fresh)
        unquote_splicing(draw_lines(draws))

        {unquote(var(:world)), unquote(if(otherwise, do: matched, else: Macro.var(:_, nil)))} =
          if unquote(condition), do: unquote(inner), else: {unquote(var(:world)), 0}
      end

    tail =
      if otherwise,
        do: [
          quote do
            {unquote(var(:world)), _} =
              if unquote(matched) == 0,
                do: unquote(otherwise_ast),
                else: {unquote(var(:world)), 0}
          end
        ],
        else: []

    changed([run | tail], rest, ctx)
  end

  defp later(meta, seconds, block, rest, ctx) do
    block = block_lines(block)
    index = ctx.next_later
    captured = ctx.bound |> Enum.filter(&uses?(block, &1)) |> Enum.sort()
    things = Enum.filter(captured, &MapSet.member?(ctx.things, &1))
    {fresh, ctx} = refresh(seconds, ctx)
    {draws, seconds} = rewrite(seconds, ctx)

    later_ctx = %{ctx | next_later: index + 1, things: MapSet.new(things)}
    {later_body, later_ctx} = body(block, captured, later_ctx)
    later_ctx = %{later_ctx | things: ctx.things, bound: ctx.bound, stale: ctx.stale}

    capture =
      {:%{}, meta,
       for name <- captured do
         {name, quote(do: unquote(Run).capture(unquote(var(name))))}
       end}

    ctx = %{later_ctx | laters: [{index, later_body} | later_ctx.laters]}

    schedule =
      fresh ++
        draw_lines(draws) ++
        [
          quote do
            unquote(var(:world)) =
              unquote(Run).later(
                unquote(var(:world)),
                unquote(seconds),
                __MODULE__,
                unquote(index),
                unquote(capture)
              )
          end
        ]

    changed(schedule, rest, ctx)
  end

  defp world_line({:=, _meta, [_world, expression]}, rest, ctx) do
    {fresh, ctx} = refresh(expression, ctx)
    {draws, expression} = rewrite(expression, ctx)

    changed(
      fresh ++ draw_lines(draws) ++ [quote(do: unquote(var(:world)) = unquote(expression))],
      rest,
      ctx
    )
  end

  defp given(_meta, pattern, module, name, call_meta, args, rest, ctx) do
    {fresh, ctx} = refresh(args, ctx)
    {draws, args} = rewrite(args, ctx)
    call = remote(module, name, call_meta, [var(:world) | args])
    names = bound_by({:=, [], [pattern, nil]})

    things =
      case pattern do
        {single, _, context} when is_atom(single) and is_atom(context) ->
          MapSet.put(ctx.things, single)

        _other ->
          ctx.things
      end

    statements =
      fresh ++
        draw_lines(draws) ++
        [
          quote(do: unquote(var(:world)) = unquote(call)),
          quote(do: unquote(pattern) = unquote(var(:world)).result),
          traced(module, name, call_meta)
        ]

    ctx = %{ctx | things: things, bound: MapSet.union(ctx.bound, names)}

    {after_change, ctx} =
      lines(rest, %{
        ctx
        | stale:
            names
            |> MapSet.difference(MapSet.new())
            |> then(&MapSet.difference(everything(ctx), &1))
      })

    {quote do
       unquote_splicing(statements)
       unquote(after_change)
     end, ctx}
  end

  defp action(module, name, meta, args, rest, ctx) do
    {fresh, ctx} = refresh(args, ctx)
    {draws, args} = rewrite(args, ctx)
    call = remote(module, name, meta, [var(:world) | args])

    changed(
      fresh ++
        draw_lines(draws) ++
        [quote(do: unquote(var(:world)) = unquote(call)), traced(module, name, meta)],
      rest,
      ctx
    )
  end

  defp traced(module, name, meta) do
    quote do
      unquote(var(:world)) =
        unquote(Trace).acted(
          unquote(var(:world)),
          unquote(module),
          unquote(name),
          unquote(Keyword.get(meta, :line))
        )
    end
  end

  defp expression(line, rest, ctx) do
    {fresh, ctx} = refresh(line, ctx)
    {draws, line} = rewrite(line, ctx)
    names = bound_by(line)

    {after_line, ctx} =
      lines(rest, %{
        ctx
        | bound: MapSet.union(ctx.bound, names),
          stale: MapSet.difference(ctx.stale, names)
      })

    {quote do
       unquote_splicing(fresh)
       unquote_splicing(draw_lines(draws))
       unquote(line)
       unquote(after_line)
     end, ctx}
  end

  defp changed(statements, rest, ctx) do
    {after_change, ctx} = lines(rest, %{ctx | stale: everything(ctx)})

    {quote do
       unquote_splicing(statements)
       unquote(after_change)
     end, ctx}
  end

  defp everything(ctx), do: MapSet.put(ctx.things, :game)

  defp refresh(head, ctx) do
    {fresh, stale} =
      ctx.stale
      |> Enum.sort()
      |> Enum.reduce({[], ctx.stale}, fn name, {fresh, stale} ->
        if uses?(head, name),
          do: {fresh ++ [reread(name)], MapSet.delete(stale, name)},
          else: {fresh, stale}
      end)

    {fresh, %{ctx | stale: stale}}
  end

  defp reread(:game), do: quote(do: unquote(var(:game)) = unquote(var(:world)).game)

  defp reread(name),
    do:
      quote(
        do:
          unquote(var(name)) =
            unquote(World).reread(unquote(var(:world)), unquote(var(name)))
      )

  defp game_binding(lines) do
    if uses?(lines, :game),
      do: [quote(do: unquote(var(:game)) = unquote(var(:world)).game)],
      else: []
  end

  defp bound_by({:=, _meta, [pattern, _value]}) do
    {_ast, names} =
      Macro.prewalk(pattern, MapSet.new(), fn
        {name, _meta, context} = node, names when is_atom(name) and is_atom(context) ->
          {node, MapSet.put(names, name)}

        node, names ->
          {node, names}
      end)

    names
  end

  defp bound_by(_line), do: MapSet.new()

  @doc "The lines of a `do` block."
  @spec block_lines(Macro.t()) :: [Macro.t()]
  def block_lines({:__block__, _meta, lines}), do: lines
  def block_lines(nil), do: []
  def block_lines(line), do: [line]

  defp fail(ctx, meta, message),
    do: Declare.fail!({ctx.env.file, Keyword.get(meta, :line, ctx.env.line)}, message)
end
