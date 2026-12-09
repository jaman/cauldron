defmodule Cauldron.Hearth.Build do
  @moduledoc """
  Where a project's game runs, written as the code that starts it there.

    * `:terminal`, `:ssh`, `:browser`, `:desktop` — a Mix task each, started on this
      machine (`Cauldron.Hearth.Build.Tasks`)
    * `:macos` (a Mac app drawn by the graphics card), `:ios`, `:android` — apps
      `mix cauldron_native.build` makes, described by the project's `cauldron_native:`
      and started with the game the native client's config names

  A plan holds the tasks' files, the dependencies the targets need, the app's
  description, the config line and the commands that start or build each target:

      {:ok, plan} = Cauldron.Hearth.Build.plan(Emberwick, :emberwick, [:terminal, :browser, :ios], browser: [port: 4400], native: [id: "com.example.emberwick"])
      plan.commands
      #=> ["mix emberwick", "mix emberwick.serve", "mix cauldron_native.build ios"]
      :ok = Cauldron.Hearth.Build.write(plan, "/path/to/emberwick", doc)

  `plan/4` is `{:error, reason}` for an app target without `native: [id: ...]`, its
  bundle identifier. `write/3` puts the tasks in the editor's buffers (unsaved, with
  undo), and patches `mix.exs` (`Cauldron.Hearth.Build.MixFile`) and
  `config/config.exs` on disk.
  """

  alias Cauldron.Hearth.Build.{MixFile, Tasks}
  alias Cauldron.Hearth.Document
  alias Cauldron.Project.Assets

  @local [:terminal, :ssh, :browser, :desktop]
  @apps [:macos, :ios, :android]
  @editor "build"

  @type plan :: %{
          tasks: [{String.t(), String.t()}],
          deps: [atom()],
          native: keyword() | nil,
          config: String.t() | nil,
          commands: [String.t()]
        }

  @doc "Every target, in the order the build panel lists them."
  @spec targets() :: [atom()]
  def targets, do: @local ++ @apps

  @doc "What building `project` (OTP app `app`) for `chosen` writes; `settings` by target, and `native:`."
  @spec plan(module(), atom(), [atom()], keyword()) :: {:ok, plan()} | {:error, String.t()}
  def plan(project, app, chosen, settings) do
    local = Enum.filter(@local, &(&1 in chosen))
    apps = Enum.filter(@apps, &(&1 in chosen))

    with {:ok, native} <- native(apps, project, app, Keyword.get(settings, :native, [])) do
      {:ok,
       %{
         tasks: Enum.map(local, &Tasks.task(&1, project, app, Keyword.get(settings, &1, []))),
         deps: deps(project, local ++ apps),
         native: native,
         config: native && "config :cauldron_2d_native, game: #{inspect(project)}.Client",
         commands: commands(local, apps, app)
       }}
    end
  end

  @doc "Writes `plan` into the project at `root`, its tasks through the document server `doc`."
  @spec write(plan(), Path.t(), GenServer.server()) :: :ok | {:error, String.t()}
  def write(plan, root, doc) do
    with :ok <- write_tasks(plan.tasks, doc),
         :ok <- write_mix(Path.join(root, "mix.exs"), plan) do
      write_config(Path.join(root, "config/config.exs"), plan.config)
    end
  end

  @doc "Whether any of `project`'s scenes is in 3D or has a 3D view."
  @spec three_d?(module()) :: boolean()
  def three_d?(project) do
    project
    |> Assets.scenes()
    |> Enum.any?(fn scene ->
      scene.__cauldron__(:space) == :three_d or :three_d in (scene.__cauldron__(:views) || [])
    end)
  end

  defp native([], _project, _app, _settings), do: {:ok, nil}

  defp native(_apps, project, app, settings) do
    case Keyword.fetch(settings, :id) do
      {:ok, id} when is_binary(id) ->
        {:ok,
         [
           app: app,
           name: Keyword.get(settings, :name, project.__cauldron__(:project).name),
           id: id
         ]}

      _missing ->
        {:error, "an app needs its bundle identifier: native: [id: \"com.example.game\"]"}
    end
  end

  defp deps(project, targets) do
    three_d = three_d?(project)

    targets
    |> Enum.flat_map(&needs(&1, three_d))
    |> Enum.uniq()
  end

  defp needs(target, _three_d) when target in [:terminal, :ssh], do: [:cauldron_2d_drafter]
  defp needs(:browser, true), do: [:cauldron_2d_net, :cauldron_3d_net]
  defp needs(:browser, false), do: [:cauldron_2d_net]
  defp needs(:desktop, _three_d), do: [:cauldron_2d_wx]
  defp needs(:macos, _three_d), do: [:cauldron_native, :cauldron_2d_native, :cauldron_gpu]
  defp needs(_phone, true), do: [:cauldron_native, :cauldron_2d_native, :cauldron_gpu]
  defp needs(_phone, false), do: [:cauldron_native, :cauldron_2d_native]

  defp commands(local, apps, app) do
    Enum.map(local, &local_command(&1, app)) ++
      Enum.map(apps, &"mix cauldron_native.build #{&1}")
  end

  defp local_command(:terminal, app), do: "mix #{app}"
  defp local_command(:ssh, app), do: "mix #{app}.ssh"
  defp local_command(:browser, app), do: "mix #{app}.serve"
  defp local_command(:desktop, app), do: "mix #{app}.desktop"

  defp write_tasks(tasks, doc) do
    Enum.reduce_while(tasks, :ok, fn {file, source}, :ok ->
      text = source |> Code.format_string!() |> IO.iodata_to_binary() |> Kernel.<>("\n")

      case write_task(doc, file, text) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp write_task(doc, file, text) do
    case Document.buffer(doc, file) do
      nil ->
        Document.create(doc, file, text)

      %{text: ^text} ->
        :ok

      buffer ->
        case Document.apply(
               doc,
               @editor,
               file,
               buffer.version,
               {:text, text},
               "write the #{Path.basename(file)} task"
             ) do
          {:ok, _changed} -> :ok
          {:error, reason} -> {:error, "#{file}: #{reason}"}
        end
    end
  end

  defp write_mix(path, plan) do
    with {:ok, text} <- read(path),
         {:ok, patched} <- MixFile.patched(text, plan.deps, plan.native) do
      written(path, File.write(path, patched <> "\n"))
    end
  end

  defp read(path) do
    case File.read(path) do
      {:ok, text} -> {:ok, text}
      {:error, reason} -> {:error, "#{path}: #{:file.format_error(reason)}"}
    end
  end

  defp written(_path, :ok), do: :ok
  defp written(path, {:error, reason}), do: {:error, "#{path}: #{:file.format_error(reason)}"}

  defp write_config(_path, nil), do: :ok

  defp write_config(path, line) do
    case File.read(path) do
      {:ok, text} ->
        if String.contains?(text, line),
          do: :ok,
          else: written(path, File.write(path, text <> "\n" <> line <> "\n"))

      {:error, :enoent} ->
        File.mkdir_p!(Path.dirname(path))
        written(path, File.write(path, "import Config\n\n" <> line <> "\n"))

      {:error, reason} ->
        {:error, "#{path}: #{:file.format_error(reason)}"}
    end
  end
end
