defmodule Cauldron.Project.Things do
  @moduledoc """
  Making and destroying things: a thing's runtime keys and properties from its kind
  and the line that placed it, its abilities started, its children, its state graph
  entered, and the `made` and `destroyed` triggers fired.

      {keeper, world} = Cauldron.Project.Things.make(world, Emberwick.Keeper, %{at: {8.0, 9.0}})
  """

  alias Cauldron.{Ability, Thing}
  alias Cauldron.Project.{Assets, Fire, Runtime, States, World}

  @doc """
  A thing of `kind` made in `world` with `fields` (runtime keys, properties, and ability
  settings under each ability's short name) over its kind's: `{thing, world}`. `made`
  fires for it before this returns.
  """
  @spec make(World.t(), module(), map()) :: {Thing.t(), World.t()}
  def make(%World{} = world, kind, fields) do
    declared = kind.__cauldron__(:kind)

    abilities =
      Enum.map(declared.abilities, fn {module, settings} ->
        {module, Ability.name(module), settings}
      end)

    ability_names = Enum.map(abilities, &elem(&1, 1))
    {given_settings, fields} = Map.split(fields, ability_names)
    properties = Map.new(declared.properties, &{&1.name, &1.default})

    thing =
      world.next_id
      |> Thing.new(kind, Map.merge(properties, %{animation: animation(world, declared.look)}))
      |> Map.merge(Map.new(fields, fn {key, value} -> {key, normal(key, value)} end))

    thing =
      Enum.reduce(abilities, thing, fn {module, name, settings}, thing ->
        merged =
          Ability.settings(module, Keyword.merge(settings, Map.get(given_settings, name, [])))

        put_in(thing, [:abilities, name], module.start(thing, merged))
      end)

    world = World.put_thing(%{world | next_id: world.next_id + 1}, thing)
    world = children(world, thing, declared.children)
    world = if declared.states, do: States.enter_first(world, thing, declared.states), else: world
    thing = World.thing(world, thing.id)
    world = Fire.fire(world, {:made, thing})
    {World.reread(world, thing), world}
  end

  @doc """
  `world` with the things of each kind module in `kinds` brought up to date with that
  module as it is loaded now: a property declared since a thing was made is added at its
  default, an ability declared since is started, and an ability no longer declared is
  dropped. Values the things already hold are kept.
  """
  @spec adapt(World.t(), [module()]) :: World.t()
  def adapt(%World{} = world, kinds) do
    kinds = MapSet.new(kinds)

    Enum.reduce(world.things, world, fn {_id, thing}, world ->
      if MapSet.member?(kinds, thing.kind),
        do: World.put_thing(world, adapted(thing, thing.kind.__cauldron__(:kind))),
        else: world
    end)
  end

  @doc "`world` without `thing` and its children; `destroyed` fires for it before this returns."
  @spec destroy(World.t(), Thing.t()) :: World.t()
  def destroy(%World{} = world, %{id: id} = thing) do
    case World.thing(world, id) do
      nil ->
        world

      current ->
        world = %{world | things: Map.delete(world.things, id)}

        world = Enum.reduce(children_of(world, id), world, &destroy(&2, &1))
        Fire.fire(world, {:destroyed, Map.merge(thing, current)})
    end
  end

  @doc "The live things kept with `parent_id`."
  @spec children_of(World.t(), Thing.id()) :: [Thing.t()]
  def children_of(world, parent_id),
    do: world |> World.things() |> Enum.filter(&(&1.parent == parent_id))

  @doc "Every child put back at its offset from its parent; a child whose parent is gone is destroyed."
  @spec follow_parents(World.t()) :: World.t()
  def follow_parents(world) do
    world
    |> World.things()
    |> Enum.filter(&(&1.parent != nil))
    |> Enum.reduce(world, fn child, world ->
      case World.thing(world, child.parent) do
        nil ->
          destroy(world, child)

        %{at: {px, py}} ->
          World.update_thing(world, child.id, &%{&1 | at: offset({px, py}, child.offset)})
      end
    end)
  end

  @doc "`world` with one thing of each `per_player` kind the scene places made for `player`, where they have none."
  @spec for_player(World.t(), World.player()) :: World.t()
  def for_player(%World{} = world, player) do
    world
    |> per_player_kinds()
    |> Enum.reduce(world, fn {kind, fields}, world ->
      if Enum.any?(World.of_kind(world, kind), &(&1.player == player.id)) do
        world
      else
        {_thing, world} = make(world, kind, fields |> Map.new() |> Map.put(:player, player.id))
        world
      end
    end)
  end

  @doc "`world` without the things that belong to `player_id`."
  @spec drop_player(World.t(), term()) :: World.t()
  def drop_player(world, player_id),
    do:
      world
      |> World.things()
      |> Enum.filter(&(&1.player == player_id))
      |> Enum.reduce(world, &destroy(&2, &1))

  @doc "`world` with a computer player named `name`, which plays as `Cauldron.Robot` at `skill`."
  @spec add_robot(World.t(), String.t(), number()) :: World.t()
  def add_robot(world, name, skill) do
    {:ok, world} =
      Runtime.join(world, {:robot, name}, %{username: name, robot: skill})

    world
  end

  defp per_player_kinds(world) do
    placed =
      for layer <- world.scene.__cauldron__(:layers),
          %{kind: kind, fields: fields} <- layer.things,
          kind.__cauldron__(:kind).per_player,
          do: {kind, Keyword.put_new(fields, :layer, layer.name)}

    Enum.uniq_by(placed, &elem(&1, 0))
  end

  defp children(world, _parent, []), do: world

  defp children(world, parent, children) do
    Enum.reduce(children, world, fn %{kind: kind, fields: fields}, world ->
      at = Keyword.get(fields, :at, {0, 0})

      fields =
        fields
        |> Map.new()
        |> Map.merge(%{
          parent: parent.id,
          offset: at,
          at: offset(parent.at, at),
          layer: parent.layer
        })

      {_child, world} = make(world, kind, fields)
      world
    end)
  end

  defp offset({x, y}, {dx, dy}), do: {x + dx, y + dy}

  defp animation(_world, %{art: nil}), do: nil
  defp animation(_world, %{animation: animation}) when animation != nil, do: animation

  defp animation(world, %{art: art}), do: Assets.first_animation(world.project, art)

  defp normal(:at, {x, y}), do: {x / 1, y / 1}
  defp normal(_key, value), do: value

  defp adapted(thing, declared) do
    properties = Map.new(declared.properties, &{&1.name, &1.default})
    thing = Map.merge(properties, thing)

    abilities =
      Map.new(declared.abilities, fn {module, settings} ->
        name = Ability.name(module)

        case Map.fetch(thing.abilities, name) do
          {:ok, running} -> {name, running}
          :error -> {name, module.start(thing, Ability.settings(module, settings))}
        end
      end)

    %{thing | abilities: abilities}
  end
end
