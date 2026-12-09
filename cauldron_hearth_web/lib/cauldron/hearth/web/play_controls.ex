defmodule Cauldron.Hearth.Web.PlayControls do
  @moduledoc """
  The play pane's controls as the editor page runs them: pause, resume, step, the
  restarts, going to a scene, the picture, the bottom tabs, rewinding, the trace,
  recordings, and the players — how many play in the pane, robots, taking players out,
  and opening the game to the network (`Cauldron.Hearth.Web.Network`) — all on the game
  `Cauldron.Hearth.Running` runs. While the players tab is open, `tick/1` reads the
  players again every two seconds.

  `assigns/1` gives a page's starting assigns. `handle/3` takes an event named in
  `events/0` with its params and gives the socket after it. `async/3` takes what the
  work it starts with `Phoenix.LiveView.start_async/3` gives back: `:save_recording`
  and `:recordings`.
  """

  import Phoenix.Component, only: [assign: 2, assign: 3]
  import Phoenix.LiveView, only: [push_event: 3, start_async: 3]

  alias Cauldron.Hearth.{Game, Running}
  alias Cauldron.Hearth.Web.Network
  alias Phoenix.LiveView.Socket

  @events ~w(play picture go_to_scene bottom rewind trace trace_step play_from record record_cancel record_save run_recordings players_here add_robot remove_player network)
  @people_ms 2_000

  @doc "The events `handle/3` takes."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "A page's starting assigns for `game`, read from the game as it runs."
  @spec assigns(Game.t()) :: keyword()
  def assigns(%Game{project: project} = game) do
    [
      paused: Running.paused?(game) == true,
      picture: :browser,
      bottom: :problems,
      tick_rate: project.__cauldron__(:project).tick_rate,
      trace_on: Running.tracing?(game),
      kept: nil,
      trace_step: nil,
      trace: [],
      timeline: [],
      recording: nil,
      recording_error: nil,
      recording_saved: nil,
      recording_draft: %{"name" => "", "checks" => ""},
      recordings: nil,
      people: [],
      seats: project.__cauldron__(:project).players.seats,
      here: 1,
      robots?: Running.robots?(game),
      network: Network.status()
    ]
  end

  @doc "`socket` with the players read again, the next read scheduled while the players tab is open."
  @spec tick(Socket.t()) :: Socket.t()
  def tick(%{assigns: %{bottom: :players}} = socket) do
    Process.send_after(self(), :players_tick, @people_ms)
    peopled(socket)
  end

  def tick(socket), do: socket

  @doc "`socket` after play event `event` with `params`."
  @spec handle(String.t(), map(), Socket.t()) :: Socket.t()
  def handle("play", %{"do" => action}, socket),
    do: socket |> play(action) |> traced() |> focus()

  def handle("picture", %{"picture" => picture}, socket)
      when picture in ~w(browser server terminal),
      do: socket |> assign(picture: String.to_existing_atom(picture)) |> focus()

  def handle("go_to_scene", %{"scene" => ""}, socket), do: socket

  def handle("go_to_scene", %{"scene" => scene}, socket) do
    socket.assigns.game |> Running.go_to(Module.concat([scene])) |> refused(socket) |> focus()
  end

  def handle("bottom", %{"to" => "players"}, %{assigns: %{bottom: :players}} = socket),
    do: peopled(socket)

  def handle("bottom", %{"to" => "players"}, socket),
    do: socket |> assign(bottom: :players) |> tick()

  def handle("bottom", %{"to" => to}, socket) when to in ~w(problems trace recordings),
    do: socket |> assign(bottom: String.to_existing_atom(to)) |> traced()

  def handle("players_here", %{"here" => here}, socket) do
    here = String.to_integer(here)

    socket
    |> assign(here: here)
    |> push_event("play_options", %{options: %{players_here: here}})
  end

  def handle("add_robot", %{"name" => name, "skill" => skill}, socket) do
    socket.assigns.game
    |> Running.add_robot(String.trim(name), number(skill))
    |> refused(socket)
    |> peopled()
  end

  def handle("remove_player", %{"id" => "robot:" <> name}, socket),
    do: socket.assigns.game |> Running.remove_robot(name) |> refused(socket) |> peopled()

  def handle("remove_player", %{"id" => "seat:" <> id}, socket),
    do: socket.assigns.game |> Running.unseat(id) |> refused(socket) |> peopled()

  def handle("network", %{"do" => "open"}, socket) do
    case Network.open() do
      {:ok, status} -> assign(socket, network: status)
      {:error, message} -> assign(socket, notice: message)
    end
  end

  def handle("network", %{"do" => "close"}, socket) do
    :ok = Network.close()
    assign(socket, network: Network.status())
  end

  def handle("rewind", %{"seconds" => seconds}, socket) do
    case Running.rewind(socket.assigns.game, number(seconds)) do
      {:ok, step} -> socket |> assign(paused: true) |> traced(step)
      {:error, reason} -> refused({:error, reason}, socket)
    end
  end

  def handle("trace", %{"on" => on}, socket) do
    socket.assigns.game
    |> Running.trace(on == "true")
    |> refused(socket)
    |> assign(bottom: :trace)
    |> traced()
  end

  def handle("trace_step", %{"step" => step}, socket),
    do: traced(socket, String.to_integer(step))

  def handle("play_from", _params, socket) do
    case Running.rewind_to(socket.assigns.game, socket.assigns.trace_step) do
      :ok -> socket |> play("resume") |> traced() |> focus()
      {:error, reason} -> refused({:error, reason}, socket)
    end
  end

  def handle("record", _params, socket) do
    case Running.record(socket.assigns.game) do
      {:ok, start} ->
        assign(socket,
          recording: start,
          recording_error: nil,
          recording_saved: nil,
          bottom: :recordings
        )

      {:error, reason} ->
        refused({:error, reason}, socket)
    end
  end

  def handle("record_cancel", _params, socket),
    do: assign(socket, recording: nil, recording_error: nil)

  def handle("record_save", %{"name" => name, "checks" => text} = draft, socket) do
    %{game: game, recording: start} = socket.assigns
    socket = assign(socket, recording_draft: Map.take(draft, ["name", "checks"]))

    case Running.read_checks(game, text) do
      {:ok, checks} ->
        socket
        |> assign(recording_error: nil)
        |> start_async(:save_recording, fn ->
          Running.save_recording(game, start, String.trim(name), checks)
        end)

      {:error, message} ->
        assign(socket, recording_error: message)
    end
  end

  def handle("run_recordings", _params, socket) do
    game = socket.assigns.game

    socket
    |> assign(recordings: :running, bottom: :recordings)
    |> start_async(:recordings, fn -> Running.run_recordings(game) end)
  end

  @doc "`socket` after the work `name` started gave back `result`."
  @spec async(atom(), {:ok, term()} | {:exit, term()}, Socket.t()) :: Socket.t()
  def async(:save_recording, {:ok, {:ok, path, result}}, socket),
    do:
      assign(socket,
        recording: nil,
        recording_saved: %{path: path, result: result},
        recording_draft: %{"name" => "", "checks" => ""}
      )

  def async(:save_recording, {:ok, {:error, message}}, socket),
    do: assign(socket, recording_error: message)

  def async(:save_recording, {:exit, reason}, socket),
    do: assign(socket, recording_error: "Saving stopped: #{inspect(reason, limit: 8)}")

  def async(:recordings, {:ok, results}, socket), do: assign(socket, recordings: results)

  def async(:recordings, {:exit, reason}, socket),
    do:
      assign(socket,
        recordings: nil,
        notice: "Running the recordings stopped: #{inspect(reason, limit: 8)}"
      )

  defp play(socket, "toggle"),
    do: play(socket, if(socket.assigns.paused, do: "resume", else: "pause"))

  defp play(socket, "pause") do
    Running.pause(socket.assigns.game)
    assign(socket, paused: true)
  end

  defp play(socket, "resume") do
    Running.resume(socket.assigns.game)
    assign(socket, paused: false)
  end

  defp play(socket, "step") do
    Running.step(socket.assigns.game)
    socket
  end

  defp play(socket, "restart_scene"),
    do: socket.assigns.game |> Running.restart_scene() |> refused(socket)

  defp play(socket, "restart_round"),
    do: socket.assigns.game |> Running.restart_game() |> refused(socket)

  defp play(socket, _action), do: socket

  defp traced(socket, step \\ nil)

  defp traced(%{assigns: %{bottom: :trace}} = socket, step) do
    game = socket.assigns.game
    tracing = Running.tracing?(game)
    kept = if socket.assigns.paused, do: Running.history(game)
    step = within(kept, step || socket.assigns.trace_step)
    reading = kept != nil and tracing

    assign(socket,
      trace_on: tracing,
      kept: kept,
      trace_step: step,
      trace: if(reading, do: Running.traced(game, step), else: []),
      timeline: if(reading, do: Running.timeline(game), else: [])
    )
  end

  defp traced(socket, _step), do: assign(socket, :trace_on, Running.tracing?(socket.assigns.game))

  defp peopled(%{assigns: %{game: game}} = socket) do
    seats = game |> Running.seats() |> MapSet.new()

    players =
      case Running.look(game) do
        nil -> []
        world -> world.players
      end

    people = players |> Enum.map(&person(&1, seats)) |> Enum.sort_by(& &1.name)
    in_pane = Enum.count(people, &(&1.name =~ ~r/\Ahearth( \d+)?\z/))
    assign(socket, people: people, here: max(in_pane, 1))
  end

  defp person({:robot, name}, _seats),
    do: %{name: name, what: "robot", removable: true, key: "robot:" <> name}

  defp person(id, seats) do
    name = to_string(id)

    cond do
      MapSet.member?(seats, id) ->
        %{name: name, what: "seat with no screen", removable: true, key: "seat:" <> name}

      name == "hearth" ->
        %{name: name, what: "the play pane", removable: false, key: name}

      String.starts_with?(name, "hearth ") ->
        %{name: name, what: "a seat in the play pane", removable: false, key: name}

      name == "hearth-terminal" ->
        %{name: name, what: "the play pane's terminal", removable: false, key: name}

      true ->
        %{name: name, what: "joined", removable: false, key: name}
    end
  end

  defp within(nil, _step), do: nil
  defp within({_oldest, newest}, nil), do: newest
  defp within({oldest, newest}, step) when step >= oldest and step <= newest, do: step
  defp within({_oldest, newest}, _step), do: newest

  defp focus(socket), do: push_event(socket, "play_focus", %{})

  defp refused(:ok, socket), do: socket
  defp refused({:error, reason}, socket), do: assign(socket, notice: refusal(reason))

  defp refusal(:not_running), do: "Nothing is running yet: open the Play workspace first."
  defp refusal(:not_kept), do: "The game no longer keeps that tick."
  defp refusal(:no_history), do: "The game keeps no ticks to go back to."
  defp refusal(:shared), do: "Other worlds follow this game, so the editor cannot change it."
  defp refusal(:no_robots), do: "This game takes no robots."
  defp refusal(:not_seated), do: "There is no such seat."
  defp refusal(reason), do: "The game refused: #{inspect(reason)}"

  defp number(text) do
    case Float.parse(text) do
      {number, ""} -> number
      _other -> 0.0
    end
  end
end
