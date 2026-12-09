defmodule Cauldron.Hearth.Compiler do
  @moduledoc """
  Compiling a buffer's text into the running node, with the game's Mix project current
  and its directory as the working directory, as `mix compile` would. The modules it
  defines replace the loaded ones; the BEAM keeps the old version while the new one
  loads, so a running game does not stop. When the text does not compile, the loaded
  modules stay as they were.

  After a module compiles, what the running game keeps from it is brought up to date:
  the project's assets when an art or tile set changed, a changed scene's cells
  (`Cauldron.Project.Assets`),
  a sector scene's level, and the running things of a changed kind
  (`Cauldron.Project.Things.adapt/2`).
  """

  alias Cauldron.Hearth.Game
  alias Cauldron.Project.{Assets, Sectors, Things}
  alias Cauldron.World

  @type problem :: %{
          file: String.t(),
          line: pos_integer(),
          severity: :error | :warning,
          message: String.t()
        }

  @doc "Compiles `text` as the game's file `file`: `{:ok, modules, warnings}` or `{:error, problems}`."
  @spec compile(Game.t(), String.t(), String.t()) ::
          {:ok, [module()], [problem()]} | {:error, [problem()]}
  def compile(%Game{} = game, file, text) do
    path = Path.join(game.root, file)
    Code.put_compiler_option(:ignore_module_conflict, true)

    {result, diagnostics} =
      Game.within(game, fn ->
        Code.with_diagnostics(fn ->
          try do
            {:ok, Code.compile_string(text, path)}
          rescue
            error -> {:error, error}
          end
        end)
      end)

    problems = Enum.map(diagnostics, &problem(&1, game.root))

    case result do
      {:ok, compiled} ->
        modules = Enum.map(compiled, &elem(&1, 0))
        {:ok, modules, Enum.filter(problems, &(&1.severity == :warning))}

      {:error, error} ->
        {:error, failed(problems, error, file)}
    end
  end

  @doc "Brings what the running game keeps from `modules` up to date; `world` is its running world, or `nil`."
  @spec refresh(Game.t(), [module()], GenServer.server() | nil) :: :ok
  def refresh(%Game{project: project}, modules, world) do
    roles = Map.new(modules, &{&1, role(&1)})

    scenes = for {module, :scene} <- roles, do: module

    cond do
      Enum.any?(roles, fn {_module, role} -> role in [:art, :tiles] end) ->
        Assets.refresh(project)

      scenes != [] ->
        Assets.refresh_scenes(project, scenes)

      true ->
        :ok
    end

    for {module, :scene} <- roles,
        module.__cauldron__(:space) == :sectors,
        do: Sectors.forget(module)

    kinds = for {module, :kind} <- roles, do: module

    if world != nil and kinds != [],
      do: World.update(world, &Things.adapt(&1, kinds))

    :ok
  end

  defp role(module) do
    if function_exported?(module, :__cauldron__, 1), do: module.__cauldron__(:role), else: :code
  end

  defp problem(diagnostic, root) do
    %{
      file: Path.relative_to(diagnostic.file || "", root),
      line: line(diagnostic.position),
      severity: diagnostic.severity,
      message: diagnostic.message
    }
  end

  defp line({line, _column}), do: line
  defp line(line) when is_integer(line), do: max(line, 1)
  defp line(_position), do: 1

  defp failed(problems, error, file) do
    errors = Enum.filter(problems, &(&1.severity == :error))

    if errors == [],
      do:
        problems ++
          [
            %{
              file: file,
              line: error_line(error),
              severity: :error,
              message: Exception.message(error)
            }
          ],
      else: problems
  end

  defp error_line(%{line: line}) when is_integer(line), do: line
  defp error_line(_error), do: 1
end
