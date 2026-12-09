defmodule Cauldron.Hearth.Web do
  @moduledoc """
  Hearth in a browser: a game opened for editing (`Cauldron.Hearth.Document`), served at
  `http://localhost:PORT` by a LiveView editor, with the game itself served to the play
  pane at `PLAY_PORT` by its own client (`Cauldron2D.Net.Serve`), and its terminal client
  over ssh on localhost at `TERMINAL_PORT` (`Cauldron.Hearth.Web.Terminal`), in this node.

      {:ok, urls} = Cauldron.Hearth.Web.start("../cauldron_examples/games/emberwick", port: 4400, play_port: 4401)
      urls.editor
      #=> "http://localhost:4400"

  The editor listens on localhost only. Anyone who can open it can change the game's code,
  and so run code on this machine.

  ## Options

    * `:port` — the editor's port. Default `4400`
    * `:play_port` — the play pane's port. Default `4401`
    * `:terminal_port` — the terminal client's ssh port, on localhost. Default `4402`
    * `:network_ssh_port` — the terminal client's ssh port while the game is open to the
      network (`Cauldron.Hearth.Web.Network`). Default `4403`
  """

  alias Cauldron.Hearth.Document
  alias Cauldron.Hearth.Web.{Endpoint, Network, Play, Terminal}

  @doc "Opens the game at `root` and serves the editor and the play pane under the calling process."
  @spec start(Path.t(), keyword()) ::
          {:ok, %{editor: String.t(), play: String.t()}} | {:error, term()}
  def start(root, opts \\ []) do
    port = Keyword.get(opts, :port, 4400)
    play_port = Keyword.get(opts, :play_port, 4401)
    terminal_port = Keyword.get(opts, :terminal_port, 4402)
    secret = Base.encode64(:crypto.strong_rand_bytes(48))

    with {:ok, _apps} <- Application.ensure_all_started(:cauldron_hearth),
         {:ok, doc} <- Document.open(root),
         game = Document.game(doc),
         {:ok, _play} <- Play.start(game, play_port, secret),
         {:ok, _terminal} <- Terminal.start(game, terminal_port),
         {:ok, _network} <-
           Network.start_link(
             game: game,
             play_port: play_port,
             ssh_port: Keyword.get(opts, :network_ssh_port, 4403),
             secret: secret
           ),
         :ok <- remember(game, play_port, terminal_port),
         {:ok, _endpoint} <- start_endpoint(port) do
      {:ok, %{editor: "http://localhost:#{port}", play: "http://localhost:#{play_port}/play"}}
    end
  end

  @doc false
  def root, do: :persistent_term.get({__MODULE__, :root})

  @doc false
  def play_port, do: :persistent_term.get({__MODULE__, :play_port})

  @doc false
  def terminal_port, do: :persistent_term.get({__MODULE__, :terminal_port})

  defp remember(game, play_port, terminal_port) do
    :persistent_term.put({__MODULE__, :root}, game.root)
    :persistent_term.put({__MODULE__, :play_port}, play_port)
    :persistent_term.put({__MODULE__, :terminal_port}, terminal_port)
  end

  defp start_endpoint(port) do
    Endpoint.start_link(
      http: [ip: {127, 0, 0, 1}, port: port],
      server: true,
      adapter: Bandit.PhoenixAdapter,
      secret_key_base: Base.encode64(:crypto.strong_rand_bytes(48)),
      live_view: [signing_salt: Base.encode64(:crypto.strong_rand_bytes(12))],
      pubsub_server: Cauldron.Hearth.PubSub,
      render_errors: [formats: [html: Cauldron.Hearth.Web.Layout], layout: false],
      check_origin: false
    )
  end
end
