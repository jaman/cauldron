defmodule CauldronNative.Build.MacLibraries do
  @moduledoc """
  The native libraries a macOS app's release carries: the dynamic NIFs its
  dependencies compiled for this Mac (`priv/**/*.so`) and the libraries they load
  (`priv/**/*.dylib`), kept in the release so the app's emulator loads them as a
  release on this Mac would.

  `prepare!/1` makes each one load from inside the app wherever the app is copied:

    * a library's own name (its install name) becomes `@rpath/<file name>`
    * search paths outside the release (an absolute path into this machine's `_build`)
      are removed
    * for each `@rpath/<name>` it loads that another library of the release provides, a
      search path `@loader_path/<folder of that library, relative to this one>` is added
    * debug symbol folders (`*.dSYM`) are removed

  The libraries are signed in the app by its Xcode project
  (`CauldronNative.Build.Apple`), with the app's own identity, after they are copied in.
  """

  alias CauldronNative.Build.Shell

  @type load_commands :: %{id: String.t() | nil, dependencies: [String.t()], rpaths: [String.t()]}

  @doc "Prepare every native library of the release in `folder`, as the module documentation describes."
  @spec prepare!(String.t()) :: :ok
  def prepare!(folder) do
    for symbols <- Path.wildcard(Path.join(folder, "lib/*/priv/**/*.dSYM")),
        do: File.rm_rf!(symbols)

    libraries = libraries(folder)
    for library <- libraries, do: relink!(library, libraries)
    :ok
  end

  @doc "The native libraries of the release in `folder`."
  @spec libraries(String.t()) :: [String.t()]
  def libraries(folder) do
    folder
    |> Path.join("lib/*/priv/**/*.{so,dylib}")
    |> Path.wildcard()
    |> Enum.filter(&File.regular?/1)
  end

  @doc """
  The `install_name_tool` arguments that make `library`, whose load commands are
  `commands`, load from among `libraries`: its new install name, the absolute search
  paths to remove and the `@loader_path` search paths to add.
  """
  @spec changes(String.t(), load_commands(), [String.t()]) :: [String.t()]
  def changes(library, commands, libraries) do
    wanted = search_paths(library, commands.dependencies, libraries)
    absolute = Enum.filter(commands.rpaths, &String.starts_with?(&1, "/"))
    added = wanted -- commands.rpaths

    id_change(library, commands.id) ++
      Enum.flat_map(absolute, &["-delete_rpath", &1]) ++
      Enum.flat_map(added, &["-add_rpath", &1])
  end

  @doc """
  Reads `otool -l` output into a library's install name, the libraries it loads and its
  search paths.
  """
  @spec parse(String.t()) :: load_commands()
  def parse(output) do
    commands =
      ~r/cmd (LC_ID_DYLIB|LC_LOAD_DYLIB|LC_LOAD_WEAK_DYLIB|LC_REEXPORT_DYLIB|LC_RPATH)\n.*?(?:name|path) (.+?) \(offset/s
      |> Regex.scan(output, capture: :all_but_first)

    %{
      id: Enum.find_value(commands, fn [cmd, value] -> if cmd == "LC_ID_DYLIB", do: value end),
      dependencies:
        for([cmd, value] <- commands, cmd not in ["LC_ID_DYLIB", "LC_RPATH"], do: value),
      rpaths: for([cmd, value] <- commands, cmd == "LC_RPATH", do: value)
    }
  end

  defp relink!(library, libraries) do
    commands = library |> load_commands() |> parse()

    case changes(library, commands, libraries) do
      [] -> :ok
      arguments -> _ = Shell.output!("install_name_tool", arguments ++ [library])
    end
  end

  defp load_commands(library), do: Shell.output!("otool", ["-l", library])

  defp search_paths(library, dependencies, libraries) do
    for "@rpath/" <> name <- dependencies,
        provider = Enum.find(libraries, &(Path.basename(&1) == name)),
        provider != nil,
        provider != library,
        uniq: true,
        do: loader_path(Path.dirname(library), Path.dirname(provider))
  end

  defp loader_path(from, to) do
    case relative(Path.split(from), Path.split(to)) do
      [] -> "@loader_path"
      parts -> Path.join(["@loader_path" | parts])
    end
  end

  defp relative([same | from], [same | to]), do: relative(from, to)
  defp relative(from, to), do: List.duplicate("..", length(from)) ++ to

  defp id_change(_library, nil), do: []

  defp id_change(library, id) do
    own = "@rpath/" <> Path.basename(library)
    if id == own, do: [], else: ["-id", own]
  end
end
