defmodule Cauldron.Hearth.Document do
  @moduledoc """
  The document server of an open game: one process per game directory, registered by
  its path, holding the game (`Cauldron.Hearth.Game`), a buffer for each file under
  `lib/` (`Cauldron.Hearth.Buffer`), each editor's undo history
  (`Cauldron.Hearth.History`), and the problems the compiler found.

  It applies operations (`Cauldron.Hearth.Operation`) one at a time, compiles each
  changed buffer into the node (`Cauldron.Hearth.Compiler`), watches `lib/` for files
  changed on disk, and broadcasts every change on `Phoenix.PubSub` to `topic/1` as
  `{:hearth, event}`:

    * `{:buffer, file, version}` — the file's text changed
    * `{:status, status}` — compiling, compiled, or problems (`summary/1` has them)
    * `{:saved, file}` — the file was written
    * `{:conflict, file}` — the file changed on disk under unsaved edits

      {:ok, doc} = Cauldron.Hearth.Document.open("../cauldron_examples/games/emberwick")
      Cauldron.Hearth.Document.apply(doc, "me", "lib/emberwick/square.ex", 0, {:set_opt, "0:16.0", :at, "{25.0, 18.0}"}, "move the hearth")

  Nothing is written to disk until `save/2`.
  """

  use GenServer

  alias Cauldron.Hearth.{Buffer, Compiler, Game, History, Operation, Patch, Source}

  @pubsub Cauldron.Hearth.PubSub

  @type editor :: term()
  @type status :: :compiling | :compiled | {:problems, pos_integer()}

  @doc "The document server of the game at `root`, started when it is not running."
  @spec open(Path.t()) :: {:ok, pid()} | {:error, term()}
  def open(root) do
    root = Path.expand(root)

    case DynamicSupervisor.start_child(Cauldron.Hearth.Documents, {__MODULE__, root}) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc false
  def child_spec(root),
    do: %{id: {__MODULE__, root}, start: {__MODULE__, :start_link, [root]}, restart: :temporary}

  @doc false
  def start_link(root),
    do:
      GenServer.start_link(__MODULE__, root,
        name: {:via, Registry, {Cauldron.Hearth.Registry, root}},
        timeout: :infinity
      )

  @doc "The PubSub topic the document of `root` broadcasts on."
  @spec topic(Path.t()) :: String.t()
  def topic(root), do: "hearth:" <> Path.expand(root)

  @doc "Subscribes the calling process to the document of `root`."
  @spec subscribe(Path.t()) :: :ok | {:error, term()}
  def subscribe(root), do: Phoenix.PubSub.subscribe(@pubsub, topic(root))

  @doc "The game the document edits."
  @spec game(GenServer.server()) :: Game.t()
  def game(doc), do: GenServer.call(doc, :game)

  @doc """
  The files, their modules and roles, whether each is unsaved or in conflict, the
  problems by file, the compile status, and whether the game runs code not yet saved.
  """
  @spec summary(GenServer.server()) :: map()
  def summary(doc), do: GenServer.call(doc, :summary)

  @doc "The buffer of `file`, or `nil`."
  @spec buffer(GenServer.server(), String.t()) :: Buffer.t() | nil
  def buffer(doc, file), do: GenServer.call(doc, {:buffer, file})

  @doc """
  Makes `operation` on `file` for `editor`, labeled `label` in the editor's history.
  `version` is the buffer version the editor saw: when the buffer has changed since,
  the operation is refused. Returns the new version and the id of the element the
  change starts at.
  """
  @spec apply(
          GenServer.server(),
          editor(),
          String.t(),
          non_neg_integer() | nil,
          Operation.t(),
          String.t()
        ) ::
          {:ok, %{version: non_neg_integer(), select: String.t() | nil}} | {:error, String.t()}
  def apply(doc, editor, file, version, operation, label),
    do: GenServer.call(doc, {:apply, editor, file, version, operation, label})

  @doc "Adds the file `file` with `text`, unsaved."
  @spec create(GenServer.server(), String.t(), String.t()) :: :ok | {:error, String.t()}
  def create(doc, file, text), do: GenServer.call(doc, {:create, file, text})

  @doc "Undoes `editor`'s latest change."
  @spec undo(GenServer.server(), editor()) :: {:ok, map()} | {:error, String.t()}
  def undo(doc, editor), do: GenServer.call(doc, {:undo, editor})

  @doc "Redoes `editor`'s latest undone change."
  @spec redo(GenServer.server(), editor()) :: {:ok, map()} | {:error, String.t()}
  def redo(doc, editor), do: GenServer.call(doc, {:redo, editor})

  @doc "The labels of `editor`'s undo history, latest first."
  @spec history(GenServer.server(), editor()) :: [String.t()]
  def history(doc, editor), do: GenServer.call(doc, {:history, editor})

  @doc "Writes `file`, or every unsaved file with `:all`."
  @spec save(GenServer.server(), String.t() | :all) :: :ok | {:error, String.t()}
  def save(doc, file), do: GenServer.call(doc, {:save, file})

  @doc "Settles a conflict on `file`: keep the edited text (`:mine`) or take the disk's (`:disk`)."
  @spec keep(GenServer.server(), String.t(), :mine | :disk) :: :ok | {:error, String.t()}
  def keep(doc, file, which), do: GenServer.call(doc, {:keep, file, which})

  @impl GenServer
  def init(root) do
    case Game.load(root) do
      {:ok, game} ->
        buffers = Map.new(Game.files(game), &{&1, Buffer.open(game.root, &1)})
        {:ok, watcher} = FileSystem.start_link(dirs: [Path.join(game.root, "lib")])
        FileSystem.subscribe(watcher)

        problems =
          if game.output,
            do: %{"mix compile" => [%{file: "", line: 1, severity: :error, message: game.output}]},
            else: %{}

        {:ok,
         %{
           root: game.root,
           game: game,
           watcher: watcher,
           buffers: buffers,
           histories: %{},
           problems: problems,
           compiled: Map.new(buffers, fn {file, buffer} -> {file, buffer.disk} end),
           pending: [],
           compiling: nil
         }}

      {:error, message} ->
        {:stop, message}
    end
  end

  @impl GenServer
  def handle_call(:game, _from, state), do: {:reply, state.game, state}
  def handle_call(:summary, _from, state), do: {:reply, summarize(state), state}

  def handle_call({:buffer, file}, _from, state),
    do: {:reply, Map.get(state.buffers, file), state}

  def handle_call({:apply, editor, file, version, operation, label}, _from, state) do
    with {:ok, buffer} <- fetch(state, file),
         :ok <- current(buffer, version),
         {:ok, patch} <- Operation.patch(buffer.source, operation, state.game.formatter) do
      inverse = Patch.inverse(buffer.text, patch)
      state = patched(state, file, patch)

      state =
        recorded(
          state,
          editor,
          &History.record(&1, file, inverse, state.buffers[file].text, label)
        )

      buffer = state.buffers[file]

      select =
        Source.element_starting(buffer.source, patch.from, patch.from + byte_size(patch.text))

      {:reply, {:ok, %{version: buffer.version, select: select && select.id}}, state}
    else
      {:error, message} -> {:reply, {:error, message}, state}
    end
  end

  def handle_call({:create, file, text}, _from, state) do
    cond do
      Map.has_key?(state.buffers, file) ->
        {:reply, {:error, "#{file} exists"}, state}

      not String.starts_with?(file, "lib/") or Path.extname(file) != ".ex" ->
        {:reply, {:error, "a module file goes under lib/ and ends in .ex"}, state}

      true ->
        buffer = %Buffer{
          file: file,
          path: Path.join(state.root, file),
          disk: "",
          text: text,
          source: Source.read(text),
          version: 1
        }

        state = %{state | buffers: Map.put(state.buffers, file, buffer)}
        broadcast(state, {:buffer, file, buffer.version})
        {:reply, :ok, queue(state, file)}
    end
  end

  def handle_call({:undo, editor}, _from, state),
    do: reverse(state, editor, &History.pop_undo/1, &History.push_redo/5, "undo")

  def handle_call({:redo, editor}, _from, state),
    do: reverse(state, editor, &History.pop_redo/1, &History.push_undo/5, "redo")

  def handle_call({:history, editor}, _from, state),
    do: {:reply, History.labels(Map.get(state.histories, editor, %History{})), state}

  def handle_call({:save, :all}, _from, state) do
    dirty = for {file, buffer} <- state.buffers, Buffer.dirty?(buffer), do: file

    Enum.reduce_while(dirty, {:reply, :ok, state}, fn file, {:reply, :ok, state} ->
      case saved(state, file) do
        {:ok, state} -> {:cont, {:reply, :ok, state}}
        {:error, message} -> {:halt, {:reply, {:error, message}, state}}
      end
    end)
  end

  def handle_call({:save, file}, _from, state) do
    case saved(state, file) do
      {:ok, state} -> {:reply, :ok, state}
      {:error, message} -> {:reply, {:error, message}, state}
    end
  end

  def handle_call({:keep, file, which}, _from, state) do
    case Map.get(state.buffers, file) do
      %Buffer{conflict: disk} = buffer when is_binary(disk) ->
        {:reply, :ok, kept(state, buffer, disk, which)}

      _other ->
        {:reply, {:error, "#{file} has no conflict"}, state}
    end
  end

  @impl GenServer
  def handle_info({:file_event, watcher, {path, _events}}, %{watcher: watcher} = state) do
    file = Path.relative_to(path, state.root)

    if Path.extname(file) == ".ex" and String.starts_with?(file, "lib/") and
         not String.starts_with?(file, "lib/mix/"),
       do: {:noreply, changed_on_disk(state, file, File.read(path))},
       else: {:noreply, state}
  end

  def handle_info({:file_event, _watcher, :stop}, state), do: {:noreply, state}

  def handle_info({ref, result}, %{compiling: {ref, file, text}} = state) do
    Process.demonitor(ref, [:flush])
    state = %{state | compiling: nil}

    state =
      case result do
        {:ok, _modules, warnings} ->
          %{
            state
            | problems: put_problems(state.problems, file, warnings),
              compiled: Map.put(state.compiled, file, text)
          }

        {:error, problems} ->
          %{state | problems: put_problems(state.problems, file, problems)}
      end

    {:noreply, state |> compile_next() |> announce()}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{compiling: {ref, file, _text}} = state) do
    problem = %{
      file: file,
      line: 1,
      severity: :error,
      message: "the compiler stopped: #{inspect(reason)}"
    }

    state = %{state | compiling: nil, problems: put_problems(state.problems, file, [problem])}
    {:noreply, state |> compile_next() |> announce()}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp fetch(state, file) do
    case Map.fetch(state.buffers, file) do
      {:ok, buffer} -> {:ok, buffer}
      :error -> {:error, "#{file} is not open"}
    end
  end

  defp current(_buffer, nil), do: :ok
  defp current(%Buffer{version: version}, version), do: :ok

  defp current(_buffer, _version),
    do: {:error, "the code changed under this edit; showing the new code"}

  defp patched(state, file, patch) do
    buffer = Buffer.change(state.buffers[file], Patch.apply(state.buffers[file].text, patch))
    state = %{state | buffers: Map.put(state.buffers, file, buffer)}
    broadcast(state, {:buffer, file, buffer.version})
    queue(state, file)
  end

  defp recorded(state, editor, fun),
    do: %{
      state
      | histories:
          Map.put(state.histories, editor, fun.(Map.get(state.histories, editor, %History{})))
    }

  defp reverse(state, editor, pop, push, word) do
    case pop.(Map.get(state.histories, editor, %History{})) do
      :empty ->
        {:reply, {:error, "nothing to #{word}"}, state}

      {entry, history} ->
        state = %{state | histories: Map.put(state.histories, editor, history)}
        reversed(state, editor, entry, push, word)
    end
  end

  defp reversed(state, editor, entry, push, word) do
    with %Buffer{} = buffer <- Map.get(state.buffers, entry.file),
         {:ok, patch} <- History.locate(entry, buffer.text) do
      inverse = Patch.inverse(buffer.text, patch)
      state = patched(state, entry.file, patch)

      state =
        recorded(
          state,
          editor,
          &push.(&1, entry.file, inverse, state.buffers[entry.file].text, entry.label)
        )

      version = state.buffers[entry.file].version
      {:reply, {:ok, %{file: entry.file, label: entry.label, version: version}}, state}
    else
      _stale ->
        {:reply, {:error, "“#{entry.label}” cannot be #{word}ne: its code was edited since"},
         state}
    end
  end

  defp saved(state, file) do
    with {:ok, buffer} <- fetch(state, file),
         :ok <- File.mkdir_p(Path.dirname(buffer.path)),
         {:ok, buffer} <- Buffer.save(buffer) do
      state = %{state | buffers: Map.put(state.buffers, file, buffer)}
      broadcast(state, {:saved, file})
      {:ok, announce(state)}
    else
      {:error, reason} when is_atom(reason) ->
        {:error, "#{file} could not be written: #{:file.format_error(reason)}"}

      {:error, message} ->
        {:error, message}
    end
  end

  defp kept(state, buffer, disk, :mine) do
    buffers = Map.put(state.buffers, buffer.file, %{buffer | disk: disk, conflict: nil})
    announce(%{state | buffers: buffers})
  end

  defp kept(state, buffer, disk, :disk) do
    state = %{
      state
      | buffers: Map.put(state.buffers, buffer.file, %{buffer | disk: disk, conflict: nil})
    }

    case Patch.diff(buffer.text, disk) do
      nil -> announce(state)
      patch -> state |> patched(buffer.file, patch) |> announce()
    end
  end

  defp changed_on_disk(state, file, {:error, _gone}) do
    case Map.get(state.buffers, file) do
      %Buffer{} = buffer when buffer.disk != "" ->
        state = %{state | buffers: Map.delete(state.buffers, file)}
        broadcast(state, {:buffer, file, nil})
        announce(state)

      _other ->
        state
    end
  end

  defp changed_on_disk(state, file, {:ok, disk}) do
    case Map.get(state.buffers, file) do
      nil ->
        buffer = Buffer.open(state.root, file)
        state = %{state | buffers: Map.put(state.buffers, file, buffer)}
        broadcast(state, {:buffer, file, buffer.version})
        queue(state, file)

      %Buffer{disk: ^disk} ->
        state

      %Buffer{text: ^disk} = buffer ->
        announce(%{
          state
          | buffers: Map.put(state.buffers, file, %{buffer | disk: disk, conflict: nil})
        })

      buffer ->
        if Buffer.dirty?(buffer) do
          state = %{state | buffers: Map.put(state.buffers, file, %{buffer | conflict: disk})}
          broadcast(state, {:conflict, file})
          announce(state)
        else
          state = %{state | buffers: Map.put(state.buffers, file, %{buffer | disk: disk})}
          state |> patched(file, Patch.diff(buffer.text, disk)) |> announce()
        end
    end
  end

  defp queue(state, file),
    do: compile_next(%{state | pending: Enum.uniq(state.pending ++ [file])})

  defp compile_next(%{compiling: nil, pending: [file | rest]} = state) do
    case Map.get(state.buffers, file) do
      nil ->
        compile_next(%{state | pending: rest})

      buffer ->
        game = state.game
        text = buffer.text

        task = Task.async(fn -> compiled(game, file, text) end)

        announce(%{state | pending: rest, compiling: {task.ref, file, text}})
    end
  end

  defp compile_next(state), do: state

  defp compiled(game, file, text) do
    result = Compiler.compile(game, file, text)
    with {:ok, modules, _warnings} <- result, do: Compiler.refresh(game, modules, world(game))
    result
  end

  defp world(game), do: Cauldron.Worlds.running(Cauldron.Project.Worlds.id(game.project))

  defp put_problems(problems, file, []), do: Map.delete(problems, file)
  defp put_problems(problems, file, list), do: Map.put(problems, file, list)

  defp announce(state) do
    broadcast(state, {:status, status(state)})
    state
  end

  defp status(%{compiling: compiling, pending: pending}) when compiling != nil or pending != [],
    do: :compiling

  defp status(state) do
    case state.problems
         |> Map.values()
         |> List.flatten()
         |> Enum.count(&(&1.severity == :error)) do
      0 -> :compiled
      count -> {:problems, count}
    end
  end

  defp summarize(state) do
    files =
      for {file, buffer} <- Enum.sort(state.buffers) do
        %{
          file: file,
          version: buffer.version,
          dirty: Buffer.dirty?(buffer),
          conflict: buffer.conflict != nil,
          error: buffer.source.error,
          modules: Enum.map(buffer.source.modules, &%{name: &1.name, role: &1.role, doc: &1.doc}),
          problems: length(Map.get(state.problems, file, []))
        }
      end

    %{
      root: state.root,
      app: state.game.app,
      project: state.game.project,
      files: files,
      problems: state.problems,
      status: status(state),
      unsaved_running:
        Enum.any?(state.buffers, fn {file, buffer} ->
          Map.get(state.compiled, file, buffer.disk) != buffer.disk
        end)
    }
  end

  defp broadcast(state, event),
    do: Phoenix.PubSub.broadcast(@pubsub, topic(state.root), {:hearth, event})
end
