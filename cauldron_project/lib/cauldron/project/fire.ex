defmodule Cauldron.Project.Fire do
  @moduledoc """
  Running the rules an event triggers, and the rules every tick runs, in the order
  `Cauldron.Project.Runtime` keeps: the project's rules modules, then the scene's, then
  each kind's own rules for each of its things in creation order. Within a module,
  rules run top to bottom.

      world = Cauldron.Project.Fire.fire(world, {:pressed, :use, player})

  Events: `{:pressed, action, player}`, `{:released, action, player}`,
  `{:touch_starts, a, b, names}` and `{:touch_ends, a, b, names}` (`names` `nil` for the
  things, or `{name_a, name_b}` for two named shapes), `{:made, thing}`,
  `{:destroyed, thing}`, `{:animation_ends, thing, animation}`, `:scene_starts`,
  `{:player_joins, player}`, `{:player_leaves, player}`, `{:timer_done, name}`,
  `{:signal, name}`, `:beat`, `:bar` and `{:marker, name}`.
  """

  alias Cauldron.Project.{Trace, World}

  @doc "`world` after every rule `event` triggers has run."
  @spec fire(World.t(), term()) :: World.t()
  def fire(%World{scene: nil} = world, _event), do: world

  def fire(%World{} = world, event) do
    world = Enum.reduce(modules(world), world, &fire_module(&2, &1, event))

    Enum.reduce(kind_rules(world), world, fn {kind, rules}, world ->
      fire_kind(world, kind, rules, event)
    end)
  end

  @doc "`world` after every rule with no trigger has run once, and every `becomes` rule whose expression turned true."
  @spec tick(World.t()) :: World.t()
  def tick(%World{} = world) do
    world =
      Enum.reduce(modules(world), world, fn module, world ->
        Enum.reduce(module.__cauldron__(:rules), world, &tick_rule(&2, module, &1, nil))
      end)

    Enum.reduce(kind_rules(world), world, fn {kind, rules}, world ->
      Enum.reduce(World.of_kind(world, kind), world, fn thing, world ->
        Enum.reduce(rules, world, &tick_rule(&2, kind, &1, thing))
      end)
    end)
  end

  @doc "`world` after the `every` rules whose time has come have run, `dt` seconds later."
  @spec every(World.t(), float()) :: World.t()
  def every(%World{} = world, dt) do
    world =
      Enum.reduce(modules(world), world, fn module, world ->
        Enum.reduce(module.__cauldron__(:rules), world, &every_rule(&2, module, &1, nil, dt))
      end)

    Enum.reduce(kind_rules(world), world, fn {kind, rules}, world ->
      Enum.reduce(World.of_kind(world, kind), world, fn thing, world ->
        Enum.reduce(rules, world, &every_rule(&2, kind, &1, thing, dt))
      end)
    end)
  end

  @doc "The rules modules that run in `world`'s scene, in order."
  @spec modules(World.t()) :: [module()]
  def modules(%World{scene: nil}), do: []

  def modules(world),
    do: world.project.__cauldron__(:project).rules ++ world.scene.__cauldron__(:rules)

  @doc "Runs rule `index` of `module` with `bindings`, unless its group is off; the world after."
  @spec run(World.t(), module(), map(), map()) :: World.t()
  def run(world, module, rule, bindings) do
    if on?(world, rule, bindings) do
      Trace.rule(
        world,
        module,
        rule,
        bindings,
        &module.__cauldron_rule__(rule.index, &1, bindings)
      )
    else
      world
    end
  end

  defp fire_module(world, module, event) do
    Enum.reduce(module.__cauldron__(:rules), world, fn rule, world ->
      case bind(rule.trigger, event) do
        nil -> world
        bindings -> run(world, module, rule, bindings)
      end
    end)
  end

  defp run_on(world, kind, rule, bindings, thing) do
    case World.thing(world, thing.id) do
      nil -> world
      current -> run(world, kind, rule, Map.put(bindings, :self, current))
    end
  end

  defp fire_kind(world, kind, rules, event) do
    Enum.reduce(rules, world, fn rule, world ->
      case bind(rule.trigger, event) do
        nil ->
          world

        %{self: self} = bindings ->
          run(world, kind, rule, %{bindings | self: World.reread(world, self)})

        bindings ->
          world
          |> World.of_kind(kind)
          |> Enum.reduce(world, &run_on(&2, kind, rule, bindings, &1))
      end
    end)
  end

  defp tick_rule(world, module, %{trigger: nil} = rule, thing),
    do: if(alive?(world, thing), do: run(world, module, rule, self_of(world, thing)), else: world)

  defp tick_rule(world, module, %{trigger: {:becomes, index}} = rule, thing) do
    if alive?(world, thing) do
      key = {module, rule.index, thing && thing.id}
      bindings = self_of(world, thing)
      {value, world} = module.__cauldron_value__(index, world, bindings)
      was = Map.get(world.schedule.becomes, key, false)

      world = %{
        world
        | schedule: %{
            world.schedule
            | becomes: Map.put(world.schedule.becomes, key, value == true)
          }
      }

      if value == true and not was,
        do: run(world, module, rule, self_of(world, thing)),
        else: world
    else
      world
    end
  end

  defp tick_rule(world, _module, _rule, _thing), do: world

  defp every_rule(world, module, %{trigger: {:every, index}} = rule, thing, dt) do
    if alive?(world, thing) do
      key = {module, rule.index, thing && thing.id}
      bindings = self_of(world, thing)

      {left, world} =
        case Map.fetch(world.schedule.every, key) do
          {:ok, left} -> {left - dt, world}
          :error -> interval(module, index, world, bindings)
        end

      if left <= 0 do
        world = run(world, module, rule, self_of(world, thing))
        {next, world} = interval(module, index, world, self_of(world, thing))

        %{
          world
          | schedule: %{world.schedule | every: Map.put(world.schedule.every, key, next + left)}
        }
      else
        %{world | schedule: %{world.schedule | every: Map.put(world.schedule.every, key, left)}}
      end
    else
      world
    end
  end

  defp every_rule(world, _module, _rule, _thing, _dt), do: world

  defp interval(module, index, world, bindings) do
    {seconds, world} = module.__cauldron_value__(index, world, bindings)
    {max(seconds, 0.001), world}
  end

  defp alive?(_world, nil), do: true
  defp alive?(world, thing), do: World.thing(world, thing.id) != nil

  defp self_of(_world, nil), do: %{}
  defp self_of(world, thing), do: %{self: World.reread(world, thing)}

  defp on?(world, %{group: {:state, state}}, %{self: self}),
    do: self.state == state and world != nil

  defp on?(world, %{group: group}, _bindings) when is_atom(group) and group != nil,
    do: not MapSet.member?(world.groups_off, group)

  defp on?(_world, _rule, _bindings), do: true

  defp kind_rules(world) do
    world
    |> World.things()
    |> Enum.map(& &1.kind)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.map(&{&1, &1.__cauldron__(:rules)})
    |> Enum.reject(fn {_kind, rules} -> rules == [] end)
  end

  defp bind({:pressed, action}, {:pressed, action, player}), do: %{player: player}
  defp bind({:released, action}, {:released, action, player}), do: %{player: player}

  defp bind({touch, [{name_a, kind_a}, {name_b, kind_b}], shapes}, {touch, a, b, names}) do
    oriented(name_a, kind_a, name_b, kind_b, shapes, {a, b, names}) ||
      oriented(name_a, kind_a, name_b, kind_b, shapes, {b, a, swap(names)})
  end

  defp bind({life, {name, kind}}, {life, thing}) when life in [:made, :destroyed],
    do: if(World.member?(thing, kind), do: %{name => thing})

  defp bind({:animation_ends, {name, kind}, animation}, {:animation_ends, thing, animation}),
    do: if(World.member?(thing, kind), do: %{name => thing})

  defp bind(:scene_starts, :scene_starts), do: %{}

  defp bind({joined, name}, {joined, player}) when joined in [:player_joins, :player_leaves],
    do: %{name => player}

  defp bind({:timer_done, name}, {:timer_done, name}), do: %{}
  defp bind({:signal, name}, {:signal, name}), do: %{}
  defp bind(:beat, :beat), do: %{}
  defp bind(:bar, :bar), do: %{}
  defp bind({:marker, name}, {:marker, name}), do: %{}
  defp bind(_trigger, _event), do: nil

  defp oriented(name_a, kind_a, name_b, kind_b, shapes, {a, b, names}) do
    if World.member?(a, kind_a) and World.member?(b, kind_b) and
         shapes_match?(shapes, name_a, name_b, names),
       do: %{name_a => a, name_b => b}
  end

  defp shapes_match?([], _name_a, _name_b, nil), do: true
  defp shapes_match?([], _name_a, _name_b, _names), do: false
  defp shapes_match?(_shapes, _name_a, _name_b, nil), do: false

  defp shapes_match?(shapes, name_a, name_b, {shape_a, shape_b}) do
    Keyword.get(shapes, name_a, shape_a) == shape_a and
      Keyword.get(shapes, name_b, shape_b) == shape_b
  end

  defp swap(nil), do: nil
  defp swap({a, b}), do: {b, a}
end
