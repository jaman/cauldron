defmodule Cauldron.Project.Trace do
  @moduledoc """
  What a tick did, kept in the world while tracing is on (`world.trace`, `nil` when it is
  off): every rule that ran with what its trigger bound, each pass of its generators,
  each action it took with the line it is on, how many times it ran to its end and how
  long it took. Each tick starts a fresh trace, so a world kept after a step
  (`Cauldron.World.kept/2`) carries that step's.

      world = Cauldron.Project.Trace.on(world)
      world = Cauldron.Project.Runtime.step(world, 1 / 30)
      Cauldron.Project.Trace.rules(world)
      #=> [%{module: Emberwick.Village, rule: "go through a door", line: 8, ...}]

  A trace holds only ids and names, never the world, and the checksum that tells whether
  two worlds agree leaves it out.
  """

  alias Cauldron.Project.World

  @type entry ::
          {:rule, module(), String.t(), pos_integer(), %{atom() => term()}}
          | {:pass, pos_integer()}
          | {:action, module(), atom(), pos_integer() | nil}
          | {:done, non_neg_integer(), non_neg_integer()}

  @type rule :: %{
          module: module(),
          rule: String.t(),
          line: pos_integer(),
          bindings: %{atom() => term()},
          passes: [pos_integer()],
          actions: [%{module: module(), name: atom(), line: pos_integer() | nil}],
          matched: non_neg_integer(),
          microseconds: non_neg_integer(),
          rules: [rule()]
        }

  @doc "`world` keeping a trace from its next tick."
  @spec on(World.t()) :: World.t()
  def on(%World{} = world), do: %World{world | trace: world.trace || []}

  @doc "`world` keeping none."
  @spec off(World.t()) :: World.t()
  def off(%World{} = world), do: %World{world | trace: nil}

  @doc "`world` at the start of a tick: its trace emptied while tracing is on."
  @spec fresh(World.t()) :: World.t()
  def fresh(%World{trace: nil} = world), do: world
  def fresh(%World{} = world), do: %World{world | trace: []}

  @doc """
  `world` after `run` ran rule `rule` of `module` with `bindings`, the run traced while
  tracing is on. `run` takes the world and gives `{world, times the rule ran to its end}`.
  """
  @spec rule(World.t(), module(), map(), map(), (World.t() -> {World.t(), non_neg_integer()})) ::
          World.t()
  def rule(%World{trace: nil} = world, _module, _rule, _bindings, run),
    do: world |> run.() |> elem(0)

  def rule(%World{} = world, module, rule, bindings, run) do
    started = System.monotonic_time(:microsecond)
    world = put(world, {:rule, module, rule.name, rule.line, summary(bindings)})
    {world, matched} = run.(world)
    put(world, {:done, matched, System.monotonic_time(:microsecond) - started})
  end

  @doc "`world` with a generator's pass over `thing` traced."
  @spec pass(World.t(), map()) :: World.t()
  def pass(%World{trace: nil} = world, _thing), do: world
  def pass(%World{} = world, %{id: id}), do: put(world, {:pass, id})
  def pass(%World{} = world, _other), do: world

  @doc "`world` with action `name` of `module`, on `line`, traced."
  @spec acted(World.t(), module(), atom(), pos_integer() | nil) :: World.t()
  def acted(%World{trace: nil} = world, _module, _name, _line), do: world
  def acted(%World{} = world, module, name, line), do: put(world, {:action, module, name, line})

  @doc "The entries of `world`'s trace in the order they happened."
  @spec entries(World.t()) :: [entry()]
  def entries(%World{trace: nil}), do: []
  def entries(%World{trace: trace}), do: Enum.reverse(trace)

  @doc "The rules `world`'s last tick ran, in order, each with the rules it set off nested in it."
  @spec rules(World.t()) :: [rule()]
  def rules(%World{} = world) do
    {done, _open} = world |> entries() |> Enum.reduce({[], []}, &read/2)
    Enum.reverse(done)
  end

  @doc "The rules `world`'s last tick ran to their end at least once, nested ones too, in order, each `%{module, rule, line}`."
  @spec ran(World.t()) :: [%{module: module(), rule: String.t(), line: pos_integer()}]
  def ran(%World{} = world), do: world |> rules() |> Enum.flat_map(&ran_rule/1)

  defp ran_rule(rule) do
    own = if rule.matched > 0, do: [Map.take(rule, [:module, :rule, :line])], else: []
    own ++ Enum.flat_map(rule.rules, &ran_rule/1)
  end

  defp read({:rule, module, name, line, bindings}, {done, open}) do
    rule = %{
      module: module,
      rule: name,
      line: line,
      bindings: bindings,
      passes: [],
      actions: [],
      matched: 0,
      microseconds: 0,
      rules: []
    }

    {done, [rule | open]}
  end

  defp read({:pass, id}, {done, [rule | open]}),
    do: {done, [%{rule | passes: rule.passes ++ [id]} | open]}

  defp read({:action, module, name, line}, {done, [rule | open]}),
    do:
      {done,
       [%{rule | actions: rule.actions ++ [%{module: module, name: name, line: line}]} | open]}

  defp read({:done, matched, microseconds}, {done, [rule | open]}) do
    finished = %{rule | matched: matched, microseconds: microseconds}

    case open do
      [parent | rest] -> {done, [%{parent | rules: parent.rules ++ [finished]} | rest]}
      [] -> {[finished | done], []}
    end
  end

  defp read(_entry, acc), do: acc

  defp put(%World{} = world, entry), do: %World{world | trace: [entry | world.trace]}

  defp summary(bindings), do: Map.new(bindings, fn {name, value} -> {name, reference(value)} end)

  defp reference(%{id: id, kind: kind}) when is_integer(id), do: {kind, id}
  defp reference(%{id: id, name: name}), do: {:player, id, name}
  defp reference(value) when is_atom(value) or is_number(value) or is_binary(value), do: value
  defp reference(value), do: inspect(value, limit: 4, printable_limit: 40)
end
