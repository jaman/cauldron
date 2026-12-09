defmodule Cauldron.Hearth.Web.Network do
  @moduledoc """
  The editor's running game opened to other machines: its game pages served on every
  address at the play port (`Cauldron.Hearth.Web.Play.rebind/4`), and its terminal client
  over ssh on every address at the network ssh port, so someone joins from another
  terminal or a browser while the game is edited. Players reach the game's pages and its
  terminal client only, never the editor, which stays on localhost. Closing serves the
  game on localhost alone again; players already in the world stay in it until they
  leave.

      {:ok, status} = Cauldron.Hearth.Web.Network.open()
      status.play
      #=> ["http://192.168.1.20:4401/play"]
      :ok = Cauldron.Hearth.Web.Network.close()
  """

  use GenServer

  alias Cauldron.Hearth.Web.{Play, Terminal}

  @everywhere {0, 0, 0, 0}
  @here {127, 0, 0, 1}

  @type status :: %{open: boolean(), play: [String.t()], ssh: [String.t()]}

  @doc "Starts the server for `game`. Options: `:play_port`, `:ssh_port`, `:secret` (the play endpoint's)."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Opens the game to the network: where others join it."
  @spec open() :: {:ok, status()} | {:error, String.t()}
  def open, do: GenServer.call(__MODULE__, :open, 30_000)

  @doc "Serves the game on localhost alone again."
  @spec close() :: :ok
  def close, do: GenServer.call(__MODULE__, :close, 30_000)

  @doc "Whether the game is open, and where others join it."
  @spec status() :: status()
  def status, do: GenServer.call(__MODULE__, :status)

  @impl GenServer
  def init(opts) do
    {:ok,
     %{
       game: Keyword.fetch!(opts, :game),
       play_port: Keyword.fetch!(opts, :play_port),
       ssh_port: Keyword.fetch!(opts, :ssh_port),
       secret: Keyword.fetch!(opts, :secret),
       ssh: nil
     }}
  end

  @impl GenServer
  def handle_call(:open, _from, %{ssh: nil} = state) do
    with {:ok, _endpoint} <- Play.rebind(state.game, state.play_port, @everywhere, state.secret),
         {:ok, ssh} <- Terminal.start(state.game, state.ssh_port, ip: @everywhere, mute: false) do
      state = %{state | ssh: ssh}
      {:reply, {:ok, status_of(state)}, state}
    else
      {:error, reason} ->
        Play.rebind(state.game, state.play_port, @here, state.secret)
        {:reply, {:error, "the game could not be opened: #{inspect(reason)}"}, state}
    end
  end

  def handle_call(:open, _from, state), do: {:reply, {:ok, status_of(state)}, state}

  def handle_call(:close, _from, %{ssh: nil} = state), do: {:reply, :ok, state}

  def handle_call(:close, _from, state) do
    Drafter.Server.stop_ssh(state.ssh)
    {:ok, _endpoint} = Play.rebind(state.game, state.play_port, @here, state.secret)
    {:reply, :ok, %{state | ssh: nil}}
  end

  def handle_call(:status, _from, state), do: {:reply, status_of(state), state}

  defp status_of(%{ssh: nil}), do: %{open: false, play: [], ssh: []}

  defp status_of(state) do
    addresses = addresses()

    %{
      open: true,
      play: Enum.map(addresses, &"http://#{&1}:#{state.play_port}/play"),
      ssh: Enum.map(addresses, &"ssh -p #{state.ssh_port} #{&1}")
    }
  end

  defp addresses do
    {:ok, interfaces} = :inet.getifaddrs()

    for {_name, options} <- interfaces,
        flags = Keyword.get(options, :flags, []),
        :up in flags and :loopback not in flags,
        {:addr, {a, b, c, d}} <- options,
        do: "#{a}.#{b}.#{c}.#{d}"
  end
end
