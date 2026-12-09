defmodule Cauldron.Project.Assets do
  @moduledoc """
  A project's pictures, installed once per node: its arts (`Cauldron.Art`) and the
  tiles of every tile set its scenes use (`Cauldron.Tiles`), in one `Cauldron2D.Atlas`
  named for the project, and each scene's cells for drawing.

      Cauldron.Project.Assets.install(Emberwick)
      Cauldron.Project.Assets.art(Emberwick, :keeper)

  The scenes are the modules of the project's application that `use Cauldron.Scene`.
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Project.Fonts
  alias Cauldron.Project.Tints
  alias Cauldron2D.Atlas

  @type t :: %{
          atlas: Atlas.name(),
          tile: pos_integer(),
          arts: %{atom() => Cauldron2D.Art.t()},
          firsts: %{atom() => atom()},
          scenes: [module()],
          tile_sets: [module()],
          cells: %{module() => %{{integer(), integer()} => Cauldron2D.Surface.cell()}},
          built: pos_integer()
        }

  @doc "Installs `project`'s atlas and keeps its arts; returns the atlas name. Installing again does nothing."
  @spec install(module()) :: Atlas.name()
  def install(project) do
    case :persistent_term.get({__MODULE__, project}, nil) do
      nil -> build(project).atlas
      assets -> assets.atlas
    end
  end

  @doc "`project`'s installed assets, installing them first if they are not."
  @spec get(module()) :: t()
  def get(project) do
    case :persistent_term.get({__MODULE__, project}, nil) do
      nil -> build(project)
      assets -> assets
    end
  end

  @doc "Installs `project`'s assets again from its modules as they are loaded now, and returns them."
  @spec refresh(module()) :: t()
  def refresh(project), do: build(project)

  @doc """
  `project`'s assets with the cells of `scenes` read again from those modules as they are
  loaded now. A scene that uses a tile set the atlas lacks installs everything again.
  """
  @spec refresh_scenes(module(), [module()]) :: t()
  def refresh_scenes(project, scenes) do
    assets = get(project)
    sets = scenes |> Enum.flat_map(&tile_sets/1) |> Enum.uniq()

    if Enum.all?(sets, &(&1 in assets.tile_sets)) do
      cells = Enum.reduce(scenes, assets.cells, &Map.put(&2, &1, cells(&1)))
      assets = %{assets | cells: cells, scenes: Enum.uniq(assets.scenes ++ scenes)}
      :persistent_term.put({__MODULE__, project}, assets)
      assets
    else
      build(project)
    end
  end

  @doc "The art `name` of `project`; raises `KeyError` when there is none."
  @spec art(module(), atom()) :: Cauldron2D.Art.t()
  def art(project, name), do: Map.fetch!(get(project).arts, name)

  @doc "The animation art `name` starts in: its first declared."
  @spec first_animation(module(), atom()) :: atom()
  def first_animation(project, name), do: Map.fetch!(get(project).firsts, name)

  @doc "How many of the art's pixels make a tile."
  @spec tile(module()) :: pos_integer()
  def tile(project), do: get(project).tile

  @doc "The atlas name for `project`."
  @spec atlas_name(module()) :: Atlas.name()
  def atlas_name(project), do: Declare.short_name(project)

  @doc "What scene `scene` shows at tile `{x, y}`, as `Cauldron2D.Surface` takes a cell."
  @spec cell(module(), module(), {integer(), integer()}) :: Cauldron2D.Surface.cell()
  def cell(project, scene, position) do
    case get(project).cells do
      %{^scene => cells} -> Map.get(cells, position, :void)
      _other -> :void
    end
  end

  @doc "Every scene module of `project`'s application."
  @spec scenes(module()) :: [module()]
  def scenes(project) do
    app = project.__cauldron__(:project).app
    Application.load(app)
    {:ok, modules} = :application.get_key(app, :modules)
    modules |> Enum.filter(&Declare.is?(&1, :scene)) |> Enum.sort()
  end

  defp build(project) do
    declared = project.__cauldron__(:project)
    name = atlas_name(project)
    art_module = declared.art
    tile = if art_module, do: art_module.__cauldron__(:tile), else: 32
    arts = if art_module, do: Cauldron.Art.load(art_module), else: []
    scenes = scenes(project)
    tile_sets = scenes |> Enum.flat_map(&tile_sets/1) |> Enum.uniq()

    for set <- tile_sets, set.__cauldron__(:size) != tile do
      raise ArgumentError,
            "#{inspect(set)} has tiles of #{set.__cauldron__(:size)} pixels; the art's tile is #{tile}"
    end

    atlas = Cauldron2D.Art.atlas(name, arts, tile: tile, void: {10, 10, 14})
    atlas = Enum.reduce(tile_sets, atlas, &Cauldron.Tiles.put(&2, &1))
    atlas = atlas |> Fonts.put() |> Tints.put()
    Atlas.install(atlas)

    assets = %{
      atlas: name,
      tile: tile,
      arts: Map.new(arts, &{&1.name, &1}),
      firsts:
        if(art_module,
          do: Map.new(art_module.__cauldron__(:arts), &{&1.name, &1.first}),
          else: %{}
        ),
      scenes: scenes,
      tile_sets: tile_sets,
      cells: Map.new(scenes, &{&1, cells(&1)}),
      built: System.unique_integer([:positive, :monotonic])
    }

    :persistent_term.put({__MODULE__, project}, assets)
    assets
  end

  defp tile_sets(scene) do
    layered = for %{tiles: %{set: set}} <- scene.__cauldron__(:layers), do: set

    case scene.__cauldron__(:sector_map) do
      {_file, opts} -> [Keyword.fetch!(opts, :pictures) | layered]
      nil -> layered
    end
  end

  defp cells(scene) do
    layers =
      for %{tiles: %{set: set, cells: cells}} <- scene.__cauldron__(:layers), do: {set, cells}

    positions = layers |> Enum.flat_map(fn {_set, cells} -> Map.keys(cells) end) |> Enum.uniq()

    Map.new(positions, fn position ->
      keys =
        for {set, cells} <- layers,
            name = Map.get(cells, position),
            name != nil,
            do: Cauldron.Tiles.key(set, name)

      {position, {hd(keys), tl(keys), nil}}
    end)
  end
end
