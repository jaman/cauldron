defmodule Mix.Tasks.Lamplight do
  @shortdoc "Walk the lamplit square in this terminal"

  @moduledoc """
  Run the terminal client on the lamplit square.

      mix lamplight
      mix lamplight --name alice

  The flags are `Cauldron2D.Drafter.Play`'s: `--name`, `--mute`, `--picture`, `--trace`.
  """

  use Mix.Task

  alias Cauldron2D.Drafter.Play

  @impl Mix.Task
  def run(argv), do: Play.run(Lamplight.Client, argv, name: "player")
end
