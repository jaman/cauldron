defmodule Cauldron.Hearth.Credits do
  @moduledoc """
  A game's credits (`Cauldron.Credits`) made from what the project uses:

    * `:models` — each file `priv/models.json` copies out of an imachine library, with the
      models and helpers its item was made with and their licenses; one made with terms
      that forbid commercial use (their license or terms say "non-commercial",
      "noncommercial" or "research") says so in its terms
    * `:art` — the pictures under `priv/art`
    * `:music` — the project's songs (`Cauldron.Song` modules) and the song bundles under
      `priv` (`bundle.json`) with their provenance
    * `:instruments` — the sampled instruments registered with `TuningFork.Sfz`, with the
      credit their license asks for
    * `:code` — the project's dependencies, outside tests, with their package licenses

  `write/2` writes the module `GAME.Credits` through the editor's buffers, keeping the
  lines of a group it does not make (`:thanks`, say) from the module already there, and
  names it in the project (`credits GAME.Credits`) when the project names none.

      lines = Cauldron.Hearth.Credits.gather(game)
      {:ok, "lib/emberwick/credits.ex"} = Cauldron.Hearth.Credits.write(game, doc)
  """

  alias Cauldron.Hearth.Build.MixFile
  alias Cauldron.Hearth.{Document, Game}

  @made [:models, :art, :music, :instruments, :code]
  @restricted ~r/non-?commercial|research/i
  @editor "credits"

  @doc "The credit lines of `game`'s project, in the groups above."
  @spec gather(Game.t()) :: [Cauldron.Credits.line()]
  def gather(%Game{} = game) do
    models(game.root) ++
      art(game.root) ++
      songs(game) ++ bundles(game.root) ++ instruments() ++ code(game.root)
  end

  @doc "The source of `project`'s credits module holding `lines`, formatted with `formatter` options."
  @spec source(module(), [Cauldron.Credits.line()], keyword()) :: String.t()
  def source(project, lines, formatter \\ []) do
    name = project.__cauldron__(:project).name

    """
    defmodule #{inspect(project)}.Credits do
      @moduledoc "The people and work #{name} is made with."

      use Cauldron.Credits

    #{Enum.map_join(lines, "\n", &line_source/1)}
    end
    """
    |> Code.format_string!(formatter)
    |> IO.iodata_to_binary()
    |> Kernel.<>("\n")
  end

  @doc "Writes `game`'s credits module and names it in the project; answers the module's file."
  @spec write(Game.t(), GenServer.server()) :: {:ok, String.t()} | {:error, String.t()}
  def write(%Game{} = game, doc) do
    module = Module.concat(game.project, Credits)
    file = "lib/#{game.app}/credits.ex"
    lines = gather(game) ++ kept(module)

    with :ok <- put(doc, file, source(game.project, lines, game.formatter)),
         :ok <- declare(game, doc, module) do
      {:ok, file}
    end
  end

  defp models(root) do
    case File.read(Path.join(root, "priv/models.json")) do
      {:ok, json} ->
        manifest = JSON.decode!(json)
        library = Path.expand(manifest["library"])
        Enum.map(Enum.sort(manifest["models"]), fn {name, item} -> model(library, name, item) end)

      {:error, :enoent} ->
        []
    end
  end

  defp model(library, name, item) do
    meta =
      case File.read(Path.join([library, item, "meta.json"])) do
        {:ok, json} -> JSON.decode!(json)
        {:error, _reason} -> %{}
      end

    made = Map.get(meta, "made_with", [])

    %{
      group: :models,
      what: "#{name}.glb (#{Map.get(meta, "kind", "model")})",
      source: "imachine library item #{item}",
      license: made |> Enum.map(&"#{&1["label"]}: #{&1["license"]}") |> Enum.uniq() |> join(),
      terms: restricted(made)
    }
  end

  defp restricted(made) do
    case Enum.filter(made, &Regex.match?(@restricted, "#{&1["license"]} #{&1["terms"]}")) do
      [] -> nil
      found -> "not for commercial use: " <> Enum.map_join(found, ", ", & &1["label"])
    end
  end

  defp art(root) do
    case Path.wildcard(Path.join(root, "priv/art/**/*.{pic,png}")) do
      [] ->
        []

      pictures ->
        [
          %{
            group: :art,
            what: "#{length(pictures)} pictures in priv/art",
            source: nil,
            license: nil,
            terms: nil
          }
        ]
    end
  end

  defp songs(game) do
    for module <- Application.spec(game.app, :modules) || [],
        Code.ensure_loaded?(module),
        function_exported?(module, :__cauldron__, 1),
        module.__cauldron__(:role) == :song do
      %{
        group: :music,
        what: inspect(module),
        source: "written in the game",
        license: nil,
        terms: nil
      }
    end
  end

  defp bundles(root) do
    for path <- Path.wildcard(Path.join(root, "priv/**/bundle.json")) do
      bundle = path |> File.read!() |> JSON.decode!()
      provenance = Map.get(bundle, "provenance") || %{}

      %{
        group: :music,
        what: Map.get(bundle, "title", Path.basename(Path.dirname(path))),
        source: provenance |> Enum.map(fn {key, value} -> "#{key}: #{value}" end) |> join(),
        license: nil,
        terms: nil
      }
    end
  end

  defp instruments do
    if Code.ensure_loaded?(TuningFork.Sfz) do
      for {name, instrument} <- Enum.sort(TuningFork.Sfz.instruments()) do
        %{
          group: :instruments,
          what: "#{name}: #{instrument.what}",
          source: instrument.credit,
          license: instrument.license,
          terms: nil
        }
      end
    else
      []
    end
  end

  defp code(root) do
    with {:ok, text} <- File.read(Path.join(root, "mix.exs")),
         {:ok, deps} <- MixFile.deps(text) do
      for dep <- deps, not test_only?(dep), do: code_line(root, dep)
    else
      _unreadable -> []
    end
  end

  defp test_only?({_name, opts}) when is_list(opts), do: test_only?(Keyword.get(opts, :only))
  defp test_only?({_name, _version, opts}), do: test_only?(Keyword.get(opts, :only))
  defp test_only?({_name, _version}), do: false
  defp test_only?(nil), do: false
  defp test_only?(only), do: :prod not in List.wrap(only) and only != :prod

  defp code_line(root, dep) do
    name = elem(dep, 0)

    %{
      group: :code,
      what: Atom.to_string(name),
      source: nil,
      license: license(root, dep),
      terms: nil
    }
  end

  defp license(root, {_name, opts}) when is_list(opts) do
    case Keyword.fetch(opts, :path) do
      {:ok, path} -> path_license(Path.expand(path, root))
      :error -> nil
    end
  end

  defp license(root, dep),
    do: hex_license(Path.join([root, "deps", Atom.to_string(elem(dep, 0))]))

  defp path_license(folder) do
    with {:ok, text} <- File.read(Path.join(folder, "mix.exs")),
         [_, listed] <- Regex.run(~r/licenses:\s*\[([^\]]*)\]/, text) do
      listed |> String.replace(~r/["\s]/, "") |> String.split(",", trim: true) |> join()
    else
      _none -> nil
    end
  end

  defp hex_license(folder) do
    with {:ok, terms} <-
           :file.consult(String.to_charlist(Path.join(folder, "hex_metadata.config"))),
         {_key, licenses} <- List.keyfind(terms, "licenses", 0) do
      join(licenses)
    else
      _none -> nil
    end
  end

  defp kept(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :__cauldron__, 1),
      do: Enum.reject(module.__cauldron__(:credits), &(&1.group in @made)),
      else: []
  end

  defp put(doc, file, text) do
    case Document.buffer(doc, file) do
      nil ->
        Document.create(doc, file, text)

      %{text: ^text} ->
        :ok

      buffer ->
        case Document.apply(doc, @editor, file, buffer.version, {:text, text}, "make the credits") do
          {:ok, _changed} -> :ok
          {:error, reason} -> {:error, "#{file}: #{reason}"}
        end
    end
  end

  defp declare(game, doc, module) do
    if game.project.__cauldron__(:project).credits,
      do: :ok,
      else: declared(game, doc, module)
  end

  defp declared(game, doc, module) do
    file =
      game.project.module_info(:compile)[:source]
      |> List.to_string()
      |> Path.relative_to(game.root)

    version = Document.buffer(doc, file).version

    case Document.apply(
           doc,
           @editor,
           file,
           version,
           {:insert, {:end_of, game.project}, "credits #{inspect(module)}"},
           "name the credits"
         ) do
      {:ok, _changed} -> :ok
      {:error, reason} -> {:error, "#{file}: #{reason}"}
    end
  end

  defp line_source(line) do
    options =
      [source: line.source, license: line.license, terms: line.terms]
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Enum.map_join("", fn {key, value} -> ", #{key}: #{inspect(value)}" end)

    "credit #{inspect(line.group)}, #{inspect(line.what)}#{options}"
  end

  defp join([]), do: nil
  defp join(parts), do: Enum.join(parts, "; ")
end
