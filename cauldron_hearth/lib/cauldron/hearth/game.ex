defmodule Cauldron.Hearth.Game do
  @moduledoc """
  A game opened for editing: its Mix project compiled with `mix compile` in its own
  directory, its application and the dependencies this node lacks put on the code path,
  and its project and client modules found by their roles.

      {:ok, game} = Cauldron.Hearth.Game.load("../cauldron_examples/games/emberwick")
      game.project
      #=> Emberwick

  The game's dependencies this node already has are used as this node has them. The
  game's own modules are loaded from its build, and compiled again in this node as they
  are edited (`Cauldron.Hearth.Compiler`).
  """

  alias Cauldron.Hearth.Format
  alias Cauldron.Project.Declare

  @enforce_keys [:root, :app, :project, :client, :formatter]
  defstruct [:root, :app, :project, :client, :formatter, :output]

  @type t :: %__MODULE__{
          root: Path.t(),
          app: atom(),
          project: module(),
          client: module() | nil,
          formatter: keyword(),
          output: String.t() | nil
        }

  @doc """
  Compiles and loads the game at `root`. `{:error, message}` when there is no Mix project
  there, or no module in it uses `Cauldron.Project`. A game whose compile fails is still
  loaded from what built before, with the compiler's output in `output`.
  """
  @spec load(Path.t()) :: {:ok, t()} | {:error, String.t()}
  def load(root) do
    root = Path.expand(root)

    with :ok <- mix_project(root),
         {:ok, app} <- app(root),
         output = compile(root),
         :ok <- add_paths(root, app),
         {:ok, project} <- with_role(app, :project) do
      client =
        case with_role(app, :client) do
          {:ok, client} -> client
          {:error, _none} -> nil
        end

      {:ok,
       %__MODULE__{
         root: root,
         app: app,
         project: project,
         client: client,
         formatter: formatter(root, app),
         output: output
       }}
    end
  end

  @doc "Runs `fun` with the game's Mix project as the current one and its directory as the working directory."
  @spec within(t() | {atom(), Path.t()}, (-> result)) :: result when result: term()
  def within(%__MODULE__{app: app, root: root}, fun), do: within({app, root}, fun)
  def within({app, root}, fun), do: Mix.Project.in_project(app, root, fn _module -> fun.() end)

  @doc "The game's files under `lib/`, relative to its root, Mix tasks left out."
  @spec files(t()) :: [String.t()]
  def files(%__MODULE__{root: root}) do
    root
    |> Path.join("lib/**/*.ex")
    |> Path.wildcard()
    |> Enum.map(&Path.relative_to(&1, root))
    |> Enum.reject(&String.starts_with?(&1, "lib/mix/"))
    |> Enum.sort()
  end

  defp mix_project(root) do
    if File.regular?(Path.join(root, "mix.exs")), do: :ok, else: {:error, "no mix.exs in #{root}"}
  end

  defp app(root) do
    case Mix.Project.in_project(:hearth_game, root, fn module -> module.project()[:app] end) do
      app when is_atom(app) and app != nil -> {:ok, app}
      _other -> {:error, "the Mix project at #{root} names no app"}
    end
  end

  defp compile(root) do
    case System.cmd("mix", ["compile"],
           cd: root,
           stderr_to_stdout: true,
           env: [{"MIX_ENV", "dev"}]
         ) do
      {_output, 0} -> nil
      {output, _status} -> output
    end
  end

  defp add_paths(root, app) do
    lib = Path.join(root, "_build/dev/lib")

    for dir <- File.ls!(lib),
        ebin = Path.join([lib, dir, "ebin"]),
        File.dir?(ebin),
        String.to_atom(dir) == app or :code.lib_dir(String.to_atom(dir)) == {:error, :bad_name} do
      Code.append_path(ebin)
    end

    case Application.load(app) do
      :ok -> :ok
      {:error, {:already_loaded, ^app}} -> :ok
      {:error, reason} -> {:error, "#{app} would not load: #{inspect(reason)}"}
    end
  end

  defp with_role(app, role) do
    {:ok, modules} = :application.get_key(app, :modules)

    case Enum.find(modules, &Declare.is?(&1, role)) do
      nil ->
        {:error,
         "no module of #{app} uses #{if role == :project, do: "Cauldron.Project", else: "Cauldron.Project.Client"}"}

      module ->
        {:ok, module}
    end
  end

  defp formatter(root, app) do
    deps = within({app, root}, fn -> Mix.Project.config()[:deps] || [] end)
    Format.options(root, Map.new(deps, &dep_path(&1, root)))
  end

  defp dep_path(dep, root) do
    app = elem(dep, 0)
    opts = dep |> Tuple.to_list() |> List.last()
    path = if is_list(opts), do: Keyword.get(opts, :path), else: nil
    {app, Path.expand(path || Path.join("deps", Atom.to_string(app)), root)}
  end
end
