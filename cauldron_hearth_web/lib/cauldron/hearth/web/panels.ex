defmodule Cauldron.Hearth.Web.Panels do
  @moduledoc """
  The editor's panels as function components: the top bar, project tree, breadcrumb,
  scene viewport, rules sheet, kind declarations, inspector, problems list, play pane,
  status bar, command palette and key list. Every value is edited as code in place:
  Enter keeps a change, Escape drops it.
  """

  use Phoenix.Component

  alias Cauldron.Hearth.Element

  @roles [
    project: "Project",
    scene: "Scenes",
    scene_3d: "3D levels",
    kind: "Kinds",
    family: "Families",
    rules: "Rules",
    art: "Art",
    tiles: "Tiles",
    screen: "Screens",
    talk: "Dialogue",
    sequence: "Sequences",
    motion: "Motions",
    sounds: "Sounds",
    song: "Songs",
    soundtrack: "Soundtrack",
    table: "Tables",
    palette: "Palette",
    ability: "Abilities",
    client: "Client",
    code: "Other code"
  ]

  @doc "The bar across the top: the workspaces, undo, redo, save and the command palette."
  attr :workspace, :atom, required: true
  attr :summary, :map, required: true

  def top_bar(assigns) do
    ~H"""
    <header class="bar">
      <span class="brand">Hearth</span>
      <span class="project">{inspect(@summary.project)}</span>
      <nav class="workspaces" aria-label="Workspaces">
        <button
          :for={
            {name, label, key} <- [
              {:scene, "Scene", "1"},
              {:rules, "Rules", "2"},
              {:code, "Code", "3"},
              {:play, "Play", "4"}
            ]
          }
          class={"tab #{if @workspace == name, do: "on"}"}
          phx-click="workspace"
          phx-value-to={name}
          title={"#{label} (#{key})"}
        >
          {label}
        </button>
      </nav>
      <span class="spacer"></span>
      <button class="quiet" phx-click="undo" title="Undo (⌘Z)">Undo</button>
      <button class="quiet" phx-click="redo" title="Redo (⇧⌘Z)">Redo</button>
      <button
        class={"save #{if unsaved(@summary) > 0, do: "pending"}"}
        phx-click="save"
        title="Save all (⌘S)"
      >
        Save{if unsaved(@summary) > 0, do: " #{unsaved(@summary)}"}
      </button>
      <button class="quiet" phx-click="commands" title="Commands (⌘K)">⌘K</button>
    </header>
    """
  end

  @doc "The project tree: modules grouped by what they are, unsaved files marked, kinds draggable into a scene."
  attr :summary, :map, required: true
  attr :file, :string, default: nil
  attr :module, :atom, default: nil

  def tree(assigns) do
    assigns = assign(assigns, groups: groups(assigns.summary))

    ~H"""
    <div role="tree">
      <div :for={{label, entries} <- @groups} class="group" role="group">
        <div class="group-label">{label}</div>
        <button
          :for={entry <- entries}
          role="treeitem"
          aria-selected={to_string(entry.name == @module)}
          class={"item #{if entry.name == @module, do: "on"}"}
          phx-click="open"
          phx-value-file={entry.file}
          phx-value-module={inspect(entry.name)}
          draggable={to_string(entry.role == :kind)}
          data-kind={if entry.role == :kind, do: inspect(entry.name)}
          title={entry.doc || entry.file}
        >
          <span class="name">{short(entry.name)}</span>
          <span :if={entry.dirty} class="unsaved-mark" title="Unsaved">●</span>
          <span :if={entry.problems > 0} class="problem-count" title="Problems">{entry.problems}</span>
          <span :if={entry.error} class="problem-count" title="Does not parse">!</span>
        </button>
      </div>
    </div>
    """
  end

  @doc "Where the selection is: module, and the selected statement and its line."
  attr :definition, :map, default: nil
  attr :selected, :map, default: nil
  attr :file, :string, default: nil

  def breadcrumb(assigns) do
    ~H"""
    <nav class="breadcrumb" aria-label="Selection">
      <span :if={@definition}>{inspect(@definition.name)}</span>
      <span :if={@definition} class="muted">{@definition.role}</span>
      <span :if={@selected}>› {label(@selected)} (line {@selected.line})</span>
    </nav>
    """
  end

  @doc "The choice offered when a file changed on disk under unsaved edits."
  attr :file, :string, required: true

  def conflict(assigns) do
    ~H"""
    <div class="notice conflict" role="alert">
      <span>{@file} changed on disk while it has unsaved edits here.</span>
      <button phx-click="keep" phx-value-which="mine">Keep these edits</button>
      <button phx-click="keep" phx-value-which="disk">Take the disk's</button>
    </div>
    """
  end

  @doc "A scene's viewport: tools, the tiles to paint with, the kinds to place, and the canvas."
  attr :view, :map, required: true
  attr :brush, :string, default: nil
  attr :atlas_version, :integer, required: true

  def scene(assigns) do
    ~H"""
    <div class="scene-panel">
      <div class="toolbar" role="toolbar" aria-label="Scene tools">
        <button
          class={"tool #{if @brush == nil, do: "on"}"}
          phx-click="brush"
          phx-value-key=""
          title="Select and move (V)"
        >Select</button>
        <span class="label">Paint</span>
        <span :for={layer <- @view.layers} class="legend">
          <button
            :for={tile <- layer.legend}
            class={"swatch #{if @brush == tile.key, do: "on"}"}
            phx-click="brush"
            phx-value-key={tile.key}
            data-atlas={tile.atlas}
            title={"#{tile.name} (#{tile.key})"}
          >
            <canvas
              id={"swatch-#{dom_id(layer.id)}-#{tile.name}"}
              phx-hook="Picture"
              class="swatch-picture"
              data-atlas={tile.atlas}
              width="20"
              height="20"
            ></canvas>
          </button>
        </span>
      </div>
      <div class="kinds" aria-label="Kinds to place">
        <span class="label">Drag in</span>
        <span
          :for={kind <- @view.kinds}
          class="kind-chip"
          draggable="true"
          data-kind={kind.kind}
          title={"Drag #{kind.name} into the scene"}
        >
          <canvas
            :if={kind.picture}
            id={"kind-#{kind.name}"}
            phx-hook="Picture"
            class="kind-picture"
            data-atlas={kind.picture.atlas}
            width="20"
            height="20"
          ></canvas>
          {kind.name}
        </span>
      </div>
      <div
        id="scene-view"
        phx-hook="Scene"
        phx-update="ignore"
        class="viewport"
        tabindex="0"
        aria-label="Scene"
      >
      </div>
      <div class="hint muted">
        Click to select · drag to move · drag a kind in to place it · Delete removes · wheel zooms · space-drag pans · F fits
      </div>
    </div>
    """
  end

  @doc "A rules module as a sheet: each rule a card with its statements as sentences and code."
  attr :rules, :list, required: true
  attr :palette, :list, required: true
  attr :queries, :map, required: true
  attr :selected, :string, default: nil

  def rules(assigns) do
    ~H"""
    <div class="sheet" role="grid" aria-label="Rules">
      <div :if={@rules == []} class="empty">
        <p>No rules yet. A rule is a trigger and what happens:</p>
        <pre>rule "embers fall" do
      on every(3.0)
      make Ember, at: random_point(:square)
    end</pre>
      </div>
      <article
        :for={rule <- @rules}
        class={"rule #{if @selected == rule.id, do: "on"}"}
        id={"rule-#{dom_id(rule.id)}"}
        role="row"
      >
        <header class="rule-head">
          <form phx-submit="rename_rule" class="rule-name-form">
            <input type="hidden" name="target" value={rule.id} />
            <input
              class="rule-name"
              name="name"
              value={rule.name}
              aria-label="Rule name"
              phx-focus="select"
              phx-value-id={rule.id}
            />
          </form>
          <span class="muted">line {rule.line}</span>
          <span class="row-actions">
            <button
              class="icon"
              phx-click="move"
              phx-value-id={rule.id}
              phx-value-dir="up"
              title="Move up"
            >↑</button>
            <button
              class="icon"
              phx-click="move"
              phx-value-id={rule.id}
              phx-value-dir="down"
              title="Move down"
            >↓</button>
            <button
              class="icon danger"
              phx-click="remove"
              phx-value-id={rule.id}
              title="Remove the rule"
            >✕</button>
          </span>
        </header>
        <ol class="statements">
          <li
            :for={statement <- rule.statements}
            class={"statement role-#{statement.role} #{if @selected == statement.id, do: "on"}"}
            role="gridcell"
          >
            <span class="role-word">{role_word(statement.role)}</span>
            <form phx-submit="replace" class="statement-form">
              <input type="hidden" name="target" value={statement.id} />
              <input
                class="code-input"
                name="code"
                value={statement.text}
                aria-label={statement.sentence}
                phx-focus="select"
                phx-value-id={statement.id}
              />
            </form>
            <span class="sentence muted">{statement.sentence}</span>
            <span class="row-actions">
              <button
                class="icon"
                phx-click="move"
                phx-value-id={statement.id}
                phx-value-dir="up"
                title="Move up"
              >↑</button>
              <button
                class="icon"
                phx-click="move"
                phx-value-id={statement.id}
                phx-value-dir="down"
                title="Move down"
              >↓</button>
              <button
                class="icon danger"
                phx-click="remove"
                phx-value-id={statement.id}
                title="Remove"
              >✕</button>
            </span>
          </li>
        </ol>
        <form class="add-statement" phx-submit="add_statement" phx-change="statement_query">
          <input type="hidden" name="target" value={rule.id} />
          <input
            id={"add-#{dom_id(rule.id)}"}
            class="code-input"
            name="code"
            value={Map.get(@queries, rule.id, "")}
            placeholder="+ a statement: type to search the palette, Enter adds it"
            autocomplete="off"
          />
          <div
            :if={suggestions(@palette, Map.get(@queries, rule.id, "")) != []}
            class="suggestions"
            role="listbox"
          >
            <button
              :for={entry <- suggestions(@palette, Map.get(@queries, rule.id, ""))}
              type="button"
              role="option"
              phx-click={
                Phoenix.LiveView.JS.dispatch("hearth:fill",
                  to: "#add-#{dom_id(rule.id)}",
                  detail: %{value: entry.template}
                )
              }
            >
              <code>{entry.template}</code>
              <span class="kind-word">{entry.kind}</span>
              <span class="muted">{entry.doc}</span>
            </button>
          </div>
        </form>
      </article>
      <button class="add-rule" phx-click="add_rule">+ Add a rule</button>
    </div>
    """
  end

  @doc "A kind's declarations: its properties and abilities as editable rows, and its other statements."
  attr :kind, :map, required: true
  attr :selected, :string, default: nil
  attr :abilities, :list, required: true

  def kind(assigns) do
    ~H"""
    <div class="kind-panel">
      <section>
        <h3>Properties</h3>
        <table class="grid" role="grid">
          <thead>
            <tr>
              <th>Name</th><th>Type</th><th>Default</th><th></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={property <- @kind.properties} class={if @selected == property.id, do: "on"}>
              <td><code>{inspect(property.name)}</code></td>
              <td>
                <form phx-submit="set_arg">
                  <input type="hidden" name="target" value={property.id} /><input
                    type="hidden"
                    name="index"
                    value="1"
                  />
                  <input
                    class="code-input"
                    name="code"
                    value={property.type}
                    phx-focus="select"
                    phx-value-id={property.id}
                  />
                </form>
              </td>
              <td>
                <form phx-submit="set_arg">
                  <input type="hidden" name="target" value={property.id} /><input
                    type="hidden"
                    name="index"
                    value="2"
                  />
                  <input
                    class="code-input"
                    name="code"
                    value={property.default}
                    phx-focus="select"
                    phx-value-id={property.id}
                  />
                </form>
              </td>
              <td>
                <button
                  class="icon danger"
                  phx-click="remove"
                  phx-value-id={property.id}
                  title="Remove"
                >✕</button>
              </td>
            </tr>
          </tbody>
        </table>
        <form class="add-row" phx-submit="add_declaration">
          <input type="hidden" name="call" value="property" />
          <input class="code-input" name="code" placeholder="property :name, :number, 0" />
          <button>Add property</button>
        </form>
      </section>
      <section>
        <h3>Abilities</h3>
        <div
          :for={ability <- @kind.abilities}
          class={"ability #{if @selected == ability.id, do: "on"}"}
        >
          <header>
            <code>{ability.module}</code>
            <button class="icon danger" phx-click="remove" phx-value-id={ability.id} title="Remove">✕</button>
          </header>
          <form
            :for={setting <- ability.settings}
            phx-submit="set_opt"
            phx-change={setting.range && "set_opt"}
            class={"opt #{if setting.written?, do: "written", else: "default"}"}
          >
            <input type="hidden" name="target" value={ability.id} />
            <input type="hidden" name="key" value={setting.key} />
            <label title={setting.type}>{setting.key}</label>
            <input
              :if={setting.range}
              type="range"
              name="code"
              min={elem(setting.range, 0)}
              max={elem(setting.range, 1)}
              step={slider_step(setting.range)}
              value={setting.value}
              phx-debounce="120"
              aria-label={"#{setting.key}, #{setting.type}"}
            />
            <output :if={setting.range}>{setting.text}</output>
            <input
              :if={!setting.range}
              class="code-input"
              name="code"
              value={setting.text}
              phx-focus="select"
              phx-value-id={ability.id}
            />
          </form>
          <form :for={opt <- ability.opts} phx-submit="set_opt" class="opt">
            <input type="hidden" name="target" value={ability.id} />
            <input type="hidden" name="key" value={opt.key} />
            <label>{opt.key}</label>
            <input
              class="code-input"
              name="code"
              value={opt.text}
              phx-focus="select"
              phx-value-id={ability.id}
            />
          </form>
          <form phx-submit="set_opt" class="opt add">
            <input type="hidden" name="target" value={ability.id} />
            <input class="key-input" name="key" placeholder="setting" />
            <input class="code-input" name="code" placeholder="value" />
            <button>Set</button>
          </form>
        </div>
        <form class="add-row" phx-submit="add_declaration">
          <input type="hidden" name="call" value="ability" />
          <select name="code">
            <option :for={ability <- @abilities} value={"ability #{ability}"}>{ability}</option>
          </select>
          <button>Add ability</button>
        </form>
      </section>
      <section>
        <h3>Declarations</h3>
        <form
          :for={other <- @kind.others}
          phx-submit="replace"
          class={"declaration #{if @selected == other.id, do: "on"}"}
        >
          <input type="hidden" name="target" value={other.id} />
          <input
            class="code-input"
            name="code"
            value={other.text}
            phx-focus="select"
            phx-value-id={other.id}
          />
        </form>
      </section>
    </div>
    """
  end

  defp slider_step({low, high}) do
    span = (high - low) / 100
    :math.pow(10, Float.floor(:math.log10(span)))
  end

  @doc "A module Hearth shows only as code."
  attr :definition, :map, default: nil

  def code_only(assigns) do
    ~H"""
    <div class="empty">
      <p :if={@definition}>
        <strong>{inspect(@definition.name)}</strong> is edited in the code pane.
      </p>
      <p :if={@definition && @definition.doc} class="muted">{@definition.doc}</p>
      <p :if={@definition} class="muted">Select a line in the code to inspect its statement.</p>
    </div>
    """
  end

  @doc "The selection's arguments and options, each editable as code, and its place among its neighbors."
  attr :element, :map, default: nil
  attr :definition, :map, default: nil

  def inspector(assigns) do
    ~H"""
    <div class="inspector-body">
      <div :if={@element == nil and @definition} class="module-info">
        <h3>{inspect(@definition.name)}</h3>
        <p class="muted">{@definition.role}</p>
        <p :if={@definition.doc}>{@definition.doc}</p>
        <p class="muted">Select a thing, a rule or a line to inspect it.</p>
      </div>
      <div :if={@element}>
        <h3>{label(@element)} <span class="muted">line {@element.line}</span></h3>
        <form :for={{arg, index} <- Enum.with_index(@element.args)} phx-submit="set_arg" class="field">
          <label>argument {index + 1}</label>
          <input type="hidden" name="target" value={@element.id} />
          <input type="hidden" name="index" value={index} />
          <input class="code-input" name="code" value={arg.text} />
        </form>
        <form :for={opt <- @element.opts} phx-submit="set_opt" class="field">
          <label>{opt.key}</label>
          <input type="hidden" name="target" value={@element.id} />
          <input type="hidden" name="key" value={opt.key} />
          <input class="code-input" name="code" value={opt.text} />
        </form>
        <form :if={@element.call} phx-submit="set_opt" class="field add">
          <input type="hidden" name="target" value={@element.id} />
          <input class="key-input" name="key" placeholder="option" />
          <input class="code-input" name="code" placeholder="value" />
          <button>Add</button>
        </form>
        <form :if={@element.args == [] and @element.opts == []} phx-submit="replace" class="field">
          <label>code</label>
          <input type="hidden" name="target" value={@element.id} />
          <textarea class="code-input" name="code" rows="4">{@element.text}</textarea>
          <button>Keep</button>
        </form>
        <div class="row-actions">
          <button phx-click="move" phx-value-id={@element.id} phx-value-dir="up">Move up</button>
          <button phx-click="move" phx-value-id={@element.id} phx-value-dir="down">Move down</button>
          <button class="danger" phx-click="remove" phx-value-id={@element.id}>Remove</button>
        </div>
      </div>
    </div>
    """
  end

  @doc "The compiler's errors and warnings, each opening its file at its line."
  attr :problems, :map, required: true

  def problems(assigns) do
    assigns =
      assign(assigns,
        list:
          for(
            {file, list} <- Enum.sort(assigns.problems),
            problem <- list,
            do: Map.put(problem, :file, file)
          )
      )

    ~H"""
    <div class="problems-body">
      <p :if={@list == []} class="muted">No problems.</p>
      <button
        :for={problem <- @list}
        class={"problem #{problem.severity}"}
        phx-click="goto"
        phx-value-file={problem.file}
        phx-value-line={problem.line}
      >
        <span class="severity">{if problem.severity == :error, do: "✕ error", else: "⚠ warning"}</span>
        <span class="where">{problem.file}:{problem.line}</span>
        <span class="message">{problem.message |> String.split("\n") |> hd()}</span>
      </button>
    </div>
    """
  end

  @doc """
  The play pane: the game drawn by its own client, with its controls. `picture` chooses
  the client: `:browser` (the browser draws the game), `:server` (the server draws each
  frame and the browser shows it) or `:terminal` (the game's terminal client, in a
  terminal in the pane). The game takes the keyboard when the pane opens and after each
  of its controls.
  """
  attr :url, :string, required: true
  attr :picture, :atom, required: true
  attr :paused, :boolean, required: true
  attr :summary, :map, required: true
  attr :scenes, :list, required: true

  def play(assigns) do
    ~H"""
    <div class="play-panel playing">
      <div class="toolbar" role="toolbar" aria-label="Play">
        <button :if={not @paused} phx-click="play" phx-value-do="pause">Pause</button>
        <button :if={@paused} phx-click="play" phx-value-do="resume">Resume</button>
        <button phx-click="play" phx-value-do="step" disabled={not @paused} title="One tick">Step</button>
        <button phx-click="play" phx-value-do="restart_scene">Restart scene</button>
        <button phx-click="play" phx-value-do="restart_round">Restart round</button>
        <form phx-change="go_to_scene">
          <select name="scene" aria-label="Go to scene">
            <option value="">Go to scene…</option>
            <option :for={scene <- @scenes} value={scene}>{scene}</option>
          </select>
        </form>
        <form phx-change="picture">
          <select name="picture" aria-label="Picture">
            <option value="browser" selected={@picture == :browser}>Drawn by the browser</option>
            <option value="server" selected={@picture == :server}>Drawn by the server</option>
            <option value="terminal" selected={@picture == :terminal}>Terminal client</option>
          </select>
        </form>
        <span :if={@summary.unsaved_running} class="flag">Running unsaved code</span>
      </div>
      <div
        :if={@picture == :terminal}
        id="play-terminal"
        class="play-terminal"
        phx-hook="PlayTerminal"
        phx-update="ignore"
      >
      </div>
      <p :if={@picture == :terminal} class="play-hint">
        F2 pictures or text cells · F3 the next cell set: braille, half, quarter, sextant, octant blocks · Tab settings, Esc back
      </p>
      <iframe
        :if={@picture != :terminal}
        id={"play-frame-#{@picture}"}
        src={@url <> "&drawing=" <> if(@picture == :server, do: "server", else: "client")}
        title="The game"
        allow="autoplay; gamepad"
        tabindex="0"
        phx-hook="PlayFrame"
        phx-update="ignore"
      ></iframe>
    </div>
    """
  end

  @doc "The status bar: compile state, unsaved files, unsaved code running, the latest change."
  attr :summary, :map, required: true
  attr :buffer, :map, default: nil
  attr :history, :string, default: nil

  def status_bar(assigns) do
    ~H"""
    <footer class="status" role="status">
      <span class={"compile #{status_class(@summary.status)}"}>{status_words(@summary.status)}</span>
      <span>{if unsaved(@summary) == 0, do: "All saved", else: "#{unsaved(@summary)} unsaved"}</span>
      <span :if={@summary.unsaved_running} class="flag">The game runs unsaved code</span>
      <span :if={@history} class="muted">Last change: {@history}</span>
      <span class="spacer"></span>
      <span class="muted">? keys · ⌘K commands</span>
    </footer>
    """
  end

  @doc "The command palette."
  attr :commands, :list, required: true
  attr :query, :string, required: true

  def commands(assigns) do
    ~H"""
    <div class="overlay" phx-click="commands">
      <div class="palette" phx-click="noop" role="dialog" aria-label="Commands">
        <form phx-change="command_query" phx-submit="command_run">
          <input
            id="command-query"
            name="query"
            value={@query}
            placeholder="Type a command"
            autocomplete="off"
            phx-mounted={Phoenix.LiveView.JS.focus()}
          />
        </form>
        <div class="command-list" role="listbox">
          <button
            :for={command <- Enum.take(@commands, 40)}
            role="option"
            phx-click="run"
            phx-value-command={command.id}
          >
            <span>{command.label}</span>
            <kbd :if={command.key != ""}>{command.key}</kbd>
          </button>
        </div>
      </div>
    </div>
    """
  end

  @doc "The keys of the editor."
  def keys(assigns) do
    ~H"""
    <div class="overlay" phx-click="key" phx-value-key="keys">
      <div class="palette keys-list" role="dialog" aria-label="Keys">
        <h3>Keys</h3>
        <dl>
          <dt>⌘S</dt><dd>Save all</dd>
          <dt>⌘Z / ⇧⌘Z</dt><dd>Undo / redo</dd>
          <dt>⌘K</dt><dd>Commands</dd>
          <dt>⌘J</dt><dd>Show or hide the code pane</dd>
          <dt>1 2 3 4, F5</dt><dd>Scene, Rules, Code, Play</dd>
          <dt>V / B</dt><dd>Select / paint the chosen tile</dd>
          <dt>F</dt><dd>Fit the scene in view</dd>
          <dt>Delete</dt><dd>Remove the selection</dd>
          <dt>Escape</dt><dd>Drop the selection, close this</dd>
          <dt>Enter / Escape in a field</dt><dd>Keep / drop the change</dd>
          <dt>Alt while dragging</dt><dd>No snapping</dd>
          <dt>Shift while dragging</dt><dd>Hold an axis</dd>
        </dl>
      </div>
    </div>
    """
  end

  defp groups(summary) do
    entries =
      for file <- summary.files, module <- file.modules do
        Map.merge(module, %{
          file: file.file,
          dirty: file.dirty,
          problems: file.problems,
          error: file.error
        })
      end

    for {role, label} <- @roles,
        group = entries |> Enum.filter(&(&1.role == role)) |> Enum.sort_by(&inspect(&1.name)),
        group != [],
        do: {label, group}
  end

  defp short(name),
    do:
      name
      |> Module.split()
      |> Enum.drop(1)
      |> Enum.join(".")
      |> then(&if(&1 == "", do: inspect(name), else: &1))

  defp unsaved(summary), do: Enum.count(summary.files, & &1.dirty)

  defp dom_id(id), do: String.replace(id, ~r/[^A-Za-z0-9_-]/, "-")

  defp label(%Element{call: nil}), do: "code"
  defp label(%Element{call: call}), do: Atom.to_string(call)

  defp role_word(:trigger), do: "when"
  defp role_word(:filter), do: "if"
  defp role_word(:generator), do: "each"
  defp role_word(:otherwise), do: "else"
  defp role_word(:bind), do: "let"
  defp role_word(:action), do: "do"

  defp suggestions(_palette, ""), do: []

  defp suggestions(palette, query) do
    query = String.downcase(String.trim(query))

    if String.contains?(query, " "),
      do: [],
      else:
        palette
        |> Enum.filter(&String.contains?(Atom.to_string(&1.name), query))
        |> Enum.uniq_by(& &1.template)
        |> Enum.take(8)
  end

  defp status_words(:compiling), do: "Compiling…"
  defp status_words(:compiled), do: "Compiled"
  defp status_words({:problems, 1}), do: "1 problem"
  defp status_words({:problems, count}), do: "#{count} problems"

  defp status_class(:compiling), do: "busy"
  defp status_class(:compiled), do: "ok"
  defp status_class(_problems), do: "bad"
end
