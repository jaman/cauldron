defmodule Mix.Tasks.Cauldron.Project.Check do
  @shortdoc "Check a Cauldron project: determinism, and its recordings"

  @moduledoc """
  Checks the project in the current directory: the determinism check
  (`Cauldron.Project.Determinism`) over its game modules, then every recording under
  `test/recordings/` (`Cauldron.Project.Recording`) run against the current code.

      mix cauldron.project.check
      mix cauldron.project.check MyGame

  The project is the module given, or the application's one module that
  `use Cauldron.Project`. Exits non-zero when anything fails.
  """

  use Mix.Task

  alias Cauldron.Project.{Determinism, Recording}

  @impl Mix.Task
  def run(argv) do
    Mix.Task.run("app.start")
    project = project(argv)
    problems = Determinism.problems(project)

    for problem <- problems,
        do: Mix.shell().info("#{problem.file}:#{problem.line}: #{problem.call} — #{problem.why}")

    failures = Enum.flat_map(Path.wildcard("test/recordings/*.terms"), &recording/1)

    if problems == [] and failures == [] do
      Mix.shell().info(
        "#{inspect(project)}: no calls that differ between machines; every recording holds"
      )
    else
      Mix.raise(
        "#{length(problems)} determinism problems, #{length(failures)} recording failures"
      )
    end
  end

  defp recording(path) do
    case path |> Recording.read!() |> Recording.run() do
      :ok ->
        Mix.shell().info("#{path}: holds")
        []

      {:error, problems} ->
        Enum.each(problems, &Mix.shell().error("#{path}: #{&1}"))
        problems
    end
  end

  defp project([name | _rest]), do: Module.concat([name])

  defp project([]) do
    app = Mix.Project.config()[:app]
    {:ok, modules} = :application.get_key(app, :modules)

    case Enum.filter(
           modules,
           &(Code.ensure_loaded?(&1) and function_exported?(&1, :__cauldron__, 1) and
               &1.__cauldron__(:role) == :project)
         ) do
      [project] ->
        project

      found ->
        Mix.raise(
          "expected one project module in #{app}, found #{inspect(found)}; name it: mix cauldron.project.check MyGame"
        )
    end
  end
end
