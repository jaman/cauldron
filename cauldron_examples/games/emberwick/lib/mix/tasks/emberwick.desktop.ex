defmodule Mix.Tasks.Emberwick.Desktop do
  @shortdoc "Play Emberwick in a window"

  @moduledoc """
  Play Emberwick in a desktop window.

      mix emberwick.desktop --name alice
  """

  use Mix.Task

  @impl Mix.Task
  def run(argv) do
    {opts, _rest, _invalid} = OptionParser.parse(argv, strict: [name: :string])
    Mix.Task.run("app.start")
    Cauldron2D.Wx.Client.run(game: Emberwick.Client, username: Keyword.get(opts, :name, "keeper"))
  end
end
