defmodule Cauldron.Scene3D do
  @moduledoc """
  A 3D level laid out in blocks, models and lights, for a `space: :three_d` scene or a
  plane scene's `:three_d` view (`Cauldron.Scene`'s `scene_3d`): the ground it stands on,
  its sky, its blocks, its models, its props and its lights. Measures are in tiles, taken
  as meters: `x` east, `y` up and `z` the scene's `y`, south, so a thing at the scene's
  `{x, y}` stands at `{x, height, y}`, on the ground or on a block low enough to step on.

      defmodule Emberwick.Village do
        use Cauldron.Scene3D

        floor {48, 36}, color: "#4f7d3c"
        sky top: "#4a6fa5", horizon: "#e8b98a", ambient: "#8090a0"
        block :box, {6.0, 4.0, 5.0}, at: {11.0, 0.0, 8.5}, color: "#87603e", faces: [top: "#a8513a"]
        block :cylinder, {1.2, 0.8}, at: {24.0, 0.0, 18.0}, color: "#6b665f"
        model "priv/models/well.glb", at: {30.0, 0.0, 20.0}, turn: 1.57, solid: 0.8
        light at: {24.0, 1.5, 18.0}, color: "#ffc070", reach: 8.0, intensity: 4.0
      end

  ## Declarations

    * `floor {width, depth}, color:` — flat ground under the whole level, which things
      walk on. A level has a floor or a terrain
    * `terrain store, options` — ground of `Cauldron.OpenWorld` cells, kept in `store`
      (`Cauldron.OpenWorld.Store`, `{module, config}`), with its heights, ground kinds,
      water and the things standing in it. Options:
        * `cells:` — `{columns, rows}`, the ranges of cell addresses drawn. Required
        * `cell_size:` — a cell's side in tiles (default `16.0`); `samples:` — heights a
          side (default `32`)
        * `color:` — the ground's color, or `colors:`, one for each of the cells' four
          ground kinds
        * `water:` — the water's color (default none drawn)
        * `things:` — `[kind: prop]`, the prop each kind of the cells' things is drawn
          with; a kind not named is not drawn
        * `cover:` — props spread over the ground: `[prop: name, kind: 0..3, per: number]`,
          `per` places a square tile where that ground kind lies
        * `steepest:` — the steepest rise over run things walk up (default `1.0`)
      Things walk within the scene's size, or the floor's
    * `sky options` — the environment's colors: `top:`, `horizon:`, `ground:` (below the
      horizon), `ambient:` and `ambient_intensity:`, `fog:`, its density, and
      `fog_color:` (default the horizon)
    * `block kind, size, options` — a block (`Cauldron3D.Scene.Block`): `:box`, `:wedge`
      and `:stairs` take `{w, h, d}` (stairs `steps:`), `:cylinder` takes
      `{radius, height}` (`sides:`), and `:arch` `{w, h, d}` (`thickness:`, `sides:`).
      Options: `at:`, the center of its foot; `turn:`, radians about the vertical;
      `color:`; and `faces:`, a color for each face it names
      (`Cauldron3D.Scene.Block.faces/1`). A block walls things in where it stands between
      knee and head height over where they stand, and things stand on its top where it is
      no higher than a knee
    * `prop name, blocks, options` — a look made of blocks, each `{kind, size, options}`
      as `block` takes them and placed from the prop's foot, for the terrain's things and
      cover. Option `solid:`, the radius round each of its things that things cannot walk
      into
    * `model file, options` — a glTF or VRM file under the game's `priv/`: `at:`, `turn:`,
      `scale:`, and `solid:`, the radius round it that things cannot walk into
    * `light options` — a point light: `at:`, `color:`, `reach:` in tiles, `intensity:`

  `__cauldron__(:level)` gives the declarations as data; `Cauldron.Project.Space3D` builds
  the level from them.
  """

  alias Cauldron.Project.Declare

  @kinds [:box, :wedge, :stairs, :cylinder, :arch]

  defmacro __using__(_opts) do
    quote do
      import Cauldron.Scene3D,
        only: [floor: 2, terrain: 2, sky: 1, block: 3, prop: 2, prop: 3, model: 2, light: 1]

      Module.register_attribute(__MODULE__, :cauldron_blocks, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_models, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_lights, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_props, accumulate: true)
      @cauldron_floor nil
      @cauldron_terrain nil
      @cauldron_sky []
      @before_compile Cauldron.Scene3D
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    floor = Module.get_attribute(env.module, :cauldron_floor)
    terrain = Module.get_attribute(env.module, :cauldron_terrain)

    Declare.check!(
      floor == nil != (terrain == nil),
      env,
      "a 3D level needs one of floor {width, depth}, color: \"#rrggbb\" or terrain store, cells: {columns, rows}"
    )

    quote do
      @doc false
      def __cauldron__(:role), do: :scene_3d

      @doc false
      def __cauldron__(:level) do
        %{
          floor: @cauldron_floor,
          terrain: @cauldron_terrain,
          sky: @cauldron_sky,
          blocks: Enum.reverse(@cauldron_blocks),
          props: Map.new(@cauldron_props),
          models: Enum.reverse(@cauldron_models),
          lights: Enum.reverse(@cauldron_lights)
        }
      end
    end
  end

  @doc "Flat ground under the whole level, `{width, depth}` tiles, with its `color:`."
  defmacro floor(size, opts) do
    at = {__CALLER__.file, __CALLER__.line}

    quote do
      unquote(__MODULE__).__floor__!(unquote(size), unquote(opts), unquote(Macro.escape(at)))

      @cauldron_floor %{
        size: unquote(size),
        color: Keyword.get(unquote(opts), :color, "#808080")
      }
    end
  end

  @doc "Ground of open-world cells from `store`, drawn as `opts` say."
  defmacro terrain(store, opts) do
    at = {__CALLER__.file, __CALLER__.line}

    quote do
      @cauldron_terrain unquote(__MODULE__).__terrain__!(
                          unquote(store),
                          unquote(opts),
                          unquote(Macro.escape(at))
                        )
    end
  end

  @doc "The environment's colors and fog."
  defmacro sky(opts), do: quote(do: @cauldron_sky(unquote(opts)))

  @doc "A block of `kind` and `size`, placed by `opts`."
  defmacro block(kind, size, opts) do
    at = {__CALLER__.file, __CALLER__.line}

    quote do
      @cauldron_blocks unquote(__MODULE__).__block__!(
                         unquote(kind),
                         unquote(size),
                         unquote(opts),
                         unquote(Macro.escape(at))
                       )
    end
  end

  @doc "A look named `name` made of `blocks`, for the terrain's things and cover."
  defmacro prop(name, blocks, opts \\ []) do
    at = {__CALLER__.file, __CALLER__.line}

    quote do
      @cauldron_props {unquote(name),
                       %{
                         blocks:
                           Enum.map(unquote(blocks), fn {kind, size, block_opts} ->
                             unquote(__MODULE__).__block__!(
                               kind,
                               size,
                               block_opts,
                               unquote(Macro.escape(at))
                             )
                           end),
                         solid: Keyword.get(unquote(opts), :solid)
                       }}
    end
  end

  @doc "A model from `file` under the game's `priv/`, placed by `opts`."
  defmacro model(file, opts) do
    quote do
      @cauldron_models %{
        file: unquote(file),
        at: Keyword.get(unquote(opts), :at, {0.0, 0.0, 0.0}),
        turn: Keyword.get(unquote(opts), :turn, 0.0),
        scale: Keyword.get(unquote(opts), :scale, 1.0),
        solid: Keyword.get(unquote(opts), :solid)
      }
    end
  end

  @doc "A point light."
  defmacro light(opts) do
    quote do
      @cauldron_lights %{
        at: Keyword.fetch!(unquote(opts), :at),
        color: Keyword.get(unquote(opts), :color, "#ffffff"),
        reach: Keyword.get(unquote(opts), :reach, 6.0),
        intensity: Keyword.get(unquote(opts), :intensity, 1.0)
      }
    end
  end

  @doc false
  def __floor__!({width, depth}, opts, at) when is_number(width) and is_number(depth) do
    Declare.check!(width > 0 and depth > 0, at, "the floor's width and depth are more than 0")
    Declare.check!(Keyword.keyword?(opts), at, "floor options are a keyword list")
  end

  def __floor__!(other, _opts, at),
    do: Declare.fail!(at, "floor takes {width, depth}, got: #{inspect(other)}")

  @doc false
  def __terrain__!({module, _config} = store, opts, at) when is_atom(module) do
    Declare.check!(Keyword.keyword?(opts), at, "terrain options are a keyword list")

    Declare.check!(
      match?({%Range{}, %Range{}}, Keyword.get(opts, :cells)),
      at,
      "terrain needs cells: {columns, rows}, two ranges of cell addresses"
    )

    %{
      store: store,
      cells: Keyword.fetch!(opts, :cells),
      cell_size: Keyword.get(opts, :cell_size, 16.0) / 1,
      samples: Keyword.get(opts, :samples, 32),
      colors: Keyword.get(opts, :colors, [Keyword.get(opts, :color, "#4f7d3c")]),
      water: Keyword.get(opts, :water),
      things: Keyword.get(opts, :things, []),
      cover: Keyword.get(opts, :cover, []),
      steepest: Keyword.get(opts, :steepest, 1.0) / 1
    }
  end

  def __terrain__!(other, _opts, at),
    do:
      Declare.fail!(
        at,
        "terrain takes a store {module, config} (Cauldron.OpenWorld.Store), got: #{inspect(other)}"
      )

  @doc false
  def __block__!(kind, size, opts, at) do
    Declare.check!(
      kind in @kinds,
      at,
      "a block is one of #{inspect(@kinds)}, got: #{inspect(kind)}"
    )

    %{
      kind: kind,
      size: size,
      at: Keyword.get(opts, :at, {0.0, 0.0, 0.0}),
      turn: Keyword.get(opts, :turn, 0.0),
      color: Keyword.get(opts, :color, "#a0a0a0"),
      faces: Keyword.get(opts, :faces, []),
      steps: Keyword.get(opts, :steps, 4),
      sides: Keyword.get(opts, :sides, 16),
      thickness: Keyword.get(opts, :thickness, 0.5)
    }
  end
end
