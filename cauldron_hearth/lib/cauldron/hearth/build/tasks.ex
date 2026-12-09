defmodule Cauldron.Hearth.Build.Tasks do
  @moduledoc """
  The source of the Mix task that starts a project's game on a target of this machine:

    * `:terminal` — `mix APP`, the game in this terminal (`Cauldron2D.Drafter.Play`)
    * `:ssh` — `mix APP.ssh`, one shared world over ssh (`Cauldron2D.Drafter.Server`);
      setting `:port`, default `2310`
    * `:browser` — `mix APP.serve`, one shared world for browsers
      (`Cauldron2D.Net.Serve`), drawn with `Cauldron3D.Net.Mixed` when the project has 3D
      views; settings `:port`, default `4310`, and `:ip`, `:localhost` or `:any`
    * `:desktop` — `mix APP.desktop`, the game in a window (`Cauldron2D.Wx.Client`)

      {"lib/mix/tasks/emberwick.serve.ex", source} = Cauldron.Hearth.Build.Tasks.task(:browser, Emberwick, :emberwick, port: 4400)
  """

  alias Cauldron.Hearth.Build

  @doc "The path and source of `target`'s task for `project`, whose OTP app is `app`."
  @spec task(atom(), module(), atom(), keyword()) :: {String.t(), String.t()}
  def task(:terminal, project, app, _settings) do
    {"lib/mix/tasks/#{app}.ex",
     """
     defmodule Mix.Tasks.#{camel(app)} do
       @shortdoc "Play #{name(project)} in this terminal"

       @moduledoc \"\"\"
       Play #{name(project)} in this terminal.

           mix #{app}
           mix #{app} --name alice

       The flags are `Cauldron2D.Drafter.Play`'s: `--name`, `--mute`, `--picture`, `--trace`.
       \"\"\"

       use Mix.Task

       @impl Mix.Task
       def run(argv), do: Cauldron2D.Drafter.Play.run(#{inspect(project)}.Client, argv, name: "player")
     end
     """}
  end

  def task(:ssh, project, app, settings) do
    port = Keyword.get(settings, :port, 2310)

    {"lib/mix/tasks/#{app}.ssh.ex",
     """
     defmodule Mix.Tasks.#{camel(app)}.Ssh do
       @shortdoc "Serve #{name(project)} over ssh"

       @moduledoc \"\"\"
       Serve #{name(project)} over ssh on port #{port}, every player in one shared world;
       players connect with `ssh -p #{port} new@host` and register on their first visit.

           mix #{app}.ssh
           mix #{app}.ssh --port 2222
       \"\"\"

       use Mix.Task

       @impl Mix.Task
       def run(argv) do
         {opts, _rest, _invalid} = OptionParser.parse(argv, strict: [port: :integer])
         Mix.Task.run("app.start")
         Cauldron.Project.Worlds.register(#{inspect(project)})

         {:ok, server} =
           Cauldron2D.Drafter.Server.start(
             game: #{inspect(project)}.Client,
             port: Keyword.get(opts, :port, #{port})
           )

         Mix.shell().info("#{name(project)} over ssh on port \#{server.port}")
         Process.sleep(:infinity)
       end
     end
     """}
  end

  def task(:browser, project, app, settings) do
    port = Keyword.get(settings, :port, 4310)

    host =
      if Keyword.get(settings, :ip, :localhost) == :any, do: "every address", else: "localhost"

    {"lib/mix/tasks/#{app}.serve.ex",
     """
     defmodule Mix.Tasks.#{camel(app)}.Serve do
       @shortdoc "Serve #{name(project)} to browsers"

       @moduledoc \"\"\"
       Serve #{name(project)} to browsers on #{host} at port #{port}, every player in one
       shared world.

           mix #{app}.serve
           mix #{app}.serve --port 4400 --drawing client

       The flags are `Cauldron2D.Net.Serve`'s: `--port`, `--drawing`.
       \"\"\"

       use Mix.Task

       @impl Mix.Task
       def run(argv),
         do:
           Cauldron2D.Net.Serve.run(#{inspect(project)}.Client, argv,
             #{served(project, port, Keyword.get(settings, :ip, :localhost))}
           )
     end
     """}
  end

  def task(:desktop, project, app, _settings) do
    {"lib/mix/tasks/#{app}.desktop.ex",
     """
     defmodule Mix.Tasks.#{camel(app)}.Desktop do
       @shortdoc "Play #{name(project)} in a window"

       @moduledoc \"\"\"
       Play #{name(project)} in a desktop window.

           mix #{app}.desktop --name alice
       \"\"\"

       use Mix.Task

       @impl Mix.Task
       def run(argv) do
         {opts, _rest, _invalid} = OptionParser.parse(argv, strict: [name: :string])
         Mix.Task.run("app.start")
         Cauldron2D.Wx.Client.run(game: #{inspect(project)}.Client, username: Keyword.get(opts, :name, "player"))
       end
     end
     """}
  end

  defp served(project, port, ip) do
    [
      "port: #{port}",
      ip == :any && "ip: {0, 0, 0, 0}",
      Build.three_d?(project) && "drawer: Cauldron3D.Net.Mixed",
      "before: fn -> Cauldron.Project.Worlds.register(#{inspect(project)}) end"
    ]
    |> Enum.filter(&is_binary/1)
    |> Enum.join(",\n")
  end

  defp camel(app), do: Macro.camelize(Atom.to_string(app))

  defp name(project), do: project.__cauldron__(:project).name
end
