defmodule Mix.Tasks.Emberwick do
  @shortdoc "Play Emberwick in this terminal"

  @moduledoc """
  Play Emberwick in this terminal.

      mix emberwick
      mix emberwick --name alice

  The flags are `Cauldron2D.Drafter.Play`'s: `--name`, `--mute`, `--picture`, `--trace`.
  """

  use Mix.Task

  alias Cauldron2D.Drafter.Play

  @impl Mix.Task
  def run(argv), do: Play.run(Emberwick.Client, argv, name: "keeper")
end
