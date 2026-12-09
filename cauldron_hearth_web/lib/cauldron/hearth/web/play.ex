defmodule Cauldron.Hearth.Web.Play do
  @moduledoc """
  The play pane's game served to the browser: the game's shared world
  (`Cauldron.Hearth.Running`) served by its own client at a port of its own on
  localhost, in the editor's node, so code compiled from the editor reaches it at its
  next tick. The world starts when the pane joins it. A game with a 3D scene or a 3D view
  is served with `Cauldron3D.Net.Mixed`, so the browser draws each scene the way it is
  made.

      {:ok, _endpoint} = Cauldron.Hearth.Web.Play.start(game, 4401)
  """

  alias Cauldron.Hearth.{Build, Game, Running}
  alias Cauldron2D.Net.Serve

  @doc "Registers the game's shared world and serves it at `port` on localhost, signing with `secret`."
  @spec start(Game.t(), pos_integer(), String.t()) :: {:ok, pid()} | {:error, term()}
  def start(%Game{client: nil}, _port, _secret),
    do: {:error, "the game has no client module (use Cauldron.Project.Client)"}

  def start(%Game{} = game, port, secret) do
    :ok = Running.register(game)

    Serve.start(
      game.client,
      served(game, port: port, ip: {127, 0, 0, 1}, secret_key_base: secret)
    )
  end

  @doc """
  Serves the game at `port` on address `ip` instead, linked to the caller: the endpoint
  stops and starts again, and the players' sockets reconnect to it.
  """
  @spec rebind(Game.t(), pos_integer(), :inet.ip_address(), String.t()) ::
          {:ok, pid()} | {:error, term()}
  def rebind(%Game{} = game, port, ip, secret) do
    :ok = Serve.stop()
    Serve.start(game.client, served(game, port: port, ip: ip, secret_key_base: secret))
  end

  defp served(game, opts) do
    if Build.three_d?(game.project),
      do: Keyword.put(opts, :drawer, {Cauldron3D.Net.Mixed, sheet_url: "/play/atlas.png"}),
      else: opts
  end
end
