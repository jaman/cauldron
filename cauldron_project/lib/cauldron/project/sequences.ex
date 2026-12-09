defmodule Cauldron.Project.Sequences do
  @moduledoc """
  Running sequences (`Cauldron.Sequence`) and conversations (`Cauldron.Talk`) in the
  world value. A running sequence is data — the steps it is on and what it waits for —
  so a save keeps it and a replay runs it the same way.

  Each tick a sequence goes on from where it waits, as far as its next wait: some
  seconds, a key, a condition, a thing arriving, a line read, an animation or motion
  ending, a conversation ending, or the branches of `together` all ending. A line on
  screen goes on when a player presses the dialogue key (`Cauldron.Project`'s
  `dialogue`); a choice moves with the dialogue's up and down keys.
  """

  alias Cauldron.Project.{Motions, Movement, Scenes, World}
  alias Cauldron.Rules.Actions

  @arrived 0.05

  @doc "`world` with `sequence` started, on `thing` or (`nil`) the scene; one already running on it starts again."
  @spec start(World.t(), module(), map() | nil) :: World.t()
  def start(world, sequence, thing) do
    target = thing && thing.id
    world = stop_where(world, &(&1.module == sequence and &1.thing == target))
    {world, _run} = spawn_run(world, sequence, target, sequence.__cauldron__(:program), nil)
    world
  end

  @doc "`world` with every run of `sequence` stopped where it is."
  @spec stop(World.t(), module()) :: World.t()
  def stop(world, sequence), do: stop_where(world, &(&1.module == sequence))

  @doc "Whether a sequence that holds the players is running."
  @spec holding?(World.t()) :: boolean()
  def holding?(world), do: Enum.any?(world.sequences, & &1.module.__cauldron__(:holds_players))

  @doc "`world` with conversation `talk` on screen from `line` (its first when `nil`)."
  @spec converse(World.t(), module(), atom() | nil) :: World.t()
  def converse(world, talk, line), do: show(world, talk, line || talk.__cauldron__(:first))

  @doc """
  The line on screen, as `world.talk` holds it: `text` said by the thing with id
  `speaker` (`nil` for nobody), shown until world time `until`, or until a player
  answers it when `until` is `nil`.
  """
  @spec spoken(World.t(), term(), String.t(), number() | nil) :: map()
  def spoken(world, speaker, text, until),
    do: %{
      module: nil,
      line: nil,
      speaker: speaker,
      text: text,
      choices: [],
      selected: 1,
      until: until,
      since: world.tick
    }

  @doc "`world` with option `number` (from 1) of the choice on screen picked."
  @spec choose(World.t(), pos_integer()) :: World.t()
  def choose(%World{talk: %{choices: choices} = talk} = world, number) when choices != [] do
    case Enum.at(choices, number - 1) do
      nil -> world
      option -> show(world, talk.module, option.go)
    end
  end

  def choose(world, _number), do: world

  @doc "`world` with every running sequence gone on as far as its next wait, and the line on screen answered, `dt` seconds on."
  @spec step(World.t(), float()) :: World.t()
  def step(world, dt) do
    world = talk_keys(world)
    world.sequences |> Enum.map(& &1.id) |> Enum.reduce(world, &advance(&2, &1, dt))
  end

  defp stop_where(world, match?) do
    {stopped, kept} = Enum.split_with(world.sequences, match?)
    ids = stopped |> Enum.map(& &1.id) |> descendants(world.sequences)
    %{world | sequences: Enum.reject(kept, &(&1.id in ids))}
  end

  defp descendants(ids, runs) do
    children = for run <- runs, run.parent in ids, run.id not in ids, do: run.id
    if children == [], do: ids, else: descendants(ids ++ children, runs)
  end

  defp spawn_run(world, module, target, program, parent) do
    id = Map.get(world.camera, :next_run, 1)

    run = %{
      id: id,
      module: module,
      thing: target,
      frames: [%{program: program, pc: 0, left: 1}],
      wait: nil,
      parent: parent
    }

    world = %{
      world
      | sequences: world.sequences ++ [run],
        camera: Map.put(world.camera, :next_run, id + 1)
    }

    {go_on(world, id), run}
  end

  defp advance(world, id, dt) do
    case find(world, id) do
      nil -> world
      %{wait: nil} -> go_on(world, id)
      %{wait: wait} = run -> waited(progress(world, run, wait, dt), id)
    end
  end

  defp waited({true, world}, id), do: go_on(put(world, %{find(world, id) | wait: nil}), id)
  defp waited({false, world}, _id), do: world

  defp go_on(world, id) do
    case find(world, id) do
      nil -> world
      run -> execute(world, run)
    end
  end

  defp execute(world, %{frames: []} = run), do: finish(world, run)

  defp execute(world, %{frames: [frame | outer]} = run) do
    case Enum.at(frame.program, frame.pc) do
      nil when frame.left > 1 ->
        execute(world, %{run | frames: [%{frame | pc: 0, left: frame.left - 1} | outer]})

      nil ->
        execute(world, %{run | frames: outer})

      instruction ->
        instruction(world, %{run | frames: [%{frame | pc: frame.pc + 1} | outer]}, instruction)
    end
  end

  defp instruction(world, run, {:act, index}) do
    {world, _matched} = run.module.__cauldron_rule__(index, put(world, run), bindings(world, run))

    case find(world, run.id) do
      nil -> world
      current -> execute(world, current)
    end
  end

  defp instruction(world, run, {:if, index, then_program, else_program}) do
    {holds, world} = run.module.__cauldron_value__(index, world, bindings(world, run))
    program = if holds, do: then_program, else: else_program
    execute(world, %{run | frames: [%{program: program, pc: 0, left: 1} | run.frames]})
  end

  defp instruction(world, run, {:repeat, count, body}),
    do: execute(world, %{run | frames: [%{program: body, pc: 0, left: count} | run.frames]})

  defp instruction(world, run, {:together, branches}) do
    world = put(world, run)

    {world, ids} =
      Enum.reduce(branches, {world, []}, fn branch, {world, ids} ->
        {world, child} = spawn_run(world, run.module, run.thing, branch, run.id)
        {world, ids ++ [child.id]}
      end)

    put(world, %{find(world, run.id) | wait: {:children, ids}})
  end

  defp instruction(world, run, {:wait, name, indexes}) do
    {args, world} =
      Enum.map_reduce(indexes, world, fn index, world ->
        run.module.__cauldron_value__(index, world, bindings(world, run))
      end)

    {wait, world} = waiting(world, name, args)
    put(world, %{run | wait: wait})
  end

  defp waiting(world, :wait, [seconds]), do: {{:until_time, world.time + seconds}, world}
  defp waiting(world, :wait_for, [action]), do: {{:action, action}, world}
  defp waiting(world, :wait_until, [_holds]), do: {:condition, world}

  defp waiting(world, :move, [who, opts]) do
    thing = thing(world, who)
    target = Scenes.point(world, Keyword.fetch!(opts, :to))
    {{:move, thing && thing.id, target, Keyword.get(opts, :speed, 2.0)}, world}
  end

  defp waiting(world, :say, [who, text | rest]) do
    opts = List.first(rest) || []
    speaker = thing(world, who)
    until = if seconds = Keyword.get(opts, :seconds), do: world.time + seconds

    {:said, %{world | talk: spoken(world, speaker && speaker.id, text, until)}}
  end

  defp waiting(world, :play_animation, [who, animation]) do
    case thing(world, who) do
      nil ->
        {:nothing, world}

      thing ->
        {{:animation, thing.id, animation}, Actions.play_animation(world, thing, animation)}
    end
  end

  defp waiting(world, :converse, [talk | rest]),
    do: {:conversation, converse(world, talk, List.first(rest))}

  defp waiting(world, :play_motion, [motion | rest]) do
    target = rest |> List.first() |> then(&(&1 && thing(world, &1)))
    {{:motion, motion}, Motions.play(world, motion, target)}
  end

  defp progress(world, _run, :nothing, _dt), do: {true, world}
  defp progress(world, _run, {:until_time, at}, _dt), do: {world.time >= at, world}

  defp progress(world, _run, {:action, action}, _dt),
    do: {Enum.any?(Map.values(world.players), &MapSet.member?(&1.pressed, action)), world}

  defp progress(world, run, :condition, _dt) do
    {:wait, :wait_until, [index]} = current_instruction(run)
    {holds, world} = run.module.__cauldron_value__(index, world, bindings(world, run))
    {holds == true, world}
  end

  defp progress(world, _run, {:move, nil, _to, _speed}, _dt), do: {true, world}

  defp progress(world, _run, {:move, id, to, speed}, dt) do
    case World.thing(world, id) do
      nil -> {true, world}
      thing -> walk(world, thing, to, speed, dt)
    end
  end

  defp progress(world, _run, waiting, _dt) when waiting in [:said, :conversation],
    do: {world.talk == nil, world}

  defp progress(world, _run, {:animation, id, animation}, _dt) do
    case World.thing(world, id) do
      %{animation: ^animation, playing: true} -> {false, world}
      _other -> {true, world}
    end
  end

  defp progress(world, _run, {:motion, motion}, _dt),
    do: {not Motions.playing?(world, motion), world}

  defp progress(world, _run, {:children, ids}, _dt),
    do: {not Enum.any?(world.sequences, &(&1.id in ids)), world}

  defp walk(world, thing, {tx, ty}, speed, dt) do
    {x, y} = thing.at
    {dx, dy} = {tx - x, ty - y}
    distance = :math.sqrt(dx * dx + dy * dy)

    if distance <= @arrived do
      {true, world}
    else
      reach = min(distance, speed * dt)

      {moved, _blocked} =
        Movement.move(world, thing, {dx / distance * reach, dy / distance * reach})

      {false, World.put_thing(world, %{moved | heading: Cauldron.Math.atan2(dy, dx)})}
    end
  end

  defp current_instruction(%{frames: [%{program: program, pc: pc} | _]}),
    do: Enum.at(program, pc - 1)

  defp finish(world, run),
    do: %{world | sequences: Enum.reject(world.sequences, &(&1.id == run.id))}

  defp find(world, id), do: Enum.find(world.sequences, &(&1.id == id))

  defp put(world, run),
    do: %{world | sequences: Enum.map(world.sequences, &if(&1.id == run.id, do: run, else: &1))}

  defp bindings(_world, %{thing: nil}), do: %{self: nil}
  defp bindings(world, %{thing: id}), do: %{self: World.thing(world, id)}

  defp thing(world, %{id: id}), do: World.thing(world, id)

  defp thing(world, kind) when is_atom(kind) and kind != nil,
    do: world |> World.of_kind(kind) |> List.first()

  defp thing(_world, _other), do: nil

  defp show(world, _talk, nil), do: %{world | talk: nil}

  defp show(world, talk, name) do
    lines = talk.__cauldron__(:lines)

    case Map.fetch(lines, name) do
      {:ok, line} ->
        {text, world} = talk.__cauldron_value__(line.text, world, %{})
        speaker = if line.speaker, do: thing(world, line.speaker)

        %{
          world
          | talk: %{
              module: talk,
              line: name,
              speaker: speaker && speaker.id,
              text: text,
              choices: [],
              selected: 1,
              until: nil,
              since: world.tick
            }
        }

      :error ->
        offer(world, talk, name)
    end
  end

  defp shown_option(talk, option, {shown, world}) do
    {open, world} =
      if option.when, do: talk.__cauldron_value__(option.when, world, %{}), else: {true, world}

    if open do
      {text, world} = talk.__cauldron_value__(option.text, world, %{})
      {shown ++ [%{text: text, go: option.go}], world}
    else
      {shown, world}
    end
  end

  defp offer(world, talk, name) do
    case Map.fetch(talk.__cauldron__(:choices), name) do
      {:ok, options} ->
        {shown, world} = Enum.reduce(options, {[], world}, &shown_option(talk, &1, &2))

        previous = world.talk || %{}

        %{
          world
          | talk: %{
              module: talk,
              line: name,
              speaker: Map.get(previous, :speaker),
              text: Map.get(previous, :text, ""),
              choices: shown,
              selected: 1,
              until: nil,
              since: world.tick
            }
        }

      :error ->
        %{world | talk: nil}
    end
  end

  defp pressed_key(%{choices: []}, pressed, keys),
    do: if(MapSet.member?(pressed, keys.advance), do: :advance)

  defp pressed_key(_talk, pressed, keys),
    do: Enum.find([:up, :down, :advance], &MapSet.member?(pressed, Map.fetch!(keys, &1)))

  defp talk_key(world, %{choices: [_ | _]} = talk, :up),
    do: %{world | talk: %{talk | selected: max(1, talk.selected - 1)}}

  defp talk_key(world, %{choices: [_ | _] = choices} = talk, :down),
    do: %{world | talk: %{talk | selected: min(length(choices), talk.selected + 1)}}

  defp talk_key(world, %{choices: [_ | _]} = talk, :advance), do: choose(world, talk.selected)
  defp talk_key(world, _talk, :advance), do: answered(world)
  defp talk_key(world, _talk, _key), do: world

  defp talk_keys(%World{talk: nil} = world), do: world
  defp talk_keys(%World{talk: %{since: tick}, tick: tick} = world), do: world

  defp talk_keys(%World{talk: talk} = world) do
    keys = world.project.__cauldron__(:project).dialogue

    pressed =
      world.players |> Map.values() |> Enum.reduce(MapSet.new(), &MapSet.union(&2, &1.pressed))

    if talk.until && world.time >= talk.until,
      do: answered(world),
      else: talk_key(world, talk, pressed_key(talk, pressed, keys))
  end

  defp answered(%World{talk: %{module: nil}} = world), do: %{world | talk: nil}

  defp answered(%World{talk: %{module: talk, line: name}} = world) do
    line = Map.fetch!(talk.__cauldron__(:lines), name)

    world =
      case line.then do
        nil -> world
        index -> elem(talk.__cauldron_rule__(index, world, %{}), 0)
      end

    cond do
      line.next != nil -> show(world, talk, line.next)
      Map.has_key?(talk.__cauldron__(:choices), name) -> offer(world, talk, name)
      true -> %{world | talk: nil}
    end
  end
end
