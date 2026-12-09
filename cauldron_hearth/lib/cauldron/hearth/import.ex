defmodule Cauldron.Hearth.Import do
  @moduledoc """
  Levels from other editors written into the game as scene modules: LDtk projects, Tiled
  maps, the rooms of a GameMaker game's data file, text maps with a legend onto a tile set
  the game has, and Doom-format levels as sectors scenes (`Cauldron.Hearth.Import.Doom`).

      {:ok, :ldtk} = Cauldron.Hearth.Import.format("maps/world.ldtk")
      {:ok, ["Level_0", "Level_1"]} = Cauldron.Hearth.Import.levels("maps/world.ldtk")
      {:ok, level} = Cauldron.Hearth.Import.read("maps/world.ldtk", "Level_0", [])
      {:ok, plan} = Cauldron.Hearth.Import.plan(game, level, module: Emberwick.Cave, kinds: kinds)
      :ok = Cauldron.Hearth.Import.write(doc, game, plan)

  A level whose tiles come from its own pictures gets a tile set module of its own beside
  the scene (the scene's name and `Tiles`), its tiles cut, flipped, scaled to the game's
  tile size and packed into a new sheet under `priv/art/` (`Cauldron.Hearth.Import.Sheet`).
  A text map's characters name tiles of a tile set the game has (`read/3`'s `:tiles` and
  `:legend`). Objects become things of the game's kinds by name, or zones and points
  (`Cauldron.Hearth.Import.Source`); the plan's report names what was not carried over.
  Nothing is written over: a file that exists already stops the write.
  """

  alias Cauldron.Hearth.{Document, Game}
  alias Cauldron.Hearth.Import.{Doom, GameMaker, Ldtk, Level, Sheet, Source, TextMap, Tiled}

  @type format :: :ldtk | :tiled | :text | :game_maker | :doom
  @type file :: %{file: String.t(), module: module(), text: String.t()}
  @type plan :: %{
          scene: file(),
          tiles: file() | nil,
          assets: [%{path: String.t(), bytes: binary()}],
          report: [String.t()]
        }

  @doc "The format of the file at `path`, by its extension."
  @spec format(Path.t()) :: {:ok, format()} | {:error, String.t()}
  def format(path) do
    case path |> Path.extname() |> String.downcase() do
      ".ldtk" ->
        {:ok, :ldtk}

      ext when ext in [".tmj", ".tmx", ".json"] ->
        {:ok, :tiled}

      ext when ext in [".txt", ".map", ".xp"] ->
        {:ok, :text}

      ext when ext in [".win", ".ios", ".unx", ".droid"] ->
        {:ok, :game_maker}

      ".wad" ->
        {:ok, :doom}

      ext ->
        {:error,
         "Hearth imports .ldtk, .tmj, .tmx, .txt, .map, .xp, .wad and GameMaker data files, not #{ext}"}
    end
  end

  @doc """
  The levels in the file at `path`: an LDtk project's level names, a GameMaker game's room
  names, a WAD's level names, or the file's name.
  """
  @spec levels(Path.t()) :: {:ok, [String.t()]} | {:error, String.t()}
  def levels(path) do
    with {:ok, format} <- format(path), :ok <- exists(path) do
      case format do
        :ldtk -> Ldtk.levels(path)
        :game_maker -> GameMaker.levels(path)
        :doom -> Doom.levels(path)
        _one -> {:ok, [Path.basename(path)]}
      end
    end
  end

  @doc """
  Level `name` of the file at `path`. A text map takes `:tiles`, the game's tile set its
  characters name, and `:legend`, each character's tile (`TextMap.by_glyph/2` suggests
  one).
  """
  @spec read(Path.t(), String.t(), keyword()) :: {:ok, Level.t()} | {:error, String.t()}
  def read(path, name, opts) do
    with {:ok, format} <- format(path), :ok <- exists(path) do
      case format do
        :ldtk -> Ldtk.read(path, name)
        :tiled -> Tiled.read(path)
        :game_maker -> GameMaker.read(path, name)
        :text -> TextMap.read(path, Keyword.fetch!(opts, :tiles), Keyword.fetch!(opts, :legend))
        :doom -> {:error, "a Doom level is planned from its file, with plan/4"}
      end
    end
  end

  @doc """
  The plan for level `name` of the file at `path`, read and planned in one: `plan/3`'s
  options, with `read/3`'s for a text map, and for a Doom level `:types`, the kind each
  thing type is placed as (`Cauldron.Hearth.Import.Doom.plan/4`).
  """
  @spec plan(Game.t(), Path.t(), String.t(), keyword()) :: {:ok, plan()} | {:error, String.t()}
  def plan(%Game{} = game, path, name, opts) do
    with {:ok, format} <- format(path), :ok <- exists(path) do
      planned(format, game, path, name, opts)
    end
  end

  defp planned(:doom, game, path, name, opts) do
    Doom.plan(game, path, name,
      module: Keyword.fetch!(opts, :module),
      kinds: Keyword.get(opts, :types, %{})
    )
  end

  defp planned(_plane, game, path, name, opts) do
    with {:ok, level} <- read(path, name, opts), do: plan(game, level, opts)
  end

  @doc """
  The files that write `level` into `game` as scene `:module`, its things matched against
  `:kinds`: the scene, its tile set when it brings its own tiles, its sheet, and the report.
  """
  @spec plan(Game.t(), Level.t(), keyword()) :: {:ok, plan()} | {:error, String.t()}
  def plan(%Game{} = game, %Level{} = level, opts) do
    module = Keyword.fetch!(opts, :module)
    kinds = Keyword.get(opts, :kinds, [])

    with :ok <- free(game, module),
         {:ok, tile_set, tiles, assets, names, packed_report} <- tiles(game, level, module),
         {:ok, scene_text, report} <-
           Source.scene(level, module, tiles: tile_set, names: names, kinds: kinds),
         {:ok, scene_text} <- Source.formatted(scene_text, game) do
      {:ok,
       %{
         scene: %{file: Source.file_of(module), module: module, text: scene_text},
         tiles: tiles,
         assets: assets,
         report: level.report ++ packed_report ++ report
       }}
    end
  end

  @doc "Writes `plan` into the game open in `doc`: its sheet, then its tile set and scene, each saved."
  @spec write(GenServer.server(), Game.t(), plan()) :: :ok | {:error, String.t()}
  def write(doc, %Game{root: root}, plan) do
    modules = Enum.reject([plan.tiles, plan.scene], &is_nil/1)

    with :ok <- unwritten(root, Enum.map(plan.assets, & &1.path) ++ Enum.map(modules, & &1.file)) do
      Enum.each(plan.assets, &write_asset(root, &1))
      Enum.reduce_while(modules, :ok, fn module, :ok -> written(write_module(doc, module)) end)
    end
  end

  defp write_asset(root, asset) do
    path = Path.join(root, asset.path)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, asset.bytes)
  end

  defp write_module(doc, module) do
    with :ok <- Document.create(doc, module.file, module.text),
         do: Document.save(doc, module.file)
  end

  defp written(:ok), do: {:cont, :ok}
  defp written({:error, message}), do: {:halt, {:error, message}}

  defp tiles(_game, %Level{tiles: tiles}, _module) when tiles != nil,
    do: {:ok, tiles, nil, [], %{}, []}

  defp tiles(game, level, module) do
    size = Sheet.tile_size(game.project)
    tiles_module = Module.concat([inspect(module) <> "Tiles"])
    sheet = "priv/art/#{module |> Module.split() |> List.last() |> Sheet.snake()}_tiles.png"

    with :ok <- free(game, tiles_module),
         {:ok, packed} <- Sheet.pack(level, size) do
      text = Source.tiles(tiles_module, sheet, size, packed.tiles, level.name)

      with {:ok, text} <- Source.formatted(text, game) do
        names = Map.new(packed.tiles, &{&1.cell, &1.name})
        report = ["#{length(packed.tiles)} tiles packed into #{sheet} at #{size} pixels"]

        {:ok, tiles_module,
         %{file: Source.file_of(tiles_module), module: tiles_module, text: text},
         [%{path: sheet, bytes: packed.png}], names, report}
      end
    end
  end

  defp free(game, module) do
    cond do
      Code.ensure_loaded?(module) ->
        {:error, "#{inspect(module)} exists already"}

      File.exists?(Path.join(game.root, Source.file_of(module))) ->
        {:error, "#{Source.file_of(module)} exists already"}

      true ->
        :ok
    end
  end

  defp unwritten(root, paths) do
    case Enum.find(paths, &File.exists?(Path.join(root, &1))) do
      nil -> :ok
      path -> {:error, "#{path} exists already"}
    end
  end

  defp exists(path), do: if(File.regular?(path), do: :ok, else: {:error, "no file at #{path}"})
end
