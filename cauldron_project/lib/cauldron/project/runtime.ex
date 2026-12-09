defmodule Cauldron.Project.Runtime do
  @moduledoc """
  The `Cauldron.Game` a project is: its world value (`Cauldron.Project.World`) made,
  joined, given input and stepped. `use Cauldron.Project` delegates every callback here.

  ## One tick, in order

    1. `scene_starts` fires, when the scene has just been entered.
    2. Inputs pressed and released since the last tick fire their triggers, per player
       in the order they joined, actions in the order the project declares them.
    3. Rules with no trigger run, and `becomes` rules whose expression turned true: the
       project's rules modules, then the scene's, then each kind's for each of its
       things in creation order.
    4. Timers count down and fire `timer_done`; `every` rules whose time came run;
       `later` blocks that are due run; running sequences and motions advance; signals
       raised fire.
    5. Abilities step, per thing in creation order, per ability in the kind's order;
       things with mass then move together as rigid bodies (`Cauldron.Project.Physics`);
       children are put back beside their parents.
    6. Touches are found: `touch_starts` fires for each pair of things, or of named
       shapes, that overlap now and did not last tick, and `touch_ends` for each that
       stopped.
    7. States advance and take their transitions; animations advance, and
       `animation_ends` fires.
    8. Music time advances; `beat`, `bar` and `marker` fire for those passed.
    9. A scene change asked for happens; a saved game asked for is loaded.
   10. The tick's events wait for the clients (`drain/1`).

  A thing destroyed during the tick is gone at once: no generator binds it again, and
  `destroyed` fired when `destroy` ran. A world whose round has ended
  (`Cauldron.Rules.Actions.end_round/3`) stops stepping; the first player to join it
  once every player has left starts its scene again, the globals at their defaults.
  """

  alias Cauldron.Presses
  alias Cauldron.Rules.Run

  alias Cauldron.Project.{
    Animation,
    Assets,
    Effects,
    Fire,
    Menus,
    Motions,
    Music,
    Physics,
    Saving,
    Scenes,
    Sequences,
    States,
    Things,
    Touches,
    Trace,
    World
  }

  @doc "A world of `project` in its start scene. Options: `:seed`, `:scene` (a scene to start in instead)."
  @spec init(module(), keyword()) :: World.t()
  def init(project, opts) do
    Assets.install(project)
    declared = project.__cauldron__(:project)

    world = World.new(project, seed: Keyword.get(opts, :seed, declared.seed))

    %{world | groups_off: groups_off(project)}
    |> Scenes.enter(Keyword.get(opts, :scene, declared.start), [])
  end

  @doc "`world` with player `id` in it; `{:error, :full}` when the project's players are all here."
  @spec join(World.t(), term(), map()) :: {:ok, World.t()} | {:error, :full}
  def join(%World{} = world, id, props) do
    declared = world.project.__cauldron__(:project)
    humans = world.players |> Map.values() |> Enum.count(&(&1.robot == nil))
    robot = Map.get(props, :robot)

    cond do
      Map.has_key?(world.players, id) ->
        {:ok, world}

      robot == nil and humans >= declared.players.count ->
        {:error, :full}

      true ->
        player = player(world, id, props, declared)
        world = %{world | players: Map.put(world.players, id, player)}

        world =
          if world.outcome && humans == 0,
            do: restart(world),
            else: Things.for_player(world, player)

        world = World.event(world, Cauldron.Audio.ambience(Scenes.ambience(world.scene)))

        {:ok, Fire.fire(world, {:player_joins, player})}
    end
  end

  @doc "`world` without player `id` and the things that belong to them."
  @spec leave(World.t(), term()) :: World.t()
  def leave(%World{} = world, id) do
    case Map.fetch(world.players, id) do
      {:ok, player} ->
        world = Fire.fire(world, {:player_leaves, player})
        world = Things.drop_player(world, id)
        %{world | players: Map.delete(world.players, id)}

      :error ->
        world
    end
  end

  @doc "`world` with player `id`'s latest input: held actions, where they point (in tiles), how hard a stick pushes, the eye's heading, and whether the heading is where the player looks (`:looking`)."
  @spec input(World.t(), term(), map()) :: World.t()
  def input(%World{} = world, id, input) do
    case Map.fetch(world.players, id) do
      {:ok, player} ->
        updated = %{
          player
          | held: Map.get(input, :held, player.held),
            aim: Map.get(input, :aim, player.aim),
            strength: Map.get(input, :strength, player.strength),
            heading: Map.get(input, :heading),
            looking: Map.get(input, :looking, false)
        }

        %{world | players: Map.put(world.players, id, updated)}

      :error ->
        world
    end
  end

  @doc "`world` stepped one tick of `dt` seconds."
  @spec step(World.t(), float()) :: World.t()
  def step(%World{outcome: outcome} = world, _dt) when outcome != nil, do: world

  def step(%World{} = world, dt) do
    world
    |> Trace.fresh()
    |> starting()
    |> inputs()
    |> Fire.tick()
    |> timed(dt)
    |> abilities(dt)
    |> Physics.step(dt)
    |> Things.follow_parents()
    |> Touches.step()
    |> States.step(dt)
    |> Animation.step(dt)
    |> Music.step(dt)
    |> signals()
    |> Effects.step(dt)
    |> scene_change()
    |> Saving.pending()
    |> settle(dt)
  end

  @doc "The tick's events for the clients, and the world without them."
  @spec drain(World.t()) :: {[term()], World.t()}
  def drain(%World{events: events} = world), do: {Enum.reverse(events), %{world | events: []}}

  @doc "What two machines compare to know their worlds agree: the things, the globals, the random numbers and the tick."
  @spec checksum(World.t()) :: integer()
  def checksum(%World{} = world),
    do: :erlang.phash2({world.tick, world.things, world.game, world.rng})

  @doc "`world` with its scene entered again and its round's end forgotten."
  @spec restart(World.t()) :: World.t()
  def restart(%World{} = world) do
    world = %{
      world
      | outcome: nil,
        game: World.new(world.project).game,
        groups_off: groups_off(world.project)
    }

    Scenes.enter(%{world | things: %{}}, world.project.__cauldron__(:project).start, [])
  end

  defp groups_off(project) do
    modules =
      project.__cauldron__(:project).rules ++
        Enum.flat_map(Assets.scenes(project), & &1.__cauldron__(:rules))

    for module <- Enum.uniq(modules),
        {group, false} <- module.__cauldron__(:groups),
        into: MapSet.new(),
        do: group
  end

  defp player(world, id, props, declared) do
    %{
      id: id,
      name: props |> Map.get(:username, to_string(inspect(id))) |> to_string(),
      held: MapSet.new(),
      presses: Presses.new(),
      pressed: MapSet.new(),
      released: MapSet.new(),
      aim: nil,
      strength: %{},
      heading: nil,
      looking: false,
      joined: map_size(world.players) + world.tick * 1000,
      robot: Map.get(props, :robot),
      globals: Map.new(declared.player_globals, &{&1.name, &1.default})
    }
  end

  defp starting(%World{starting: true} = world),
    do: Fire.fire(%{world | starting: false}, :scene_starts)

  defp starting(world), do: world

  defp inputs(world) do
    actions = Enum.map(world.project.__cauldron__(:project).actions, & &1.name)

    world
    |> World.players()
    |> Enum.reduce(world, &player_inputs(&2, &1, actions))
  end

  defp player_inputs(world, player, actions) do
    pressed = Presses.pressed(player.presses, player.held)
    released = Presses.released(player.presses, player.held)
    current = %{player | pressed: pressed, released: released}
    world = %{world | players: Map.put(world.players, player.id, current)}
    {world, pressed} = menu_keys(world, Menus.open(world), pressed)
    pressed = if Sequences.holding?(world), do: MapSet.new(), else: pressed

    world
    |> fire_held(actions, pressed, &{:pressed, &1, current})
    |> fire_held(actions, released, &{:released, &1, current})
  end

  defp menu_keys(world, nil, pressed), do: {world, pressed}

  defp menu_keys(world, menu, pressed),
    do:
      {Menus.keys(world, menu, pressed),
       MapSet.difference(pressed, MapSet.new(Menus.taken(world, menu)))}

  defp fire_held(world, actions, held, event) do
    Enum.reduce(actions, world, fn action, world ->
      if MapSet.member?(held, action), do: Fire.fire(world, event.(action)), else: world
    end)
  end

  defp timed(world, dt) do
    world
    |> timers(dt)
    |> Fire.every(dt)
    |> laters()
    |> Sequences.step(dt)
    |> Motions.step(dt)
    |> signals()
  end

  defp timers(world, dt) do
    {done, running} =
      world.schedule.timers
      |> Enum.map(fn {name, left} -> {name, left - dt} end)
      |> Enum.split_with(fn {_name, left} -> left <= 0 end)

    world = %{world | schedule: %{world.schedule | timers: Map.new(running)}}

    done
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.reduce(world, &Fire.fire(&2, {:timer_done, &1}))
  end

  defp laters(world) do
    {due, waiting} = Enum.split_with(world.schedule.later, &(&1.due <= world.time))
    world = %{world | schedule: %{world.schedule | later: waiting}}

    Enum.reduce(due, world, fn block, world ->
      bindings = Run.restore(world, block.captured)
      block.module.__cauldron_later__(block.index, world, bindings)
    end)
  end

  defp signals(%World{signals: []} = world), do: world

  defp signals(%World{signals: [name | rest]} = world),
    do: %{world | signals: rest} |> Fire.fire({:signal, name}) |> signals()

  defp abilities(world, dt) do
    if Effects.holding?(world) do
      world
    else
      world
      |> World.things()
      |> Enum.filter(&(&1.kind != nil and &1.abilities != %{}))
      |> Enum.reduce(world, &step_abilities(&2, &1, dt))
    end
  end

  defp step_abilities(world, thing, dt) do
    Enum.reduce(thing.kind.__cauldron__(:kind).abilities, world, fn {module, _settings}, world ->
      case World.thing(world, thing.id) do
        nil -> world
        current -> step_ability(world, current, module, dt)
      end
    end)
  end

  defp step_ability(world, thing, module, dt) do
    name = Cauldron.Ability.name(module)
    state = Map.get(thing.abilities, name)
    {stepped, state} = module.step(thing, state, dt, world)
    stepped = put_in(stepped, [:abilities, name], state)
    world = World.put_thing(world, stepped)

    if function_exported?(module, :act, 3), do: module.act(world, stepped, state), else: world
  end

  defp scene_change(%World{next_scene: nil} = world), do: world

  defp scene_change(%World{next_scene: {scene, opts}} = world) do
    world = %{world | next_scene: nil}

    if Keyword.get(opts, :restart),
      do: Scenes.enter(%{world | things: %{}}, scene, opts),
      else: Scenes.enter(world, scene, opts)
  end

  defp settle(world, dt) do
    players =
      Map.new(world.players, fn {id, player} ->
        {id, %{player | presses: Presses.settle(player.presses, player.held, dt)}}
      end)

    %{world | players: players, tick: world.tick + 1, time: world.time + dt}
  end
end
