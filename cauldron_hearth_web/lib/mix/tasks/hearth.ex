defmodule Mix.Tasks.Hearth do
  @shortdoc "Open a Cauldron game in Hearth, in a browser"

  @moduledoc """
  Opens the Cauldron game at `PATH` in Hearth and serves the editor at
  `http://localhost:4400`, with the game in the play pane served at port 4401 and its
  terminal client over ssh on localhost at port 4402. Opened to the network from the
  players tab, the game's pages listen on every address at the play port and its terminal
  client at port 4403 (`--network-ssh-port`).

      mix hearth ../cauldron_examples/games/emberwick
      mix hearth ../my_game --port 4500 --play-port 4501 --terminal-port 4502

  The game is compiled with `mix compile` in its own directory first. Edits are compiled
  into the running game as they are made, and written to the game's files when saved.
  """

  use Mix.Task

  alias Cauldron.Hearth.Web

  @impl Mix.Task
  def run(argv) do
    {opts, args} =
      OptionParser.parse!(argv,
        strict: [
          port: :integer,
          play_port: :integer,
          terminal_port: :integer,
          network_ssh_port: :integer
        ]
      )

    root =
      case args do
        [root] ->
          root

        _other ->
          Mix.raise(
            "Usage: mix hearth PATH_TO_GAME [--port PORT] [--play-port PORT] [--terminal-port PORT] [--network-ssh-port PORT]"
          )
      end

    Mix.Task.run("app.start")

    case Web.start(root, opts) do
      {:ok, urls} ->
        Mix.shell().info("Hearth at #{urls.editor} (the game alone at #{urls.play})")
        Process.sleep(:infinity)

      {:error, reason} ->
        Mix.raise(
          "Hearth could not open #{root}: #{if is_binary(reason), do: reason, else: inspect(reason)}"
        )
    end
  end
end
