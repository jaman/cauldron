defmodule Cauldron.Project.Determinism do
  @moduledoc """
  The determinism check: in a project's rules, kinds, scenes, sequences, conversations,
  screens, abilities and palette modules, the calls whose results differ between
  machines or runs — `:rand`, `Enum.random/1` and the like, the clock, `:math`'s
  transcendental functions (`Cauldron.Math` gives the same bits everywhere), the
  process dictionary, and sending or receiving messages.

      Cauldron.Project.Determinism.problems(Emberwick)
      #=> [%{file: "lib/emberwick/rules.ex", line: 12, call: ":math.sin/1", why: "..."}]
  """

  @math [
    :sin,
    :cos,
    :tan,
    :asin,
    :acos,
    :atan,
    :atan2,
    :sinh,
    :cosh,
    :tanh,
    :exp,
    :log,
    :log2,
    :log10,
    :pow
  ]
  @roles [:rules, :kind, :scene, :sequence, :talk, :screen, :motion]

  @type problem :: %{file: String.t(), line: non_neg_integer(), call: String.t(), why: String.t()}

  @doc "The calls in `project`'s game modules that would make worlds differ between machines, by file and line."
  @spec problems(module()) :: [problem()]
  def problems(project) do
    project
    |> modules()
    |> Enum.flat_map(&source_problems/1)
    |> Enum.uniq()
    |> Enum.sort_by(&{&1.file, &1.line})
  end

  @doc "The modules of `project`'s application the check reads."
  @spec modules(module()) :: [module()]
  def modules(project) do
    app = project.__cauldron__(:project).app
    Application.load(app)
    {:ok, modules} = :application.get_key(app, :modules)
    Enum.filter(modules, &checked?/1)
  end

  defp checked?(module) do
    Code.ensure_loaded?(module) and
      ((function_exported?(module, :__cauldron__, 1) and safe_role(module) in @roles) or
         function_exported?(module, :__palette__, 0) or
         Cauldron.Ability in behaviors(module))
  end

  defp safe_role(module) do
    module.__cauldron__(:role)
  rescue
    FunctionClauseError -> nil
  end

  defp behaviors(module),
    do: module.module_info(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten()

  defp source_problems(module) do
    with source when is_list(source) <- module.module_info(:compile)[:source],
         path = List.to_string(source),
         {:ok, text} <- File.read(path),
         {:ok, ast} <- Code.string_to_quoted(text, columns: true, file: path) do
      {_ast, found} = Macro.prewalk(ast, [], &visit(&1, &2, Path.relative_to_cwd(path)))
      found
    else
      _unreadable -> []
    end
  end

  defp visit({{:., _, [:math, name]}, meta, args} = node, found, file) when name in @math,
    do:
      {node,
       [
         problem(
           file,
           meta,
           ":math.#{name}/#{length(args)}",
           "C libraries round it differently; use Cauldron.Math"
         )
         | found
       ]}

  defp visit({{:., _, [:rand, name]}, meta, args} = node, found, file),
    do:
      {node,
       [
         problem(
           file,
           meta,
           ":rand.#{name}/#{length(args)}",
           "draws from the process; use the world's random numbers"
         )
         | found
       ]}

  defp visit({{:., _, [{:__aliases__, _, [:Enum]}, name]}, meta, args} = node, found, file)
       when name in [:random, :shuffle, :take_random],
       do:
         {node,
          [
            problem(
              file,
              meta,
              "Enum.#{name}/#{length(args)}",
              "draws from the process; use random/1 or Cauldron.Rng"
            )
            | found
          ]}

  defp visit({{:., _, [{:__aliases__, _, [module]}, name]}, meta, args} = node, found, file)
       when module in [:System, :DateTime, :NaiveDateTime, :Time, :Date] and
              name in [
                :monotonic_time,
                :system_time,
                :os_time,
                :utc_now,
                :now,
                :unique_integer,
                :today
              ],
       do:
         {node,
          [
            problem(
              file,
              meta,
              "#{module}.#{name}/#{length(args)}",
              "reads the clock; use world time"
            )
            | found
          ]}

  defp visit({{:., _, [{:__aliases__, _, [:Process]}, name]}, meta, args} = node, found, file)
       when name in [:get, :put, :delete, :send, :send_after],
       do:
         {node,
          [
            problem(
              file,
              meta,
              "Process.#{name}/#{length(args)}",
              "keeps state outside the world"
            )
            | found
          ]}

  defp visit({name, meta, args} = node, found, file)
       when name in [:send, :receive] and is_list(args),
       do: {node, [problem(file, meta, "#{name}", "messages arrive in no fixed order") | found]}

  defp visit(node, found, _file), do: {node, found}

  defp problem(file, meta, call, why),
    do: %{file: file, line: Keyword.get(meta, :line, 0), call: call, why: why}
end
