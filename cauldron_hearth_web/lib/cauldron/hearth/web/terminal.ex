defmodule Cauldron.Hearth.Web.Terminal do
  @moduledoc """
  The play pane's terminal picture: the game's own terminal client
  (`Cauldron2D.Drafter.Client`) served over ssh on localhost, muted, starting at the
  game's title with the play pane's world next (leaving the world returns to the title),
  and the channel that carries one browser terminal's keys and screen to and from an ssh
  session of it.

      {:ok, _listener} = Cauldron.Hearth.Web.Terminal.start(game, 4402)

  The browser joins `"terminal:play"` on the editor's `/terminal` socket with its size,
  `%{"columns" => 120, "rows" => 40, "width" => 960, "height" => 640}` (cells, and
  pixels), and then:

    * pushes `"in"` with `%{"data" => text}` for keys, or `%{"bytes" => [byte]}` for
      bytes that are not text
    * pushes `"size"` with its size whenever it changes
    * is pushed `"out"`, the session's output as binary, and `"closed"` when it ends

  The session plays as `hearth-terminal`, so it can join while the browser picture's
  player is still leaving.
  """

  use Phoenix.Channel

  alias Cauldron.Hearth.{Game, Web}

  @user ~c"hearth-terminal"

  @doc """
  Serves `game`'s terminal client over ssh at `port`, linked to the caller. Options:
  `:ip`, the address to listen on (default localhost), and `:mute` (default `true`).
  """
  @spec start(Game.t(), pos_integer(), keyword()) :: {:ok, pid()} | {:error, term()}
  def start(game, port, opts \\ [])

  def start(%Game{client: nil}, _port, _opts),
    do: {:error, "the game has no client module (use Cauldron.Project.Client)"}

  def start(%Game{} = game, port, opts) do
    with {:ok, _apps} <- Application.ensure_all_started(:cauldron_2d_drafter) do
      Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
      Drafter.Widget.Registry.register(Cauldron2D.Drafter.Surface)

      Drafter.Server.start_ssh(Cauldron2D.Drafter.Client,
        port: port,
        ip: Keyword.get(opts, :ip, {127, 0, 0, 1}),
        auth: :anonymous,
        mount_props: %{
          game: game.client,
          start: {:play, :first, title: true},
          mute: Keyword.get(opts, :mute, true)
        }
      )
    end
  end

  @impl Phoenix.Channel
  def join("terminal:play", params, socket) do
    send(self(), {:open, size(params)})
    {:ok, assign(socket, ssh: nil)}
  end

  @impl Phoenix.Channel
  def handle_in("in", %{"data" => text}, socket) when is_binary(text),
    do: sent(socket, text)

  def handle_in("in", %{"bytes" => bytes}, socket) when is_list(bytes),
    do: sent(socket, :erlang.list_to_binary(bytes))

  def handle_in("size", params, %{assigns: %{ssh: {connection, channel}}} = socket) do
    {columns, rows, width, height} = size(params)
    :ssh_connection.window_change(connection, channel, columns, rows, width, height)
    {:noreply, socket}
  end

  def handle_in(_event, _payload, socket), do: {:noreply, socket}

  @impl Phoenix.Channel
  def handle_info({:open, size}, socket) do
    case opened(Web.terminal_port(), size) do
      {:ok, ssh} ->
        {:noreply, assign(socket, ssh: ssh)}

      {:error, reason} ->
        push(socket, "closed", %{reason: inspect(reason)})
        {:stop, :normal, socket}
    end
  end

  def handle_info({:ssh_cm, connection, {:data, channel, _type, data}}, socket) do
    :ssh_connection.adjust_window(connection, channel, byte_size(data))
    push(socket, "out", {:binary, data})
    {:noreply, socket}
  end

  def handle_info({:ssh_cm, _connection, {:closed, _channel}}, socket) do
    push(socket, "closed", %{reason: "ended"})
    {:stop, :normal, socket}
  end

  def handle_info({:ssh_cm, _connection, _message}, socket), do: {:noreply, socket}

  @impl Phoenix.Channel
  def terminate(_reason, %{assigns: %{ssh: {connection, _channel}}}), do: :ssh.close(connection)
  def terminate(_reason, _socket), do: :ok

  defp opened(port, {columns, rows, width, height}) do
    with {:ok, connection} <-
           :ssh.connect(~c"127.0.0.1", port,
             user: @user,
             password: @user,
             auth_methods: ~c"password",
             silently_accept_hosts: true,
             save_accepted_host: false,
             user_interaction: false,
             quiet_mode: true
           ),
         {:ok, channel} <- :ssh_connection.session_channel(connection, :infinity),
         :success <-
           :ssh_connection.ptty_alloc(connection, channel,
             term: ~c"xterm-256color",
             width: columns,
             height: rows,
             pixel_width: width,
             pixel_height: height
           ),
         :ok <- :ssh_connection.shell(connection, channel) do
      {:ok, {connection, channel}}
    else
      {:error, reason} -> {:error, reason}
      other -> {:error, other}
    end
  end

  defp sent(%{assigns: %{ssh: {connection, channel}}} = socket, data) do
    :ssh_connection.send(connection, channel, data)
    {:noreply, socket}
  end

  defp sent(socket, _data), do: {:noreply, socket}

  defp size(params) do
    {whole(params["columns"], 80), whole(params["rows"], 24), whole(params["width"], 0),
     whole(params["height"], 0)}
  end

  defp whole(value, _default) when is_integer(value) and value >= 0, do: value
  defp whole(value, _default) when is_float(value) and value >= 0, do: round(value)
  defp whole(_value, default), do: default
end
