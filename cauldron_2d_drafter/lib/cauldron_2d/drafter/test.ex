defmodule Cauldron2D.Drafter.Test do
  @moduledoc """
  A game's terminal client (`Cauldron2D.Drafter.Client`) run in a test with no terminal:
  start it with `start/2`, press keys, and read the screen and the client's state.

      ctx =
        Cauldron2D.Drafter.Test.start(
          %{game: MyGame.Client, username: "alice", sink: Cauldron.Audio.Sink.silent()},
          size: {120, 40}
        )

      on_exit(fn -> Cauldron2D.Drafter.Test.stop(ctx) end)
      Cauldron2D.Drafter.Test.send_key(ctx, :enter)
      assert Cauldron2D.Drafter.Test.screen_text(ctx) =~ "SCORE"

  Every input function returns once the client has handled the input and drawn what it
  changed, so the screen and the state can be read straight after it. Anything that
  reaches the client from elsewhere, such as a frame from a world the test stepped, is
  handled and drawn once `sync/1` returns.

  Under this module the client draws each change at once rather than at the frame rate
  its settings choose.

  Only one client runs at a time, so a test using this is `async: false`, and `stop/1`
  runs before the next test starts one.
  """

  @type ctx :: map()

  @doc """
  The client started with `props`, as `Cauldron2D.Drafter.Client` takes them (`:game`,
  `:username`, `:sink`, `:settings` and the rest), on an in-memory terminal of
  `opts`'s `:size` (`{columns, rows}`, default `{80, 24}`). Returns once the client has
  drawn its first screen; raises when it cannot start.

  `opts`'s `:app` runs another Drafter app in its place, such as the easel editor, with
  `props` as that app takes them; everything else in this module works the same on it.

      start(%{dir: dir, tile: 8}, app: Cauldron2D.Easel.Drafter, size: {100, 30})
  """
  @spec start(map(), keyword()) :: ctx()
  def start(props, opts \\ []) do
    {app, opts} = Keyword.pop(opts, :app, Cauldron2D.Drafter.Client)
    Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
    Drafter.Widget.Registry.register(Cauldron2D.Drafter.Surface)
    ctx = Drafter.Test.start_headless(app, props, opts)
    settled(ctx)
    ctx
  end

  @doc """
  Stops the client and everything `start/2` started. Safe on a client that has already
  exited; call it from `on_exit/1` so a failing test still frees them for the next one.
  """
  @spec stop(ctx()) :: :ok
  def stop(ctx), do: Drafter.Test.stop(ctx)

  @doc """
  A key pressed, returning once the client has handled it and drawn the result. `key` is
  a key as the terminal names it: `:enter`, `:up`, `:escape`, `:f1`, or a printable
  character as an atom (`:q`, `:" "`); `modifiers` are drawn from `:ctrl`, `:alt` and
  `:shift`.

      send_key(ctx, :enter)
      send_key(ctx, :s, [:ctrl])
  """
  @spec send_key(ctx(), atom(), [atom()]) :: :ok
  def send_key(ctx, key, modifiers \\ []) do
    Drafter.Test.send_key(ctx, key, modifiers)
    settled(ctx)
  end

  @doc """
  A character typed that is not plain ASCII, as a codepoint, returning once the client
  has handled it and drawn the result; a plain letter is `send_key/3`.

      send_char(ctx, ?é)
  """
  @spec send_char(ctx(), integer() | binary()) :: :ok
  def send_char(ctx, char) do
    Drafter.Test.send_char(ctx, char)
    settled(ctx)
  end

  @doc """
  A mouse event, returning once the client has handled it and drawn the result:
  `%{type: :mouse_down | :mouse_up | :drag, button: button, x: x, y: y}`,
  `%{type: :move, x: x, y: y}` or `%{type: :scroll, direction: :up | :down | :left |
  :right, x: x, y: y}`, in cells.

      send_mouse(ctx, %{type: :scroll, direction: :down, x: 10, y: 5})
  """
  @spec send_mouse(ctx(), map()) :: :ok
  def send_mouse(ctx, event) do
    Drafter.Test.send_mouse(ctx, event)
    settled(ctx)
  end

  @doc """
  A left click at the center of the widget `widget_id` names, returning once the client
  has handled it and drawn the result. An id not on screen clicks nothing.

      send_click(ctx, :tool_eyedropper)
  """
  @spec send_click(ctx(), atom()) :: :ok
  def send_click(ctx, widget_id) when is_atom(widget_id) do
    Drafter.Test.send_click(ctx, widget_id)
    settled(ctx)
  end

  @doc "The client's state: its screen, look, view of the world and the rest. Raises when the client does not answer within a second."
  @spec get_state(ctx()) :: term()
  def get_state(ctx), do: Drafter.Test.get_state(ctx)

  @doc """
  What is on screen, as plain text, one screen row per line.

      assert screen_text(ctx) =~ "SCORE 3"
  """
  @spec screen_text(ctx()) :: String.t()
  def screen_text(ctx), do: Drafter.Test.screen_text(ctx)

  @doc "The characters of each screen row, trailing blanks removed."
  @spec screen_lines(ctx()) :: [String.t()]
  def screen_lines(ctx), do: Drafter.Test.screen_lines(ctx)

  @doc """
  Calls `condition` with `ctx` until it answers truthy: `:ok` then, or `:timeout` after
  `opts`'s `:timeout` milliseconds (default 1000), trying every `:interval` (default 50).

      wait_for(ctx, fn ctx -> get_state(ctx).screen == :play end, timeout: 2_000)
  """
  @spec wait_for(ctx(), (ctx() -> as_boolean(term())), keyword()) :: :ok | :timeout
  def wait_for(ctx, condition, opts \\ []), do: Drafter.Test.wait_for(ctx, condition, opts)

  @doc """
  Returns once everything sent to the client before it has been handled and its screen
  drawn: input, and messages from elsewhere such as the frames of a world the test
  stepped. Call it between causing a change and asserting on state or screen.
  """
  @spec sync(ctx()) :: :ok
  def sync(ctx) do
    Drafter.Test.sync(ctx)
    settled(ctx)
  end

  @doc """
  Steps `world` `steps` times and returns once the client has handled and drawn the
  frames those steps sent it. `world` is a `Cauldron.World` the test has paused with
  `Cauldron.World.pause/1`, so that it moves only when stepped.

      :ok = Cauldron.World.pause(world)
      step(ctx, world, 20)
      assert screen_text(ctx) =~ "GAME OVER"
  """
  @spec step(ctx(), GenServer.server(), pos_integer()) :: :ok
  def step(ctx, world, steps \\ 1) do
    :ok = Cauldron.World.step(world, steps)
    sync(ctx)
  end

  defp settled(ctx) do
    send(ctx.app_pid, {:set_refresh_rate, :unlimited})

    if answers?(ctx.app_pid) do
      Drafter.Test.sync(ctx)
      ctx |> Drafter.Test.get_widget_hierarchy() |> widgets_answered()
      Drafter.Test.sync(ctx)
    end

    :ok
  end

  defp widgets_answered(%{widgets: widgets}),
    do: Enum.each(widgets, fn {_id, widget} -> widget_answered(widget.pid) end)

  defp widgets_answered(nil), do: :ok

  defp widget_answered(pid) when is_pid(pid) do
    :sys.get_state(pid)
  catch
    :exit, _gone -> :ok
  end

  defp widget_answered(nil), do: :ok

  defp answers?(app) do
    ref = Process.monitor(app)
    send(app, {:get_state, self()})

    receive do
      {:state, _state} ->
        Process.demonitor(ref, [:flush])
        true

      {:DOWN, ^ref, :process, ^app, _reason} ->
        false
    end
  end
end
