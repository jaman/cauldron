defmodule Cauldron.Hearth.Running do
  @moduledoc """
  The game running in the editor's node: its shared world (`Cauldron.Project.Worlds`),
  registered to keep the last 20 seconds of states for rewinding and a replay of its
  input for recordings, and every control an editor has over it — pause, step, restart,
  rewind, the trace, recordings.

      :ok = Cauldron.Hearth.Running.register(game)
      Cauldron.Hearth.Running.rewind(game, 5.0)
      Cauldron.Hearth.Running.trace(game, true)
      Cauldron.Hearth.Running.traced(game)
      #=> [%{rule: "go through a door", ...}]

  A recording starts with `record/1`, which answers where it starts; the editor keeps
  that and hands it to `save_recording/4` to write the play since as a
  `Cauldron.Project.Recording` under the game's `test/recordings`, where
  `mix cauldron.project.check` runs it. Restarts and scene changes made through this
  module while it records are part of the recording. `run_recordings/1` runs every recording against
  the code now loaded; one that differs answers the first tick it differs at and what ran
  there.
  """

  alias Cauldron.Hearth.{Game, Seat}
  alias Cauldron.Project.{Check, Recording, Runtime, Trace}
  alias Cauldron.Rules.Actions

  @kept_seconds 20

  @type start :: %{step: non_neg_integer(), world: Cauldron.Project.World.t()}

  @doc "Registers the game's shared world, keeping #{@kept_seconds} seconds of states and a replay."
  @spec register(Game.t()) :: :ok
  def register(%Game{project: project}) do
    rate = project.__cauldron__(:project).tick_rate
    Cauldron.Project.Worlds.register(project, history: @kept_seconds * rate, record: true)
  end

  @doc "The game's running world, or `nil` before anyone joins."
  @spec world(Game.t()) :: pid() | nil
  def world(%Game{project: project}),
    do: Cauldron.Worlds.running(Cauldron.Project.Worlds.id(project))

  @doc "Whether the running world is paused; `nil` when none runs."
  @spec paused?(Game.t()) :: boolean() | nil
  def paused?(game), do: with_world(game, nil, &Cauldron.World.paused?/1)

  @doc "Pauses the running world."
  @spec pause(Game.t()) :: :ok
  def pause(game), do: with_world(game, :ok, &Cauldron.World.pause/1)

  @doc "Resumes the running world."
  @spec resume(Game.t()) :: :ok
  def resume(game), do: with_world(game, :ok, &Cauldron.World.resume/1)

  @doc "Runs `count` steps of the paused world, one by default."
  @spec step(Game.t(), pos_integer()) :: :ok
  def step(game, count \\ 1), do: with_world(game, :ok, &Cauldron.World.step(&1, count))

  @doc "Starts the current scene again."
  @spec restart_scene(Game.t()) :: :ok | {:error, :shared}
  def restart_scene(game), do: edit(game, &Actions.restart_scene/1, :restart_scene)

  @doc "Starts the game again from its first scene, with the players present."
  @spec restart_game(Game.t()) :: :ok | {:error, :shared}
  def restart_game(game), do: edit(game, &Runtime.restart/1, :restart_game)

  @doc "Goes to `scene`."
  @spec go_to(Game.t(), module()) :: :ok | {:error, :shared}
  def go_to(game, scene), do: edit(game, &Actions.go_to_scene(&1, scene), {:go_to, scene})

  @doc "The running world's state, or `nil`."
  @spec state(Game.t()) :: Cauldron.Project.World.t() | nil
  def state(game), do: with_world(game, nil, &Cauldron.World.snapshot/1)

  @doc "The oldest and newest steps the running world keeps, or `nil`."
  @spec history(Game.t()) :: {non_neg_integer(), non_neg_integer()} | nil
  def history(game), do: with_world(game, nil, &Cauldron.World.history/1)

  @doc """
  Puts the running world back `seconds` (or as far as it keeps), paused, a trace that was
  on staying on:
  `{:ok, step}`, or `{:error, reason}` as `Cauldron.World.rewind/2` gives it.
  """
  @spec rewind(Game.t(), number()) :: {:ok, non_neg_integer()} | {:error, term()}
  def rewind(%Game{project: project} = game, seconds) do
    rate = project.__cauldron__(:project).tick_rate

    case {world(game), history(game)} do
      {nil, _span} ->
        {:error, :not_running}

      {_world, nil} ->
        {:error, :no_history}

      {_world, {oldest, newest}} ->
        step = max(oldest, newest - round(seconds * rate))
        with :ok <- rewind_to(game, step), do: {:ok, step}
    end
  end

  @doc "Whether the game takes computer players (`players` with `robots: true`)."
  @spec robots?(Game.t()) :: boolean()
  def robots?(%Game{project: project}), do: project.__cauldron__(:project).players.robots == true

  @doc """
  Adds computer player `name` at `skill` (0 to 1) to the running world, as the rule
  action `add_robot` does; `{:error, :no_robots}` for a game that takes none.
  """
  @spec add_robot(Game.t(), String.t(), number()) :: :ok | {:error, :no_robots | :shared}
  def add_robot(game, name, skill \\ 0.5) do
    if robots?(game),
      do: edit(game, &Actions.add_robot(&1, name, skill), {:add_robot, name, skill}),
      else: {:error, :no_robots}
  end

  @doc "Takes computer player `name` out of the running world."
  @spec remove_robot(Game.t(), String.t()) :: :ok | {:error, :shared}
  def remove_robot(game, name),
    do: edit(game, &Runtime.leave(&1, {:robot, name}), {:remove_robot, name})

  @doc "The game's world, started when no one has joined it yet."
  @spec start_world(Game.t()) :: {:ok, pid()} | {:error, term()}
  def start_world(%Game{project: project}),
    do: Cauldron.Worlds.start(Cauldron.Project.Worlds.id(project))

  @doc "Seats player `id` in the game's world, starting it if need be (`Cauldron.Hearth.Seat`)."
  @spec seat(Game.t(), term()) :: {:ok, pid()} | {:error, term()}
  def seat(game, id) do
    with {:ok, world} <- start_world(game),
         do: Seat.start(world, id, %{username: to_string(id)})
  end

  @doc "Makes seat `id` hold `actions`, and nothing else, from the next tick on."
  @spec hold(Game.t(), term(), [atom()]) :: :ok | {:error, :not_seated | :not_running}
  def hold(game, id, actions),
    do: with_world(game, {:error, :not_running}, &Seat.hold(&1, id, actions))

  @doc "Takes seat `id` out of the game's world."
  @spec unseat(Game.t(), term()) :: :ok | {:error, :not_seated | :not_running}
  def unseat(game, id), do: with_world(game, {:error, :not_running}, &Seat.stop(&1, id))

  @doc "The ids of the seats in the game's world."
  @spec seats(Game.t()) :: [term()]
  def seats(game), do: with_world(game, [], &Seat.seated/1)

  @doc """
  The running world as plain data: its scene, tick, globals, players, and each thing's
  id, kind, place, state and properties; `nil` when none runs.
  """
  @spec look(Game.t()) :: map() | nil
  def look(game),
    do: with_world(game, nil, &Cauldron.World.read(&1, fn state -> summary(state) end))

  @doc """
  The value of rule expression `source` in the running world now
  (`Cauldron.Project.Check`): `{:ok, value}`, or `{:error, message}` when it does not
  read, raises, or nothing runs.
  """
  @spec check(Game.t(), String.t()) :: {:ok, term()} | {:error, String.t()}
  def check(%Game{project: project} = game, source) do
    with {:ok, check} <- Check.compile(project, source) do
      with_world(game, {:error, "the game is not running"}, fn world ->
        world |> Cauldron.World.read(&Check.value(check, &1)) |> checked()
      end)
    end
  end

  defp checked({:ok, value}), do: {:ok, value}
  defp checked({:raises, message}), do: {:error, "it raised #{message}"}

  @doc "Whether the running world keeps a trace; `false` when none runs."
  @spec tracing?(Game.t()) :: boolean()
  def tracing?(game),
    do: with_world(game, false, &Cauldron.World.read(&1, fn state -> state.trace != nil end))

  @doc "Turns the running world's trace on (`true`) or off."
  @spec trace(Game.t(), boolean()) :: :ok | {:error, :shared}
  def trace(game, true), do: update(game, &Trace.on/1)
  def trace(game, false), do: update(game, &Trace.off/1)

  @doc "The rules the running world's last tick ran, or those of the kept `step`; `[]` with the trace off."
  @spec traced(Game.t(), non_neg_integer() | nil) :: [Trace.rule()]
  def traced(game, step \\ nil)

  def traced(game, nil) do
    case state(game) do
      nil -> []
      world -> Trace.rules(world)
    end
  end

  def traced(game, step) do
    with world when world != nil <- world(game),
         {:ok, kept} <- Cauldron.World.kept(world, step) do
      Trace.rules(kept)
    else
      _none -> []
    end
  end

  @doc "Starts a recording at the running world's current step: where it starts, for `save_recording/4`."
  @spec record(Game.t()) :: {:ok, start()} | {:error, :not_running}
  def record(game) do
    case world(game) do
      nil ->
        {:error, :not_running}

      world ->
        {_oldest, newest} = Cauldron.World.history(world) || {0, 0}
        {:ok, %{step: newest, world: Cauldron.World.snapshot(world)}}
    end
  end

  @doc """
  Writes the play since `start` as recording `name` (a file name without extension) under
  the game's `test/recordings`, with `checks` (`Cauldron.Project.Recording`'s, or the
  lines `read_checks/2` reads), and runs it: the path and the run's result.
  `{:error, message}` for a name that is not a plain file name, a check that does not
  read, or no running world.
  """
  @spec save_recording(Game.t(), start(), String.t(), [Recording.check()]) ::
          {:ok, Path.t(), :ok | {:error, [String.t()]}} | {:error, String.t()}
  def save_recording(%Game{} = game, start, name, checks \\ []) do
    with :ok <- file_name(name),
         {:ok, replay} <- replay(game),
         :ok <- since(replay, start) do
      recording =
        Recording.from_play(game.project, start.world, start.step, replay, checks: checks)

      path = Path.join([game.root, "test", "recordings", name <> ".terms"])
      Recording.write!(recording, path)
      {:ok, path, Recording.run(recording)}
    end
  end

  @doc """
  The checks written in `text`, one a line, for `game`: `end: expression` holds after the
  last tick, `always: expression` after every tick, `tick 120: expression` after tick
  120. Each expression is a rule expression (`Cauldron.Project.Check`). `{:error,
  message}` names the first line that does not read.
  """
  @spec read_checks(Game.t(), String.t()) :: {:ok, [Recording.check()]} | {:error, String.t()}
  def read_checks(%Game{project: project}, text) do
    text
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.reject(fn {line, _number} -> String.trim(line) == "" end)
    |> Enum.reduce_while({:ok, []}, fn {line, number}, {:ok, checks} ->
      case read_check(project, String.trim(line)) do
        {:ok, check} -> {:cont, {:ok, checks ++ [check]}}
        {:error, message} -> {:halt, {:error, "check line #{number}: #{message}"}}
      end
    end)
  end

  @doc "Each kept step at which a rule ran to its end, oldest first, with those rules (`Cauldron.Project.Trace.ran/1`)."
  @spec timeline(Game.t()) :: [{non_neg_integer(), [map()]}]
  def timeline(game) do
    with_world(game, [], fn world ->
      world
      |> Cauldron.World.across_kept(&Trace.ran/1)
      |> Enum.reject(fn {_step, ran} -> ran == [] end)
    end)
  end

  @doc "Puts the running world back to kept `step`, paused. A trace that was on stays on."
  @spec rewind_to(Game.t(), non_neg_integer()) :: :ok | {:error, term()}
  def rewind_to(game, step) do
    tracing = tracing?(game)

    with :ok <- with_world(game, {:error, :not_running}, &Cauldron.World.rewind(&1, step)) do
      if tracing, do: trace(game, true), else: :ok
    end
  end

  @doc """
  Runs every recording under the game's `test/recordings` against the code loaded now:
  for each, its path, `:ok` or its problems, and for one that differs the first tick it
  differs at and what ran there.
  """
  @spec run_recordings(Game.t()) :: [map()]
  def run_recordings(%Game{root: root}) do
    root
    |> Path.join("test/recordings/*.terms")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.map(&recording_result/1)
  end

  defp recording_result(path) do
    recording = Recording.read!(path)
    outcome(path, recording, Recording.run(recording))
  end

  defp outcome(path, _recording, :ok), do: %{path: path, result: :ok, differs_at: nil, trace: []}

  defp outcome(path, recording, {:error, problems}) do
    at = Recording.differs_at(recording)
    trace = if at, do: Recording.trace_at(recording, at), else: []
    %{path: path, result: {:error, problems}, differs_at: at, trace: trace}
  end

  defp replay(game) do
    with world when world != nil <- world(game),
         replay when replay != nil <- Cauldron.World.replay(world) do
      {:ok, replay}
    else
      nil -> {:error, "the game is not running with a replay"}
    end
  end

  defp since(%Cauldron.Replay{steps: steps}, %{step: step}) when steps > step, do: :ok

  defp since(_replay, _start),
    do: {:error, "the game went back to before the recording began, or has not run since"}

  defp file_name(name) do
    if name =~ ~r/\A[A-Za-z0-9_\-]+\z/,
      do: :ok,
      else: {:error, "a recording's name is letters, digits, - and _"}
  end

  defp read_check(project, line) do
    with [at, source] <- String.split(line, ":", parts: 2),
         {:ok, at} <- check_at(String.trim(at)),
         source = String.trim(source),
         {:ok, _check} <- Check.compile(project, source) do
      {:ok, {at, source}}
    else
      {:error, message} -> {:error, message}
      _other -> {:error, "write `end:`, `always:` or `tick N:` before the expression"}
    end
  end

  defp check_at("end"), do: {:ok, :end}
  defp check_at("always"), do: {:ok, :always}

  defp check_at("tick " <> tick) do
    case Integer.parse(String.trim(tick)) do
      {tick, ""} when tick >= 0 -> {:ok, tick}
      _other -> {:error, "`tick` takes a whole number"}
    end
  end

  defp check_at(_other), do: :error

  defp summary(%Cauldron.Project.World{} = world) do
    %{
      scene: world.scene,
      tick: world.tick,
      time: world.time,
      game: world.game,
      players: Map.keys(world.players),
      things:
        for thing <- Cauldron.Project.World.things(world) do
          %{
            id: thing.id,
            kind: thing.kind,
            at: thing.at,
            state: Map.get(thing, :state),
            player: Map.get(thing, :player),
            props: Map.drop(thing, Cauldron.Thing.reserved())
          }
        end
    }
  end

  defp update(game, fun), do: with_world(game, :ok, &Cauldron.World.update(&1, fun))

  defp edit(game, fun, edit),
    do: with_world(game, :ok, &Cauldron.World.update(&1, fun, {:edit, edit}))

  defp with_world(game, none, fun) do
    case world(game) do
      nil -> none
      world -> fun.(world)
    end
  end
end
