defmodule Cauldron.Project.Recording do
  @moduledoc """
  A recorded play-through of a project, run again against the current code: the world it
  starts from (a new game, or `:from`, a world as it stood when recording began), the
  inputs each player gave and at which tick, the world's checksum after every tick, and
  checks that must hold.

      recording = Cauldron.Project.Recording.record(Emberwick, inputs, seconds: 60, checks: checks)
      Cauldron.Project.Recording.write!(recording, "test/recordings/evening.terms")
      Cauldron.Project.Recording.run(Cauldron.Project.Recording.read!("test/recordings/evening.terms"))
      #=> :ok

  Inputs are `{tick, player, held}`: from that tick on, `player` holds the actions in
  `held`. A check is `{when, expression}`, a rule expression in the game's words as
  `Cauldron.Project.Check` reads it (`{:end, "game.score == 300"}`), or `{when, module,
  function}`, where `module.function(world)` must be true. `when` is a tick, `:end` for
  the last tick, or `:always` for every tick. `run/1` reports the first tick
  where the world differs from the recorded checksum, and every check that failed;
  `differs_at/1` gives that tick, and `trace_at/2` what the current code ran there
  (`Cauldron.Project.Trace`).

  A recording made from play in a running world (`from_play/5`) holds the inputs its
  players gave and the edits made to the world while it played, as notes in its replay
  (`Cauldron.World.update/3` with `{:edit, edit}`); players who join or leave while it
  records are not part of it. An edit is `:restart_scene`, `:restart_game`,
  `{:go_to, scene}`, `{:add_robot, name, skill}` or `{:remove_robot, name}`, and applies
  before the inputs of its tick.
  """

  alias Cauldron.Project.{Check, Runtime, Trace, World}
  alias Cauldron.Rules.Actions

  @enforce_keys [:project, :seconds, :inputs]
  defstruct [
    :project,
    :seconds,
    :inputs,
    seed: nil,
    checks: [],
    checksums: %{},
    players: ["one"],
    from: nil,
    edits: []
  ]

  @type at :: :always | :end | non_neg_integer()
  @type edit ::
          :restart_scene
          | :restart_game
          | {:go_to, module()}
          | {:add_robot, String.t(), number()}
          | {:remove_robot, String.t()}
  @type check :: {at(), String.t()} | {at(), module(), atom()}
  @type t :: %__MODULE__{
          project: module(),
          seconds: number(),
          inputs: [{non_neg_integer(), term(), [atom()]}],
          seed: integer() | nil,
          checks: [check()],
          checksums: %{non_neg_integer() => integer()},
          players: [term()],
          from: World.t() | nil,
          edits: [{non_neg_integer(), edit()}]
        }

  @doc """
  A recording of `project` played for `:seconds` with `inputs`, its checksums taken as it
  runs. Options: `:seconds`, `:checks`, `:seed` and `:players` (the players who join a new
  game), or `:from`, the world to start from, with its players in it, and `:edits`,
  `{tick, edit}` each.
  """
  @spec record(module(), [{non_neg_integer(), term(), [atom()]}], keyword()) :: t()
  def record(project, inputs, opts) do
    recording = %__MODULE__{
      project: project,
      seconds: Keyword.fetch!(opts, :seconds),
      inputs: inputs,
      seed: Keyword.get(opts, :seed),
      checks: Keyword.get(opts, :checks, []),
      players: Keyword.get(opts, :players, ["one"]),
      from: opts |> Keyword.get(:from) |> started(),
      edits: Keyword.get(opts, :edits, [])
    }

    {checksums, _failures} = play(recording)
    %{recording | checksums: checksums}
  end

  @doc "Runs `recording` against the current code: `:ok`, or `{:error, problems}` naming the first tick it differs at and each check that failed."
  @spec run(t()) :: :ok | {:error, [String.t()]}
  def run(%__MODULE__{} = recording) do
    {checksums, failures} = play(recording)

    differs =
      case first_difference(recording, checksums) do
        nil -> []
        tick -> ["the world differs from the recording at tick #{tick}"]
      end

    case differs ++ failures do
      [] -> :ok
      problems -> {:error, problems}
    end
  end

  @doc "The first tick at which the current code's world differs from the recording's, or `nil`."
  @spec differs_at(t()) :: non_neg_integer() | nil
  def differs_at(%__MODULE__{} = recording) do
    {checksums, _failures} = play(recording)
    first_difference(recording, checksums)
  end

  @doc "What the current code ran at tick `at` of `recording`: the rules, as `Cauldron.Project.Trace.rules/1` gives them."
  @spec trace_at(t(), non_neg_integer()) :: [Trace.rule()]
  def trace_at(%__MODULE__{} = recording, at) do
    inputs = Enum.group_by(recording.inputs, &elem(&1, 0))
    before = Enum.reduce(0..(at - 1)//1, start(recording), &ticked(recording, &2, &1, inputs))
    recording |> ticked(Trace.on(before), at, inputs) |> Trace.rules()
  end

  @doc """
  A recording of the play in a running world of `project` from step `start_step`, when
  its world was `start_world`, to the end of `replay` (`Cauldron.World.replay/1`): every
  input its players gave since and every edit noted, as `record/3` takes them. Options:
  `:checks`.
  """
  @spec from_play(module(), World.t(), non_neg_integer(), Cauldron.Replay.t(), keyword()) :: t()
  def from_play(project, start_world, start_step, replay, opts \\ []) do
    rate = project.__cauldron__(:project).tick_rate

    inputs =
      for {tick, {:input, player, input}} <- Cauldron.Replay.entries(replay),
          tick >= start_step,
          do: {tick - start_step, player, input |> Map.get(:held, MapSet.new()) |> Enum.sort()}

    edits =
      for {tick, {:note, {:edit, edit}}} <- Cauldron.Replay.entries(replay),
          tick >= start_step,
          do: {tick - start_step, edit}

    record(project, inputs,
      seconds: (replay.steps - start_step) / rate,
      from: start_world,
      checks: Keyword.get(opts, :checks, []),
      edits: edits
    )
  end

  @doc "Writes `recording` to `path`."
  @spec write!(t(), Path.t()) :: :ok
  def write!(recording, path) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, :erlang.term_to_binary(recording))
  end

  @doc "Reads a recording `write!/2` wrote to `path`, whether or not the project's modules are loaded yet; fields a recording was written without take their defaults. The file is the project's own, trusted as its source is."
  @spec read!(Path.t()) :: t()
  def read!(path) do
    written = path |> File.read!() |> :erlang.binary_to_term()
    struct(__MODULE__, Map.from_struct(written))
  end

  defp play(recording) do
    rate = recording.project.__cauldron__(:project).tick_rate
    ticks = round(recording.seconds * rate)
    inputs = Enum.group_by(recording.inputs, &elem(&1, 0))

    {checks, unreadable} = checks(recording)
    last = ticks - 1

    {_world, checksums, failures} =
      Enum.reduce(0..last//1, {start(recording), %{}, []}, fn tick, {world, sums, failures} ->
        world = ticked(recording, world, tick, inputs)

        {world, Map.put(sums, tick, recording.project.checksum(world)),
         failures ++ failed(checks, world, tick, last)}
      end)

    {checksums, unreadable ++ Enum.uniq(failures)}
  end

  defp start(%__MODULE__{from: nil} = recording) do
    project = recording.project
    opts = if recording.seed, do: [seed: recording.seed], else: []

    Enum.reduce(recording.players, project.init(opts), fn id, world ->
      {:ok, world} = project.join(world, id, %{username: to_string(id)})
      world
    end)
  end

  defp start(%__MODULE__{from: from}), do: from

  defp ticked(recording, world, tick, inputs) do
    project = recording.project
    rate = project.__cauldron__(:project).tick_rate

    world =
      for({at, edit} <- recording.edits, at == tick, do: edit)
      |> Enum.reduce(world, &edited(&2, &1))

    world =
      inputs
      |> Map.get(tick, [])
      |> Enum.reduce(world, fn {_tick, player, held}, world ->
        project.handle_input(world, player, %{held: MapSet.new(held), aim: nil})
      end)

    {_events, world} = world |> project.step(1 / rate) |> project.drain_events()
    world
  end

  defp edited(world, :restart_scene), do: Actions.restart_scene(world)
  defp edited(world, :restart_game), do: Runtime.restart(world)
  defp edited(world, {:go_to, scene}), do: Actions.go_to_scene(world, scene)
  defp edited(world, {:add_robot, name, skill}), do: Actions.add_robot(world, name, skill)
  defp edited(world, {:remove_robot, name}), do: Runtime.leave(world, {:robot, name})

  defp started(nil), do: nil
  defp started(%World{} = world), do: %World{world | physics: nil, trace: nil, events: []}

  defp first_difference(recording, checksums) do
    recording.checksums
    |> Enum.sort()
    |> Enum.find_value(fn {tick, sum} -> if Map.get(checksums, tick) != sum, do: tick end)
  end

  defp checks(recording) do
    {readable, unreadable} =
      recording.checks
      |> Enum.map(&check(recording.project, &1))
      |> Enum.split_with(&match?({:ok, _at, _check}, &1))

    {Enum.map(readable, fn {:ok, at, check} -> {at, check} end),
     Enum.map(unreadable, fn {:error, message} -> message end)}
  end

  defp check(project, {at, source}) when is_binary(source) do
    case Check.compile(project, source) do
      {:ok, check} -> {:ok, at, check}
      {:error, message} -> {:error, "the check `#{source}` does not read: #{message}"}
    end
  end

  defp check(_project, {at, module, function}), do: {:ok, at, {module, function}}

  defp failed(checks, %World{} = world, tick, last) do
    for {at, check} <- checks,
        due?(at, tick, last),
        problem = problem(check, world),
        problem != nil,
        do: "#{problem} at tick #{tick}"
  end

  defp due?(:always, _tick, _last), do: true
  defp due?(:end, tick, last), do: tick == last
  defp due?(at, tick, _last), do: at == tick

  defp problem(%Check{} = check, world) do
    case Check.run(check, world) do
      :holds -> nil
      {:fails, value} -> "`#{check.source}` was #{inspect(value, limit: 6)}"
      {:raises, message} -> "`#{check.source}` raised #{message}"
    end
  end

  defp problem({module, function}, world) do
    if apply(module, function, [world]) == true,
      do: nil,
      else: "#{inspect(module)}.#{function} failed"
  end
end
