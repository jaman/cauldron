defmodule Mix.Tasks.Emberwick.Serve do
  @shortdoc "Serve Emberwick to browsers"

  @moduledoc """
  Serve Emberwick to browsers on localhost at port 4310, every player in one
  shared world.

      mix emberwick.serve
      mix emberwick.serve --port 4400 --drawing client

  The flags are `Cauldron2D.Net.Serve`'s: `--port`, `--drawing`.
  """

  use Mix.Task

  @impl Mix.Task
  def run(argv),
    do:
      Cauldron2D.Net.Serve.run(Emberwick.Client, argv,
        port: 4310,
        drawer: Cauldron3D.Net.Mixed,
        before: fn -> Cauldron.Project.Worlds.register(Emberwick) end
      )
end
