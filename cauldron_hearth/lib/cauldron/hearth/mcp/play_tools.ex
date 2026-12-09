defmodule Cauldron.Hearth.Mcp.PlayTools do
  @moduledoc """
  The MCP tools that play the game running in the editor (`Cauldron.Hearth.Running`):
  its controls, a look at its world, seats that hold actions, the trace, rewinding,
  recordings and checks. A recording an agent starts is kept by the game's root until it
  is saved.

  `call/3` takes a tool's name, its arguments and `%{doc, game}`, and gives `{:ok, data}`
  or `{:error, message}`. `Cauldron.Hearth.Mcp.Tools` lists them.
  """

  alias Cauldron.Hearth.Running

  @recordings Cauldron.Hearth.Mcp.Recordings

  @doc "Runs play tool `name` with `args` against `context`."
  @spec call(String.t(), map(), %{doc: GenServer.server(), game: Cauldron.Hearth.Game.t()}) ::
          {:ok, term()} | {:error, String.t()}
  def call("play", %{"action" => action} = args, %{game: game}), do: play(game, action, args)

  def call("look", _args, %{game: game}) do
    case Running.look(game) do
      nil ->
        {:error, "the game is not running: seat a player to start it"}

      world ->
        {:ok,
         Map.merge(world, %{
           paused: Running.paused?(game),
           kept: Running.history(game),
           seats: Running.seats(game)
         })}
    end
  end

  def call("seat", %{"player" => player}, %{game: game}) do
    case Running.seat(game, player) do
      {:ok, _pid} -> {:ok, "#{player} is seated"}
      {:error, reason} -> {:error, "#{player} could not be seated: #{inspect(reason)}"}
    end
  end

  def call("hold", %{"player" => player, "actions" => actions}, %{game: game})
      when is_list(actions),
      do: refused(Running.hold(game, player, Enum.map(actions, &String.to_atom/1)))

  def call("unseat", %{"player" => player}, %{game: game}),
    do: refused(Running.unseat(game, player))

  def call("trace", %{"on" => on}, %{game: game}) when is_boolean(on),
    do: refused(Running.trace(game, on))

  def call("traced", args, %{game: game}), do: {:ok, Running.traced(game, Map.get(args, "tick"))}
  def call("rewind", %{"tick" => tick}, %{game: game}), do: refused(Running.rewind_to(game, tick))

  def call("rewind", %{"seconds" => seconds}, %{game: game}) do
    case Running.rewind(game, seconds) do
      {:ok, tick} -> {:ok, %{tick: tick}}
      {:error, reason} -> {:error, words(reason)}
    end
  end

  def call("record", _args, %{game: game}) do
    case Running.record(game) do
      {:ok, start} ->
        Agent.update(@recordings, &Map.put(&1, game.root, start))
        {:ok, %{from_tick: start.step}}

      {:error, reason} ->
        {:error, words(reason)}
    end
  end

  def call("save_recording", %{"name" => name} = args, %{game: game}) do
    with {:ok, start} <- started(game),
         {:ok, checks} <-
           Running.read_checks(game, args |> Map.get("checks", []) |> Enum.join("\n")),
         {:ok, path, result} <- Running.save_recording(game, start, name, checks) do
      Agent.update(@recordings, &Map.delete(&1, game.root))
      {:ok, %{path: Path.relative_to(path, game.root), result: result}}
    end
  end

  def call("run_recordings", _args, %{game: game}) do
    {:ok,
     Enum.map(Running.run_recordings(game), &%{&1 | path: Path.relative_to(&1.path, game.root)})}
  end

  def call("check", %{"expression" => expression}, %{game: game}),
    do: Running.check(game, expression)

  def call(name, _args, _context), do: {:error, "#{name} is missing an argument"}

  defp play(game, "pause", _args), do: refused(Running.pause(game))
  defp play(game, "resume", _args), do: refused(Running.resume(game))
  defp play(game, "step", args), do: refused(Running.step(game, Map.get(args, "ticks", 1)))
  defp play(game, "restart_scene", _args), do: refused(Running.restart_scene(game))
  defp play(game, "restart_game", _args), do: refused(Running.restart_game(game))

  defp play(game, "go_to", %{"scene" => scene}),
    do: refused(Running.go_to(game, Module.concat([scene])))

  defp play(_game, action, _args),
    do:
      {:error,
       "play takes pause, resume, step, restart_scene, restart_game or go_to with a scene, not #{action}"}

  defp started(game) do
    case Agent.get(@recordings, &Map.get(&1, game.root)) do
      nil -> {:error, "no recording was started: call record first"}
      start -> {:ok, start}
    end
  end

  defp refused(:ok), do: {:ok, "done"}
  defp refused({:error, reason}), do: {:error, words(reason)}

  defp words(:not_running), do: "the game is not running: seat a player to start it"
  defp words(:not_seated), do: "no such seat"
  defp words(:not_kept), do: "the game no longer keeps that tick"
  defp words(:no_history), do: "the game keeps no ticks"
  defp words(:shared), do: "other worlds follow this game, so it cannot be changed from here"
  defp words(reason) when is_binary(reason), do: reason
  defp words(reason), do: inspect(reason)
end
