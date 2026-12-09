defmodule Cauldron.Hearth.Web.ImportDialog do
  @moduledoc """
  The import dialog of the editor page (`Cauldron.Hearth.Import`): a file's path, then its
  level, the scene module to write, and what the format asks — a text map's tile set and
  each character's tile, a Doom level's kind for each thing type — then the plan's files
  and report, and writing them.

  `handle/3` takes an event named in `events/0` and gives the socket after it; `async/3`
  takes what its `:import_plan` and `:import_write` work give back. When the files are
  written it sends the page `{:imported, file, module}` to open the scene.
  """

  use Phoenix.Component

  import Phoenix.LiveView, only: [start_async: 3]

  alias Cauldron.Hearth.Import
  alias Cauldron.Hearth.Import.{Doom, Sheet, TextMap}
  alias Phoenix.LiveView.Socket

  @events ~w(import_open import_close import_read import_options import_preview import_write)

  @doc "The events `handle/3` takes."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "`socket` after import event `event` with `params`."
  @spec handle(String.t(), map(), Socket.t()) :: Socket.t()
  def handle("import_open", _params, socket),
    do: assign(socket, import: %{step: :path, path: "", error: nil, busy: false})

  def handle("import_close", _params, socket), do: assign(socket, import: nil)

  def handle("import_read", %{"path" => path}, socket) do
    game = socket.assigns.game
    full = Path.expand(String.trim(path), game.root)

    with {:ok, format} <- Import.format(full),
         {:ok, levels} <- Import.levels(full) do
      level = List.first(levels)

      assign(socket,
        import:
          %{
            step: :options,
            path: path,
            full: full,
            format: format,
            levels: levels,
            level: level,
            module: default_module(game, level),
            error: nil,
            busy: false,
            plan: nil
          }
          |> with_format(game, socket.assigns.summary)
      )
    else
      {:error, message} ->
        assign(socket, import: %{socket.assigns.import | path: path, error: message})
    end
  end

  def handle("import_options", params, socket) do
    state = socket.assigns.import
    level = Map.get(params, "level", state.level)
    changed_level = level != state.level

    state =
      %{
        state
        | level: level,
          module:
            if(changed_level,
              do: default_module(socket.assigns.game, level),
              else: Map.get(params, "module", state.module)
            ),
          plan: nil,
          error: nil
      }
      |> chosen(params)

    state =
      if changed_level and state.format == :doom,
        do: with_format(state, socket.assigns.game, socket.assigns.summary),
        else: state

    assign(socket, import: state)
  end

  def handle("import_preview", _params, socket) do
    state = socket.assigns.import
    game = socket.assigns.game

    case module_of(state.module) do
      {:ok, module} ->
        opts = options(state, module, socket.assigns.summary)

        socket
        |> assign(import: %{state | busy: true, error: nil})
        |> start_async(:import_plan, fn -> Import.plan(game, state.full, state.level, opts) end)

      {:error, message} ->
        assign(socket, import: %{state | error: message})
    end
  end

  def handle("import_write", _params, socket) do
    %{doc: doc, game: game, import: state} = socket.assigns

    socket
    |> assign(import: %{state | busy: true, error: nil})
    |> start_async(:import_write, fn ->
      {Import.write(doc, game, state.plan), state.plan.scene}
    end)
  end

  @doc "`socket` after the work `name` started gave back `result`."
  @spec async(atom(), {:ok, term()} | {:exit, term()}, Socket.t()) :: Socket.t()
  def async(:import_plan, {:ok, {:ok, plan}}, socket),
    do: assign(socket, import: %{socket.assigns.import | step: :plan, plan: plan, busy: false})

  def async(:import_plan, {:ok, {:error, message}}, socket), do: failed(socket, message)

  def async(:import_write, {:ok, {:ok, scene}}, socket) do
    send(self(), {:imported, scene.file, inspect(scene.module)})
    assign(socket, import: nil)
  end

  def async(:import_write, {:ok, {{:error, message}, _scene}}, socket),
    do: failed(socket, message)

  def async(_name, {:exit, reason}, socket),
    do: failed(socket, "stopped: #{inspect(reason, limit: 8)}")

  @doc "The dialog for `state`, the page's `import` assign."
  attr :state, :map, required: true

  def dialog(assigns) do
    ~H"""
    <div class="overlay" phx-click="import_close">
      <div class="palette import-dialog" phx-click="noop" role="dialog" aria-label="Import a level">
        <div class="trace-title">Import a level</div>
        <form :if={@state.step == :path} phx-submit="import_read">
          <label>
            File: an LDtk project, a Tiled map, a text map, a GameMaker data file or a WAD
            <input
              id="import-path"
              name="path"
              value={@state.path}
              placeholder="../levels/castle.ldtk"
              autocomplete="off"
              phx-mounted={Phoenix.LiveView.JS.focus()}
            />
          </label>
          <div class="row-actions"><button type="submit">Read the file</button></div>
        </form>
        <form
          :if={@state.step in [:options, :plan]}
          id="import-options"
          phx-change="import_options"
          phx-submit="import_preview"
        >
          <p class="muted">{Path.basename(@state.full)} · {format_words(@state.format)}</p>
          <label :if={length(@state.levels) > 1}>
            Level
            <select name="level">
              <option :for={level <- @state.levels} value={level} selected={level == @state.level}>
                {level}
              </option>
            </select>
          </label>
          <label>
            Scene module <input name="module" value={@state.module} autocomplete="off" />
          </label>
          <.text_options :if={@state.format == :text} state={@state} />
          <.doom_options :if={@state.format == :doom} state={@state} />
          <div class="row-actions">
            <button type="submit" disabled={@state.busy}>{if @state.busy,
              do: "Reading…",
              else: "Show what it writes"}</button>
          </div>
        </form>
        <div :if={@state.step == :plan and @state.plan} class="import-plan">
          <div class="trace-title">It writes</div>
          <ul>
            <li :for={file <- planned_files(@state.plan)}><code>{file}</code></li>
          </ul>
          <ul :if={@state.plan.report != []} class="muted">
            <li :for={line <- @state.plan.report}>{line}</li>
          </ul>
          <div class="row-actions">
            <button phx-click="import_write" disabled={@state.busy}>Write them</button>
          </div>
        </div>
        <p :if={@state.error} class="problem-text">{@state.error}</p>
      </div>
    </div>
    """
  end

  attr :state, :map, required: true

  defp text_options(assigns) do
    ~H"""
    <label>
      Tile set
      <select name="tiles">
        <option :for={set <- @state.tile_sets} value={inspect(set)} selected={set == @state.tiles}>
          {inspect(set)}
        </option>
      </select>
    </label>
    <div class="legend-grid">
      <label :for={char <- @state.chars}>
        <code>{char}</code>
        <select name={"legend[#{char}]"}>
          <option value="">no tile</option>
          <option
            :for={tile <- @state.tile_names}
            value={tile}
            selected={Map.get(@state.legend, char) == tile}
          >
            {tile}
          </option>
        </select>
      </label>
    </div>
    """
  end

  attr :state, :map, required: true

  defp doom_options(assigns) do
    ~H"""
    <p class="muted">
      Types 1 to 4 and 11 become the start points. Choose a kind for each other thing type to place it.
    </p>
    <div class="legend-grid">
      <label :for={{type, count} <- @state.types}>
        <code>{type}</code> <span class="muted">×{count}</span>
        <select name={"types[#{type}]"}>
          <option value="">not placed</option>
          <option
            :for={kind <- @state.kinds}
            value={inspect(kind)}
            selected={Map.get(@state.type_kinds, type) == kind}
          >
            {inspect(kind)}
          </option>
        </select>
      </label>
    </div>
    """
  end

  defp with_format(%{format: :text} = state, _game, summary) do
    sets = modules_of(summary, :tiles)
    {:ok, chars} = TextMap.chars(state.full)
    tiles = Enum.max_by(sets, &map_size(TextMap.by_glyph(chars, &1)), fn -> nil end)
    legend = if tiles, do: TextMap.by_glyph(chars, tiles), else: %{}

    Map.merge(state, %{
      tile_sets: sets,
      tiles: tiles,
      tile_names: tile_names(tiles),
      chars: chars,
      legend: legend
    })
  end

  defp with_format(%{format: :doom} = state, _game, summary) do
    types =
      case Doom.types(state.full, state.level) do
        {:ok, types} -> Enum.reject(types, fn {type, _count} -> type in [1, 2, 3, 4, 11] end)
        {:error, _message} -> []
      end

    Map.merge(state, %{
      types: types,
      kinds: modules_of(summary, :kind),
      type_kinds: Map.get(state, :type_kinds, %{})
    })
  end

  defp with_format(state, _game, _summary), do: state

  defp chosen(%{format: :text} = state, params) do
    tiles =
      Map.get(params, "tiles", inspect(state.tiles)) |> existing(state.tile_sets) || state.tiles

    tiles_changed = tiles != state.tiles

    legend =
      cond do
        tiles_changed ->
          TextMap.by_glyph(state.chars, tiles)

        is_map(params["legend"]) ->
          for {char, name} <- params["legend"],
              name != "",
              into: %{},
              do: {char, String.to_existing_atom(name)}

        true ->
          state.legend
      end

    %{state | tiles: tiles, tile_names: tile_names(tiles), legend: legend}
  end

  defp chosen(%{format: :doom} = state, %{"types" => types}) do
    type_kinds =
      for {type, kind} <- types,
          module = existing(kind, state.kinds),
          module != nil,
          into: %{},
          do: {String.to_integer(type), module}

    %{state | type_kinds: type_kinds}
  end

  defp chosen(state, _params), do: state

  defp options(%{format: :text} = state, module, _summary),
    do: [module: module, tiles: state.tiles, legend: state.legend]

  defp options(%{format: :doom} = state, module, _summary),
    do: [module: module, types: state.type_kinds]

  defp options(_state, module, summary), do: [module: module, kinds: modules_of(summary, :kind)]

  defp modules_of(summary, role) do
    for file <- summary.files, module <- file.modules, module.role == role, do: module.name
  end

  defp existing(text, modules), do: Enum.find(modules, &(inspect(&1) == text))

  defp tile_names(nil), do: []
  defp tile_names(tiles), do: tiles.__cauldron__(:tiles) |> Map.keys() |> Enum.sort()

  defp default_module(game, level) do
    name = level |> Path.rootname() |> Sheet.snake() |> Macro.camelize()
    inspect(game.project) <> "." <> name
  end

  defp module_of(text) do
    text = String.trim(text)

    if text =~ ~r/\A[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*\z/,
      do: {:ok, Module.concat([text])},
      else: {:error, "a scene module is named like Emberwick.Cave"}
  end

  defp failed(socket, message),
    do: assign(socket, import: %{socket.assigns.import | busy: false, error: message})

  defp planned_files(plan) do
    Enum.map(plan.assets, & &1.path) ++
      Enum.map(Enum.reject([plan.tiles, plan.scene], &is_nil/1), & &1.file)
  end

  defp format_words(:ldtk), do: "an LDtk project"
  defp format_words(:tiled), do: "a Tiled map"
  defp format_words(:text), do: "a text map"
  defp format_words(:game_maker), do: "a GameMaker game"
  defp format_words(:doom), do: "a Doom-format WAD"
end
