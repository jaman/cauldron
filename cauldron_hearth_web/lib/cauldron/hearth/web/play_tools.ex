defmodule Cauldron.Hearth.Web.PlayTools do
  @moduledoc """
  The bottom of the editor: the tabs over the problems list, the trace, the recordings
  and the players, and the last three themselves. A rule or action in the trace or a
  recording opens its source line through the `goto` event.
  """

  use Phoenix.Component

  @doc "The bottom tabs. `current` is `:problems`, `:trace` or `:recordings`."
  attr :current, :atom, required: true
  attr :problems, :integer, required: true
  attr :trace_on, :boolean, required: true
  attr :recording, :boolean, required: true

  def tabs(assigns) do
    ~H"""
    <div class="bottom-tabs" role="tablist">
      <button
        :for={
          {tab, label} <- [
            problems: "Problems",
            trace: "Trace",
            recordings: "Recordings",
            players: "Players"
          ]
        }
        role="tab"
        aria-selected={to_string(@current == tab)}
        class={if @current == tab, do: "current"}
        phx-click="bottom"
        phx-value-to={tab}
      >
        {label}
        <span :if={tab == :problems and @problems > 0} class="count">{@problems}</span>
        <span :if={tab == :trace and @trace_on} class="dot on" title="Tracing"></span>
        <span :if={tab == :recordings and @recording} class="dot recording" title="Recording"></span>
      </button>
    </div>
    """
  end

  @doc """
  The trace: whether it is on, and while the game is paused a scrubber over the ticks the
  game keeps, the rules the chosen tick ran, and every rule that ran to its end in the
  kept ticks with the ticks it ran at.
  """
  attr :trace_on, :boolean, required: true
  attr :paused, :boolean, required: true
  attr :kept, :any, required: true
  attr :step, :integer, default: nil
  attr :trace, :list, required: true
  attr :timeline, :list, required: true
  attr :files, :map, required: true
  attr :rate, :integer, required: true

  def trace(assigns) do
    assigns =
      assign(assigns,
        ran: ran_rules(assigns.timeline),
        scrubbing: assigns.paused and assigns.kept != nil and assigns.step != nil
      )

    ~H"""
    <div class="trace-body">
      <div class="bottom-row">
        <button :if={not @trace_on} phx-click="trace" phx-value-on="true">Turn the trace on</button>
        <button :if={@trace_on} phx-click="trace" phx-value-on="false">Turn the trace off</button>
        <button phx-click="rewind" phx-value-seconds="1">Back 1 s</button>
        <button phx-click="rewind" phx-value-seconds="5">Back 5 s</button>
        <form :if={@scrubbing} phx-change="trace_step" class="scrubber">
          <input
            type="range"
            name="step"
            min={elem(@kept, 0)}
            max={elem(@kept, 1)}
            value={@step}
            aria-label="Tick"
          />
        </form>
        <span :if={@scrubbing} class="muted">
          tick {@step} · {ago(@kept, @step, @rate)}
        </span>
        <button :if={@scrubbing} phx-click="play_from">Play from this tick</button>
      </div>
      <p :if={not @trace_on} class="muted">
        The trace keeps, for every tick, the rules that ran, what they bound and what they did.
      </p>
      <p :if={@trace_on and not @paused} class="muted">
        Tracing. Pause the game to read the ticks it keeps.
      </p>
      <div :if={@trace_on and @paused} class="trace-columns">
        <section aria-label="Rules that ran">
          <div class="trace-title">Ran in the kept ticks</div>
          <p :if={@ran == []} class="muted">No rule ran to its end.</p>
          <button
            :for={rule <- @ran}
            class="ran-rule"
            phx-click="trace_step"
            phx-value-step={earlier(rule.steps, @step)}
            title="Show the latest tick before this one where it ran"
          >
            <span>{rule.rule}</span>
            <span class="muted">{short(rule.module)}</span>
            <span class="muted">×{length(rule.steps)}</span>
          </button>
        </section>
        <section aria-label="This tick">
          <div class="trace-title">Tick {@step}</div>
          <p :if={@trace == []} class="muted">Nothing traced at this tick.</p>
          <ul class="trace-rules">
            <.trace_rule :for={rule <- @trace} rule={rule} files={@files} />
          </ul>
        </section>
      </div>
    </div>
    """
  end

  @doc """
  The players: everyone in the running world, robots and seats with a way to take them
  out; how many play in the play pane; adding a robot; and opening the game to the
  network, with where others join it.
  """
  attr :people, :list, required: true
  attr :seats, :integer, required: true
  attr :here, :integer, required: true
  attr :robots?, :boolean, required: true
  attr :network, :map, required: true

  def players(assigns) do
    ~H"""
    <div class="players-body">
      <div class="players-columns">
        <section aria-label="In the world">
          <div class="trace-title">In the world</div>
          <p :if={@people == []} class="muted">Nobody: the game starts when someone joins.</p>
          <ul class="people">
            <li :for={person <- @people}>
              <span>{person.name}</span>
              <span class="muted">{person.what}</span>
              <button
                :if={person.removable}
                class="quiet"
                phx-click="remove_player"
                phx-value-id={person.key}
              >Take out</button>
            </li>
          </ul>
        </section>
        <section aria-label="Add players">
          <div class="trace-title">Add</div>
          <form :if={@seats > 1} phx-change="players_here" class="inline-form">
            <label>
              Players in the play pane
              <select name="here">
                <option :for={n <- 1..@seats} value={n} selected={n == @here}>{n}</option>
              </select>
            </label>
          </form>
          <p :if={@seats == 1} class="muted">
            This game plays one person on a machine (players' seats: 1).
          </p>
          <form :if={@robots?} phx-submit="add_robot" class="inline-form">
            <input name="name" value={"robot #{length(@people) + 1}"} aria-label="Robot's name" />
            <label>Skill <input type="range" name="skill" min="0" max="1" step="0.1" value="0.5" /></label>
            <button type="submit">Add a robot</button>
          </form>
          <p :if={not @robots?} class="muted">This game takes no robots (players' robots: false).</p>
        </section>
        <section aria-label="Network">
          <div class="trace-title">Network</div>
          <button :if={not @network.open} phx-click="network" phx-value-do="open">Open the game to the network</button>
          <button :if={@network.open} phx-click="network" phx-value-do="close">Close it to the network</button>
          <p :if={not @network.open} class="muted">
            Others on this network join in a browser or a terminal; the editor stays on this machine.
          </p>
          <div :if={@network.open}>
            <p class="muted">In a browser:</p>
            <ul class="addresses">
              <li :for={url <- @network.play}><code>{url}</code></li>
            </ul>
            <p class="muted">In a terminal:</p>
            <ul class="addresses">
              <li :for={command <- @network.ssh}><code>{command}</code></li>
            </ul>
          </div>
        </section>
      </div>
    </div>
    """
  end

  @doc """
  The recordings: recording the play from now, saving it with its checks, and running
  every recording against the code now loaded. A recording that differs shows the first
  tick it differs at and what ran there.
  """
  attr :recording, :map, default: nil
  attr :error, :string, default: nil
  attr :draft, :map, default: %{"name" => "", "checks" => ""}
  attr :saved, :map, default: nil
  attr :results, :any, required: true
  attr :files, :map, required: true

  def recordings(assigns) do
    ~H"""
    <div class="recordings-body">
      <div class="bottom-row">
        <button :if={@recording == nil} phx-click="record">Record from now</button>
        <button phx-click="run_recordings" disabled={@results == :running}>
          {if @results == :running, do: "Running the recordings…", else: "Run the recordings"}
        </button>
      </div>
      <form :if={@recording} id="record-form" class="record-form" phx-submit="record_save">
        <p>
          Recording since tick {@recording.step}. Play what the recording should hold, then save it.
        </p>
        <label>
          Name
          <input
            name="name"
            required
            pattern="[A-Za-z0-9_\-]+"
            autocomplete="off"
            placeholder="evening"
            value={@draft["name"]}
          />
        </label>
        <label class="checks">
          Checks, one a line <textarea
            name="checks"
            rows="3"
            placeholder={checks_example()}
          >{@draft["checks"]}</textarea>
        </label>
        <div class="row-actions">
          <button type="submit">Save the recording</button>
          <button type="button" class="quiet" phx-click="record_cancel">Stop without saving</button>
        </div>
        <p :if={@error} class="problem-text">{@error}</p>
      </form>
      <p :if={@saved} class={if @saved.result == :ok, do: "agree-text", else: "problem-text"}>
        Saved {Path.basename(@saved.path)}. {result_words(@saved.result)}
      </p>
      <ul :if={is_list(@results)} class="recording-results">
        <li :if={@results == []} class="muted">No recordings under test/recordings yet.</li>
        <li :for={result <- @results} class={if result.result == :ok, do: "holds", else: "differs"}>
          <div class="recording-head">
            <span class="mark">{if result.result == :ok, do: "✓", else: "✕"}</span>
            <span>{Path.basename(result.path, ".terms")}</span>
            <span :if={result.differs_at} class="muted">differs at tick {result.differs_at}</span>
          </div>
          <ul :if={result.result != :ok} class="recording-problems">
            <li :for={problem <- elem(result.result, 1)}>{problem}</li>
          </ul>
          <div :if={result.trace != []}>
            <div class="trace-title">What ran at tick {result.differs_at}</div>
            <ul class="trace-rules">
              <.trace_rule :for={rule <- result.trace} rule={rule} files={@files} />
            </ul>
          </div>
        </li>
      </ul>
    </div>
    """
  end

  attr :rule, :map, required: true
  attr :files, :map, required: true

  defp trace_rule(assigns) do
    assigns = assign(assigns, file: Map.get(assigns.files, assigns.rule.module))

    ~H"""
    <li class="trace-rule">
      <div class="trace-line">
        <button
          class="link"
          phx-click="goto"
          phx-value-file={@file}
          phx-value-line={@rule.line}
          disabled={@file == nil}
        >
          {@rule.rule}
        </button>
        <span class="muted">{short(@rule.module)}:{@rule.line}</span>
        <span class={"ran #{if @rule.matched > 0, do: "yes", else: "no"}"}>{ran_words(@rule.matched)}</span>
        <span :if={@rule.passes != []} class="muted">over {things(length(@rule.passes))}</span>
        <span class="muted">{@rule.microseconds} µs</span>
      </div>
      <div :if={@rule.bindings != %{}} class="bindings">{bindings_text(@rule.bindings)}</div>
      <ul :if={@rule.actions != []} class="trace-actions">
        <li :for={action <- @rule.actions}>
          <button
            class="link"
            phx-click="goto"
            phx-value-file={@file}
            phx-value-line={action.line}
            disabled={@file == nil or action.line == nil}
          >
            {action.name}
          </button>
          <span :if={action.line} class="muted">line {action.line}</span>
        </li>
      </ul>
      <ul :if={@rule.rules != []} class="trace-rules">
        <.trace_rule :for={inner <- @rule.rules} rule={inner} files={@files} />
      </ul>
    </li>
    """
  end

  defp ran_rules(timeline) do
    timeline
    |> Enum.flat_map(fn {step, ran} -> Enum.map(ran, &{&1, step}) end)
    |> Enum.group_by(fn {rule, _step} -> rule end, fn {_rule, step} -> step end)
    |> Enum.map(fn {rule, steps} -> Map.put(rule, :steps, Enum.uniq(steps)) end)
    |> Enum.sort_by(&List.last(&1.steps), :desc)
  end

  defp earlier(steps, nil), do: List.last(steps)

  defp earlier(steps, step) do
    case Enum.filter(steps, &(&1 < step)) do
      [] -> List.last(steps)
      before -> List.last(before)
    end
  end

  defp ago({_oldest, newest}, step, rate) do
    seconds = (newest - step) / rate
    if seconds == 0, do: "now", else: "#{:erlang.float_to_binary(seconds, decimals: 1)} s back"
  end

  defp short(module), do: module |> inspect() |> String.split(".") |> List.last()

  defp checks_example,
    do:
      Enum.join(
        ["end: game.warmth > 0", "always: count(Wisp) < 20", "tick 300: game.phase == :dusk"],
        "\n"
      )

  defp things(1), do: "1 thing"
  defp things(count), do: "#{count} things"

  defp ran_words(0), do: "did not run to its end"
  defp ran_words(1), do: "ran"
  defp ran_words(times), do: "ran #{times} times"

  defp result_words(:ok), do: "It holds."
  defp result_words({:error, problems}), do: Enum.join(problems, " · ")

  defp bindings_text(bindings) do
    bindings
    |> Enum.sort()
    |> Enum.map_join(" · ", fn {name, value} -> "#{name} #{reference(value)}" end)
  end

  defp reference({:player, _id, name}), do: "player #{name}"
  defp reference({kind, id}) when is_atom(kind) and is_integer(id), do: "#{short(kind)} #{id}"
  defp reference(value) when is_binary(value), do: value
  defp reference(value), do: inspect(value)
end
