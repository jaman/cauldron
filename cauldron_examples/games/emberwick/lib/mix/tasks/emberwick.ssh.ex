defmodule Mix.Tasks.Emberwick.Ssh do
  @shortdoc "Serve Emberwick over ssh"

  @moduledoc """
  Serve Emberwick over ssh on port 2310, every player in one shared world; players
  connect with `ssh -p 2310 new@host` and register on their first visit.

      mix emberwick.ssh
      mix emberwick.ssh --port 2222
  """

  use Mix.Task

  alias Cauldron.Project.Worlds
  alias Cauldron2D.Drafter.Server

  @impl Mix.Task
  def run(argv) do
    {opts, _rest, _invalid} = OptionParser.parse(argv, strict: [port: :integer])
    Mix.Task.run("app.start")
    Worlds.register(Emberwick)

    {:ok, server} =
      Server.start(
        game: Emberwick.Client,
        port: Keyword.get(opts, :port, 2310)
      )

    Mix.shell().info("Emberwick over ssh on port #{server.port}")
    Process.sleep(:infinity)
  end
end
