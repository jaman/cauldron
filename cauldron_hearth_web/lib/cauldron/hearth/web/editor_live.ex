defmodule Cauldron.Hearth.Web.EditorLive do
  @moduledoc """
  The editor page: the project tree, the open module's panel (a scene's viewport, a rules
  module's sheet, a kind's declarations, or its code), the code pane beside it, the
  inspector of the selection, the problems list, the play pane and the status bar.

  Every edit goes to the game's document server (`Cauldron.Hearth.Document`) as an
  operation; every editor open on the game shows each change as it happens.
  """

  use Phoenix.LiveView

  alias Cauldron.Hearth.{Document, Element, Read, Source, Text}
  alias Cauldron.Hearth.Web

  alias Cauldron.Hearth.Web.{
    Commands,
    Edits,
    Files,
    ImportDialog,
    Panels,
    PlayControls,
    PlayTools
  }

  @play_events PlayControls.events()
  @import_events ImportDialog.events()

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    root = Web.root()
    {:ok, doc} = Document.open(root)
    if connected?(socket), do: Document.subscribe(root)
    game = Document.game(doc)

    socket =
      socket
      |> assign(
        doc: doc,
        game: game,
        editor: Base.url_encode64(:crypto.strong_rand_bytes(6)),
        workspace: :scene,
        file: nil,
        module: nil,
        buffer: nil,
        definition: nil,
        view: nil,
        version: nil,
        code_version: nil,
        selected: nil,
        notice: nil,
        code_open: true,
        commands_open: false,
        import: nil,
        keys_open: false,
        query: "",
        statement_query: %{},
        brush: nil,
        play_url: "http://localhost:#{Web.play_port()}/play?name=hearth",
        atlas_version: Files.atlas_version()
      )
      |> assign(PlayControls.assigns(game))
      |> summarize()

    {:ok, open_first(socket)}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div id="hearth" class={"hearth workspace-#{@workspace}"} phx-hook="Keys">
      <Panels.top_bar workspace={@workspace} summary={@summary} />
      <aside class="tree" aria-label="Project">
        <Panels.tree summary={@summary} file={@file} module={@module} />
      </aside>
      <main class="center">
        <Panels.breadcrumb definition={@definition} selected={selected_element(assigns)} file={@file} />
        <div :if={@notice} class="notice" role="status">
          <span>{@notice}</span>
          <button class="quiet" phx-click="dismiss">Dismiss</button>
        </div>
        <Panels.conflict :if={@buffer && @buffer.conflict} file={@file} />
        <div class={"work #{if @code_open or @workspace == :code, do: "with-code"}"}>
          <section :if={@workspace != :code} class="panel">
            <Panels.play
              :if={@workspace == :play}
              url={@play_url}
              picture={@picture}
              paused={@paused}
              summary={@summary}
              scenes={scenes(@summary)}
            />
            <Panels.scene
              :if={@workspace != :play and role(@definition) == :scene}
              view={@view}
              brush={@brush}
              atlas_version={@atlas_version}
            />
            <Panels.rules
              :if={@workspace != :play and role(@definition) in [:rules]}
              rules={@view}
              palette={@palette}
              queries={@statement_query}
              selected={@selected}
            />
            <Panels.kind
              :if={@workspace != :play and role(@definition) in [:kind]}
              kind={@view}
              selected={@selected}
              abilities={abilities()}
            />
            <Panels.code_only
              :if={@workspace != :play and role(@definition) not in [:scene, :rules, :kind]}
              definition={@definition}
            />
          </section>
          <section class="code-pane" aria-label="Code">
            <div class="code-title">
              <span>{@file}</span>
              <span
                :if={@buffer && Cauldron.Hearth.Buffer.dirty?(@buffer)}
                class="unsaved-mark"
                title="Unsaved"
              >●</span>
            </div>
            <div id="code" phx-hook="Code" phx-update="ignore" class="code"></div>
          </section>
        </div>
      </main>
      <aside class="inspector" aria-label="Inspector">
        <Panels.inspector element={selected_element(assigns)} definition={@definition} />
      </aside>
      <section class="problems" aria-label="Problems, trace and recordings">
        <PlayTools.tabs
          current={@bottom}
          problems={problem_count(@summary)}
          trace_on={@trace_on}
          recording={@recording != nil}
        />
        <Panels.problems :if={@bottom == :problems} problems={@summary.problems} />
        <PlayTools.trace
          :if={@bottom == :trace}
          trace_on={@trace_on}
          paused={@paused}
          kept={@kept}
          step={@trace_step}
          trace={@trace}
          timeline={@timeline}
          files={module_files(@summary)}
          rate={@tick_rate}
        />
        <PlayTools.players
          :if={@bottom == :players}
          people={@people}
          seats={@seats}
          here={@here}
          robots?={@robots?}
          network={@network}
        />
        <PlayTools.recordings
          :if={@bottom == :recordings}
          recording={@recording}
          error={@recording_error}
          draft={@recording_draft}
          saved={@recording_saved}
          results={@recordings}
          files={module_files(@summary)}
        />
      </section>
      <Panels.status_bar summary={@summary} buffer={@buffer} history={history(assigns)} />
      <Panels.commands :if={@commands_open} commands={Commands.list(@summary, @query)} query={@query} />
      <Panels.keys :if={@keys_open} />
      <ImportDialog.dialog :if={@import} state={@import} />
    </div>
    """
  end

  @impl Phoenix.LiveView
  def handle_event(event, %{"target" => target} = params, socket)
      when not is_map_key(params, "id"),
      do: handle_event(event, Map.put(params, "id", target), socket)

  def handle_event("open", %{"file" => file} = params, socket),
    do: {:noreply, socket |> open(file, params["module"]) |> assign(selected: nil)}

  def handle_event("workspace", %{"to" => to}, socket), do: {:noreply, workspace(socket, to)}

  def handle_event("toggle_code", _params, socket),
    do: {:noreply, assign(socket, code_open: not socket.assigns.code_open)}

  def handle_event("dismiss", _params, socket), do: {:noreply, assign(socket, notice: nil)}

  def handle_event("select", %{"id" => id}, socket), do: {:noreply, select(socket, id)}
  def handle_event("deselect", _params, socket), do: {:noreply, select(socket, nil)}

  def handle_event("goto", %{"file" => file, "line" => line}, socket) do
    socket = open(socket, file, nil)
    {:noreply, select_line(socket, to_integer(line))}
  end

  def handle_event("cursor", %{"line" => line, "column" => column}, socket) do
    case socket.assigns.buffer do
      nil ->
        {:noreply, socket}

      buffer ->
        offset = Text.offset(buffer.source.index, to_integer(line), to_integer(column))

        case Source.element_at(buffer.source, offset) do
          nil -> {:noreply, socket}
          element -> {:noreply, select(socket, element.id, false)}
        end
    end
  end

  def handle_event("move_thing", %{"id" => id, "x" => x, "y" => y}, socket),
    do: {:noreply, edit(socket, Edits.move_thing(id, x, y))}

  def handle_event("move_point", %{"id" => id, "x" => x, "y" => y}, socket),
    do: {:noreply, edit(socket, Edits.move_point(id, x, y))}

  def handle_event("place", %{"kind" => kind, "x" => x, "y" => y}, socket),
    do:
      {:noreply,
       edit(socket, Edits.place(socket.assigns.definition, Module.concat([kind]), x, y))}

  def handle_event("paint", %{"id" => id, "cells" => cells}, socket),
    do: {:noreply, edit(socket, Edits.paint(id, cells))}

  def handle_event("brush", %{"key" => key}, socket), do: {:noreply, brush(socket, key)}

  def handle_event("remove", %{"id" => id}, socket),
    do: {:noreply, edit(socket, Edits.remove(id))}

  def handle_event("move", %{"id" => id, "dir" => dir}, socket),
    do: {:noreply, edit(socket, Edits.move(id, dir))}

  def handle_event("rename_rule", %{"id" => id, "name" => name}, socket) do
    if String.trim(name) == "",
      do: {:noreply, socket},
      else: {:noreply, edit(socket, Edits.rename_rule(id, name))}
  end

  def handle_event("add_rule", _params, socket),
    do: {:noreply, edit(socket, Edits.add_rule(socket.assigns.definition.name))}

  def handle_event("replace", %{"id" => id, "code" => code}, socket),
    do: {:noreply, edit(socket, Edits.replace(id, code))}

  def handle_event("add_statement", %{"id" => id, "code" => code}, socket) do
    socket = assign(socket, statement_query: Map.delete(socket.assigns.statement_query, id))

    if String.trim(code) == "",
      do: {:noreply, socket},
      else: {:noreply, edit(socket, Edits.add_statement(id, code))}
  end

  def handle_event("statement_query", %{"id" => id, "code" => code}, socket),
    do:
      {:noreply,
       assign(socket, statement_query: Map.put(socket.assigns.statement_query, id, code))}

  def handle_event("set_arg", %{"id" => id, "index" => index, "code" => code}, socket),
    do: {:noreply, edit(socket, Edits.set_arg(id, to_integer(index), code))}

  def handle_event("set_opt", %{"id" => id, "key" => key, "code" => code}, socket)
      when key != "" do
    {:noreply, edit(socket, Edits.set_opt(id, String.to_atom(key), code))}
  end

  def handle_event("set_opt", _params, socket), do: {:noreply, socket}

  def handle_event("add_declaration", %{"call" => call, "code" => code}, socket),
    do:
      {:noreply,
       edit(
         socket,
         Edits.add_declaration(socket.assigns.definition, String.to_existing_atom(call), code)
       )}

  def handle_event("code", %{"text" => text, "version" => version}, socket) do
    case Document.apply(
           socket.assigns.doc,
           socket.assigns.editor,
           socket.assigns.file,
           version,
           {:text, text},
           "edit the code"
         ) do
      {:ok, %{version: version}} ->
        {:reply, %{version: version}, socket |> assign(code_version: version) |> reload()}

      {:error, "nothing changed"} ->
        {:reply, %{version: socket.assigns.version}, socket}

      {:error, message} ->
        {:reply, %{}, socket |> assign(notice: message, code_version: nil) |> reload()}
    end
  end

  def handle_event("noop", _params, socket), do: {:noreply, socket}

  def handle_event("undo", _params, socket), do: {:noreply, reverse(socket, &Document.undo/2)}
  def handle_event("redo", _params, socket), do: {:noreply, reverse(socket, &Document.redo/2)}

  def handle_event("save", _params, socket),
    do: {:noreply, saved(socket, Document.save(socket.assigns.doc, :all))}

  def handle_event("keep", %{"which" => which}, socket) do
    Document.keep(socket.assigns.doc, socket.assigns.file, String.to_existing_atom(which))
    {:noreply, socket |> assign(code_version: nil) |> reload()}
  end

  def handle_event(event, params, socket) when event in @play_events,
    do: {:noreply, PlayControls.handle(event, params, socket)}

  def handle_event(event, params, socket) when event in @import_events,
    do: {:noreply, ImportDialog.handle(event, params, socket)}

  def handle_event("commands", _params, socket),
    do: {:noreply, assign(socket, commands_open: not socket.assigns.commands_open, query: "")}

  def handle_event("command_query", %{"query" => query}, socket),
    do: {:noreply, assign(socket, query: query)}

  def handle_event("command_run", %{"query" => query}, socket) do
    case Commands.list(socket.assigns.summary, query) do
      [first | _rest] -> run(socket, first.run)
      [] -> {:noreply, socket}
    end
  end

  def handle_event("run", %{"command" => command}, socket),
    do: run(socket, Commands.decode(command))

  def handle_event("key", %{"key" => key}, socket), do: key(socket, key)

  @impl Phoenix.LiveView
  def handle_info({:hearth, {:buffer, file, version}}, socket) do
    socket = summarize(socket)

    if file == socket.assigns.file and version != socket.assigns.version,
      do: {:noreply, reload(socket)},
      else: {:noreply, socket}
  end

  def handle_info({:hearth, {:status, _status}}, socket) do
    socket = socket |> summarize() |> push_problems()
    version = Files.atlas_version()

    if version != socket.assigns.atlas_version and role(socket.assigns.definition) == :scene,
      do: {:noreply, socket |> assign(atlas_version: version) |> push_scene()},
      else: {:noreply, socket}
  end

  def handle_info({:hearth, {:conflict, _file}}, socket),
    do: {:noreply, socket |> summarize() |> reload()}

  def handle_info({:imported, file, module}, socket),
    do:
      {:noreply,
       socket
       |> summarize()
       |> open(file, module)
       |> assign(notice: "Imported #{module} into #{file}")}

  def handle_info(:players_tick, socket), do: {:noreply, PlayControls.tick(socket)}

  def handle_info({:hearth, _event}, socket), do: {:noreply, summarize(socket)}

  @impl Phoenix.LiveView
  def handle_async(name, result, socket) when name in [:import_plan, :import_write],
    do: {:noreply, ImportDialog.async(name, result, socket)}

  def handle_async(name, result, socket), do: {:noreply, PlayControls.async(name, result, socket)}

  defp run(socket, {:event, event, params}),
    do: socket |> assign(commands_open: false) |> then(&handle_event(event, params, &1))

  defp key(socket, "save"), do: handle_event("save", %{}, socket)
  defp key(socket, "undo"), do: handle_event("undo", %{}, socket)
  defp key(socket, "redo"), do: handle_event("redo", %{}, socket)
  defp key(socket, "commands"), do: handle_event("commands", %{}, socket)

  defp key(socket, "play"),
    do: {:noreply, socket |> workspace("play") |> push_event("play_focus", %{})}

  defp key(socket, "keys"),
    do: {:noreply, assign(socket, keys_open: not socket.assigns.keys_open)}

  defp key(socket, "toggle_code"), do: handle_event("toggle_code", %{}, socket)

  defp key(socket, "escape"),
    do:
      {:noreply,
       socket
       |> assign(commands_open: false, keys_open: false, brush: nil)
       |> push_event("scene:brush", %{key: nil})
       |> select(nil)}

  defp key(socket, "delete") do
    case socket.assigns.selected do
      nil -> {:noreply, socket}
      id -> handle_event("remove", %{"id" => id}, socket)
    end
  end

  defp key(socket, "workspace:" <> to), do: {:noreply, workspace(socket, to)}
  defp key(socket, _key), do: {:noreply, socket}

  defp workspace(socket, to) when to in ~w(scene rules code play),
    do: assign(socket, workspace: String.to_existing_atom(to))

  defp workspace(socket, _to), do: socket

  defp open_first(socket) do
    files = socket.assigns.summary.files
    start = socket.assigns.game.project.__cauldron__(:project).start

    case Enum.find(files, fn file -> Enum.any?(file.modules, &(&1.name == start)) end) ||
           List.first(files) do
      nil -> socket
      file -> open(socket, file.file, start && inspect(start))
    end
  end

  defp open(socket, file, module_name) do
    case Document.buffer(socket.assigns.doc, file) do
      nil ->
        assign(socket, notice: "#{file} is not open")

      buffer ->
        module = pick_module(buffer.source, module_name)

        socket
        |> assign(
          file: file,
          module: module,
          buffer: buffer,
          version: buffer.version,
          code_version: nil
        )
        |> load_view()
        |> push_code()
        |> push_problems()
    end
  end

  defp pick_module(source, nil), do: source.modules |> List.first() |> then(&(&1 && &1.name))

  defp pick_module(source, name) do
    case Enum.find(source.modules, &(inspect(&1.name) == name or &1.name == name)) do
      nil -> pick_module(source, nil)
      definition -> definition.name
    end
  end

  defp reload(socket) do
    case Document.buffer(socket.assigns.doc, socket.assigns.file) do
      nil ->
        socket |> assign(file: nil, buffer: nil, definition: nil, view: nil) |> open_first()

      buffer ->
        socket
        |> assign(buffer: buffer, version: buffer.version)
        |> load_view()
        |> push_code()
    end
  end

  defp load_view(socket) do
    buffer = socket.assigns.buffer

    definition =
      Source.module(buffer.source, socket.assigns.module) || List.first(buffer.source.modules)

    project = socket.assigns.game.project
    socket = assign(socket, definition: definition, palette: [])

    case role(definition) do
      :scene ->
        socket |> assign(view: Read.scene(definition, project)) |> push_scene()

      :rules ->
        assign(socket,
          view: Read.rules(definition, project),
          palette: Read.palette(definition, project)
        )

      :kind ->
        assign(socket, view: Read.kind(definition))

      _other ->
        assign(socket, view: nil)
    end
  end

  defp push_scene(socket) do
    push_event(socket, "scene", %{
      view: socket.assigns.view,
      atlas: "/atlas.png?v=#{socket.assigns.atlas_version}",
      index: "/atlas.json?v=#{socket.assigns.atlas_version}",
      selected: socket.assigns.selected
    })
  end

  defp push_code(%{assigns: %{buffer: buffer, code_version: version}} = socket)
       when buffer != nil and buffer.version != version do
    socket
    |> assign(code_version: buffer.version)
    |> push_event("code:load", %{
      file: buffer.file,
      text: buffer.text,
      version: buffer.version,
      problems: problems_of(socket)
    })
  end

  defp push_code(socket), do: socket

  defp push_problems(socket),
    do: push_event(socket, "code:problems", %{problems: problems_of(socket)})

  defp problems_of(socket),
    do:
      for(
        problem <- Map.get(socket.assigns.summary.problems, socket.assigns.file, []),
        do: Map.take(problem, [:line, :severity, :message])
      )

  defp select(socket, id, scroll_code \\ true) do
    socket = socket |> assign(selected: id) |> push_event("scene:select", %{id: id})
    element = id && socket.assigns.buffer && Source.element(socket.assigns.buffer.source, id)

    if element && scroll_code,
      do: push_event(socket, "code:select", %{line: element.line, end_line: element.end_line}),
      else: socket
  end

  defp select_line(socket, line) do
    buffer = socket.assigns.buffer
    offset = Text.line_start(buffer.source.index, line)

    case Source.element_at(
           buffer.source,
           offset + byte_size(Text.line(buffer.source.index, line)) - 1
         ) do
      nil -> push_event(socket, "code:select", %{line: line, end_line: line})
      element -> select(socket, element.id)
    end
  end

  defp brush(socket, key) do
    brush = if socket.assigns.brush == key, do: nil, else: key
    socket |> assign(brush: brush) |> push_event("scene:brush", %{key: brush})
  end

  defp edit(socket, {operation, label}) do
    %{doc: doc, editor: editor, file: file, version: version} = socket.assigns

    case Document.apply(doc, editor, file, version, operation, label) do
      {:ok, %{select: id}} ->
        socket = socket |> assign(notice: nil) |> reload()
        if id, do: select(socket, id, false), else: socket

      {:error, message} ->
        socket |> assign(notice: message) |> reload()
    end
  end

  defp reverse(socket, fun) do
    case fun.(socket.assigns.doc, socket.assigns.editor) do
      {:ok, %{file: file}} when file == socket.assigns.file ->
        socket |> assign(notice: nil) |> reload()

      {:ok, %{file: file, label: label}} ->
        socket |> open(file, nil) |> assign(notice: "#{label} in #{file}")

      {:error, message} ->
        assign(socket, notice: message)
    end
  end

  defp saved(socket, :ok), do: socket |> assign(notice: nil) |> summarize() |> reload()
  defp saved(socket, {:error, message}), do: assign(socket, notice: message)

  defp summarize(socket), do: assign(socket, summary: Document.summary(socket.assigns.doc))

  defp selected_element(%{selected: nil}), do: nil
  defp selected_element(%{buffer: nil}), do: nil
  defp selected_element(%{selected: id, buffer: buffer}), do: Source.element(buffer.source, id)

  defp history(assigns), do: Document.history(assigns.doc, assigns.editor) |> List.first()

  defp role(nil), do: nil
  defp role(definition), do: definition.role

  defp module_files(summary) do
    for file <- summary.files, module <- file.modules, into: %{}, do: {module.name, file.file}
  end

  defp problem_count(summary),
    do: summary.problems |> Map.values() |> Enum.map(&length/1) |> Enum.sum()

  defp scenes(summary) do
    for file <- summary.files,
        module <- file.modules,
        module.role == :scene,
        do: inspect(module.name)
  end

  defp abilities, do: Enum.map(Cauldron.Abilities.all(), &inspect/1)

  defp to_integer(value) when is_integer(value), do: value
  defp to_integer(value) when is_binary(value), do: String.to_integer(value)

  @doc false
  def element_label(%Element{call: nil}), do: "code"
  def element_label(%Element{call: call}), do: Atom.to_string(call)
end
