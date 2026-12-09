defmodule Cauldron.Project.Check do
  @moduledoc """
  A check a recording carries, written as a rule expression in the game's own words:
  `game.score == 300`, `count(Wisp) > 0`, `timer_left(:night) < 10`. It sees `world` and
  `game`, every palette entry the project's rules see, and the project's modules by
  their names under the project (`Hearth` for `Emberwick.Hearth`).

      {:ok, check} = Cauldron.Project.Check.compile(Emberwick, "game.warmth > 0")
      Cauldron.Project.Check.run(check, world)
      #=> :holds

  A check holds when its value is `true`. A check that draws random numbers draws them
  from a copy of the world, so checking never changes the game.
  """

  alias Cauldron.Project.World
  alias Cauldron.Rules.{Build, Compiler, Palette}

  @enforce_keys [:source, :run]
  defstruct [:source, :run]

  @type t :: %__MODULE__{source: String.t(), run: (World.t() -> term())}

  @doc "`source` compiled as a check of `project`'s worlds, or `{:error, message}`."
  @spec compile(module(), String.t()) :: {:ok, t()} | {:error, String.t()}
  def compile(project, source) do
    env = env(project)

    with {:ok, expression} <- parsed(source),
         {:ok, run} <- compiled(expression, project, env) do
      {:ok, %__MODULE__{source: source, run: run}}
    end
  end

  @doc "Whether `check` holds in `world`: `:holds`, `{:fails, value}` or `{:raises, message}`."
  @spec run(t(), World.t()) :: :holds | {:fails, term()} | {:raises, String.t()}
  def run(%__MODULE__{} = check, %World{} = world) do
    case value(check, world) do
      {:ok, true} -> :holds
      {:ok, value} -> {:fails, value}
      {:raises, message} -> {:raises, message}
    end
  end

  @doc "The value of `check`'s expression in `world`: `{:ok, value}` or `{:raises, message}`."
  @spec value(t(), World.t()) :: {:ok, term()} | {:raises, String.t()}
  def value(%__MODULE__{run: run}, %World{} = world) do
    {:ok, run.(world)}
  rescue
    error -> {:raises, Exception.message(error)}
  end

  defp parsed(source) do
    case Code.string_to_quoted(source, file: "check") do
      {:ok, expression} -> {:ok, expression}
      {:error, {_meta, _message, ""}} -> {:error, "the expression is not finished"}
      {:error, {_meta, message, token}} -> {:error, "#{message_text(message)}#{token}"}
    end
  end

  defp message_text({prefix, suffix}), do: "#{prefix}#{suffix}"
  defp message_text(message), do: to_string(message)

  defp compiled(expression, project, env) do
    with :ok <- known_modules(expression, env) do
      diagnosed(Code.with_diagnostics(fn -> evaluated(expression, project, env) end))
    end
  end

  defp diagnosed({{:ok, run}, _diagnostics}), do: {:ok, run}

  defp diagnosed({{:error, _message}, [_ | _] = diagnostics}),
    do: {:error, Enum.map_join(diagnostics, "; ", & &1.message)}

  defp diagnosed({{:error, message}, []}), do: {:error, message}

  defp known_modules(expression, env) do
    {_expression, unknown} =
      Macro.prewalk(expression, [], fn
        {:__aliases__, _meta, _parts} = name, unknown ->
          module = Macro.expand(name, env)
          {name, if(Code.ensure_loaded?(module), do: unknown, else: [module | unknown])}

        node, unknown ->
          {node, unknown}
      end)

    case Enum.uniq(unknown) do
      [] -> :ok
      names -> {:error, "no module named #{Enum.map_join(names, ", ", &inspect/1)} in the game"}
    end
  end

  defp evaluated(expression, project, env) do
    ctx = Compiler.context(env, palette(project))
    {index, ctx} = Compiler.value(expression, ctx)
    {^index, body} = List.keyfind(ctx.values, index, 0)
    world = Compiler.var(:world)

    {run, _binding} =
      Code.eval_quoted(
        quote do
          fn unquote(world) ->
            {value, _world} = unquote(body)
            value
          end
        end,
        [],
        env
      )

    {:ok, run}
  rescue
    error in [CompileError, KeyError, ArgumentError] -> {:error, Exception.message(error)}
  end

  defp palette(project) do
    own =
      project.__cauldron__(:project).rules
      |> Enum.flat_map(& &1.__cauldron__(:palettes))

    Palette.entries(Build.built_in() ++ Cauldron.Abilities.palettes() ++ Enum.uniq(own))
  end

  defp env(project) do
    project
    |> namespaces()
    |> Enum.reduce(Code.env_for_eval(file: "check", line: 1), fn namespace, env ->
      case Macro.Env.define_alias(env, [], namespace, warn: false) do
        {:ok, env} -> env
        {:error, _message} -> env
      end
    end)
  end

  defp namespaces(project) do
    prefix = Module.split(project)
    depth = length(prefix) + 1

    project
    |> modules()
    |> Enum.map(&Module.split/1)
    |> Enum.filter(&(length(&1) >= depth and Enum.take(&1, length(prefix)) == prefix))
    |> Enum.map(&(&1 |> Enum.take(depth) |> Module.concat()))
    |> Enum.uniq()
  end

  defp modules(project) do
    loaded = for {module, _file} <- :code.all_loaded(), elixir_module?(module), do: module

    listed =
      case Application.get_application(project) do
        nil -> []
        app -> Application.spec(app, :modules) || []
      end

    Enum.uniq(listed ++ loaded)
  end

  defp elixir_module?(module), do: module |> Atom.to_string() |> String.starts_with?("Elixir.")
end
