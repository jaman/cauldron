defmodule Cauldron.Scene do
  @moduledoc """
  A scene: a level, a room or a screen, with its layers of tiles, things, zones and
  regions.

      defmodule Emberwick.Square do
        use Cauldron.Scene, space: :plane

        size {16, 12}
        point :start, {8, 9}

        layer :ground do
          tiles Emberwick.Tiles, legend: [g: :grass, c: :cobble], map: \"\"\"
          gggggggggggggggg
          ...
          \"\"\"
        end

        layer :play do
          thing Emberwick.Hearth, at: {8, 6}
          thing Emberwick.Keeper, at: {8, 8}
        end

        layer :zones do
          zone :square, box: {2, 2, 14, 10}
        end
      end

  A scene is measured in tiles, `{0, 0}` its top left. A thing's `at` is where its
  look's origin lands.

  ## `use Cauldron.Scene`

    * `:space` — `:plane`, a 2D world drawn in Cauldron's projections; `:sectors`, a
      sector map (`Cauldron2D.Sectors`); or `:three_d`, a 3D scene (`Cauldron3D.Scene`).
      Default `:plane`

  ## Declarations

    * `size {columns, rows}` — required for a plane
    * `edges :solid` or `edges :open` — whether its edges hold things in. Default `:solid`
    * `view projection` / `views [projection]` — the projection the scene opens in and
      the ones the players may change between (`:top`, `:iso`, `:oblique`, `:mode7`,
      `:first_person`, and `:three_d` for a plane scene with a `scene_3d` level, drawn in
      3D while its things move on its tiles). Default `:top`
    * `mood name` — the soundtrack's mood the scene starts in
    * `snapshot name` — the soundtrack's snapshot the music plays in here
    * `point name, {x, y}` — a named point
    * `path name, [{x, y}]` — a named path
    * `camera options` — `follow:` a kind (the player's own thing of it), `deadzone:`
      `{width, height}` in tiles, `lag:` seconds, `bounds: true` to keep the view inside
      the scene, `zoom:`
    * `lighting options` — the light it is drawn in, as
      `Cauldron2D.Projection.Lighting.new/1` takes it
    * `layer name, options do ... end` — a layer; option `:scroll` `{x, y}`, how far it
      moves with the camera, and `:visible`
      * `tiles TileSet, legend: [char: tile], map: text` — a tile layer: one character a
        tile, the map no wider and no taller than the scene; a row may be shorter and the
        map may have fewer rows, with no tiles past them, so a building need not be a
        rectangle; a space is no tile unless the legend names it. A legend entry
        `{tile, Kind, fields}` puts a thing of `Kind` in each of its cells as well, and
        with `point: name` makes the step inside them a scene point, so a door is one
        character of the map (`Cauldron.Scene.Cells`)
      * `thing Kind, at: {x, y}, ...` — a thing, with any runtime key, property or
        ability settings (by the ability's short name) that differ from its kind
      * `zone name, box: {left, top, right, bottom}` — an area with no kind; or `zone
        Kind, box: ..., ...` — a thing of that kind with the box as its sensor shape
        Either takes `ambience: sound`, a sound looped on the ambience bus while the
        listener is inside, at full level `fade:` tiles in from its edges (default 2.0)
      * `regions legend: [char: region], map: text` — named regions per tile
    * `sector_map file, pictures: TileSet` — for `space: :sectors`, the sector editor's
      document under `priv/` (`Cauldron2D.Easel.Sectors`), its walls, floors and
      ceilings named by tiles of the tile set (`Cauldron.Project.Sectors`)
    * `scene_3d module` — for `space: :three_d`, its level, a `Cauldron.Scene3D` module
      (`Cauldron.Project.Space3D` builds and moves things on it)
    * `screen Screen` — the screen shown over the scene (`Cauldron.Screen`)
    * `rules Rules` — rules of the scene's own, run after the project's
    * `sequence Sequence` — a sequence started as the scene starts
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Scene.Cells

  @views [:top, :iso, :oblique, :mode7, :first_person, :three_d]
  @kept [
    space: :cauldron_space,
    size: :cauldron_size,
    view: :cauldron_view,
    mood: :cauldron_mood,
    camera: :cauldron_camera,
    lighting: :cauldron_lighting,
    screen: :cauldron_screen,
    sequence: :cauldron_sequence,
    sector_map: :cauldron_sector_map,
    scene_3d: :cauldron_scene_3d,
    edges: :cauldron_edges,
    snapshot: :cauldron_snapshot
  ]

  defmacro __using__(opts) do
    space = Keyword.get(opts, :space, :plane)

    Declare.check!(
      space in [:plane, :sectors, :three_d],
      __CALLER__,
      "space: is :plane, :sectors or :three_d"
    )

    Declare.check!(
      space != :three_d or Code.ensure_loaded?(Cauldron.Project.Space3D),
      __CALLER__,
      "a 3D scene needs cauldron_3d_scene, cauldron_3d and cauldron_3d_formats among the game's deps"
    )

    quote do
      import Cauldron.Scene,
        only: [
          size: 1,
          view: 1,
          views: 1,
          mood: 1,
          point: 2,
          path: 2,
          camera: 1,
          lighting: 1,
          layer: 2,
          layer: 3,
          tiles: 2,
          thing: 1,
          thing: 2,
          zone: 2,
          regions: 1,
          sector_map: 2,
          scene_3d: 1,
          screen: 1,
          rules: 1,
          sequence: 1,
          edges: 1,
          snapshot: 1
        ]

      Module.register_attribute(__MODULE__, :cauldron_layers, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_points, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_paths, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_rules, accumulate: true)
      @cauldron_space unquote(space)
      @cauldron_size nil
      @cauldron_view :top
      @cauldron_views nil
      @cauldron_mood nil
      @cauldron_camera []
      @cauldron_lighting nil
      @cauldron_screen nil
      @cauldron_sequence nil
      @cauldron_sector_map nil
      @cauldron_scene_3d nil
      @cauldron_layer nil
      @cauldron_edges :solid
      @cauldron_snapshot nil
      @before_compile Cauldron.Scene
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    views = Module.get_attribute(env.module, :cauldron_views) || []

    Declare.check!(
      :three_d not in views or Module.get_attribute(env.module, :cauldron_scene_3d) != nil,
      env,
      "the :three_d view needs the scene's 3D level: scene_3d Module"
    )

    Declare.check!(
      :three_d not in views or Code.ensure_loaded?(Cauldron.Project.Space3D),
      env,
      "the :three_d view needs cauldron_3d_scene, cauldron_3d and cauldron_3d_formats among the game's deps"
    )

    kept = kept_clauses(env.module)

    quote do
      @doc false
      def __cauldron__(:role), do: :scene

      def __cauldron__(:points), do: Map.new(@cauldron_points)
      def __cauldron__(:paths), do: Map.new(@cauldron_paths)
      def __cauldron__(:layers), do: Enum.reverse(@cauldron_layers)
      def __cauldron__(:rules), do: Enum.reverse(@cauldron_rules)
      unquote_splicing(kept)
    end
  end

  @doc "The soundtrack snapshot the music plays in while in this scene."
  defmacro snapshot(name), do: quote(do: @cauldron_snapshot(unquote(name)))

  @doc "The scene's size in tiles."
  defmacro size(size), do: quote(do: @cauldron_size(unquote(size)))

  @doc "Whether things may leave the scene: `:solid` holds them in, `:open` lets them go."
  defmacro edges(kind) do
    Declare.check!(kind in [:solid, :open], __CALLER__, "edges are :solid or :open")
    quote(do: @cauldron_edges(unquote(kind)))
  end

  @doc "The projection the scene opens in."
  defmacro view(projection) do
    Declare.check!(projection in @views, __CALLER__, "a view is one of #{inspect(@views)}")
    quote(do: @cauldron_view(unquote(projection)))
  end

  @doc "The projections players may change between."
  defmacro views(projections) do
    Declare.check!(
      is_list(projections) and Enum.all?(projections, &(&1 in @views)),
      __CALLER__,
      "views are some of #{inspect(@views)}"
    )

    quote(do: @cauldron_views(unquote(projections)))
  end

  @doc "The soundtrack mood the scene starts in."
  defmacro mood(name), do: quote(do: @cauldron_mood(unquote(name)))

  @doc "A named point."
  defmacro point(name, at), do: quote(do: @cauldron_points({unquote(name), unquote(at)}))

  @doc "A named path."
  defmacro path(name, points), do: quote(do: @cauldron_paths({unquote(name), unquote(points)}))

  @doc "How the camera follows."
  defmacro camera(opts), do: quote(do: @cauldron_camera(unquote(opts)))

  @doc "The light the scene is drawn in."
  defmacro lighting(opts), do: quote(do: @cauldron_lighting(unquote(opts)))

  @doc "The screen over the scene."
  defmacro screen(module), do: quote(do: @cauldron_screen(unquote(module)))

  @doc "Rules of the scene's own."
  defmacro rules(module), do: quote(do: @cauldron_rules(unquote(module)))

  @doc "A sequence started as the scene starts."
  defmacro sequence(module), do: quote(do: @cauldron_sequence(unquote(module)))

  @doc "The sector map of a `space: :sectors` scene, and the tile set its pictures come from."
  defmacro sector_map(file, opts),
    do: quote(do: @cauldron_sector_map({unquote(file), unquote(opts)}))

  @doc "The module giving the `Cauldron3D.Scene` of a `space: :three_d` scene."
  defmacro scene_3d(module), do: quote(do: @cauldron_scene_3d(unquote(module)))

  @doc "A layer of the scene."
  defmacro layer(name, opts \\ [], do: block) do
    line = __CALLER__.line

    quote do
      unquote(Declare).check!(
        @cauldron_layer == nil,
        {__ENV__.file, unquote(line)},
        "layers do not nest"
      )

      @cauldron_layer %{
        name: unquote(name),
        opts: unquote(opts),
        tiles: nil,
        regions: nil,
        things: [],
        zones: []
      }
      unquote(block)
      @cauldron_layers Cauldron.Scene.__layer__(@cauldron_layer)
      @cauldron_layer nil
    end
  end

  @doc "A tile layer's tiles."
  defmacro tiles(tile_set, opts) do
    line = __CALLER__.line

    quote do
      {layer, points} =
        Cauldron.Scene.__tiles__(
          @cauldron_layer,
          unquote(tile_set),
          unquote(opts),
          @cauldron_size,
          {__ENV__.file, unquote(line)}
        )

      @cauldron_layer layer
      Enum.each(points, &Module.put_attribute(__MODULE__, :cauldron_points, &1))
    end
  end

  @doc "A thing placed in the layer."
  defmacro thing(kind, fields \\ []) do
    line = __CALLER__.line

    quote do
      @cauldron_layer Cauldron.Scene.__thing__(
                        @cauldron_layer,
                        unquote(kind),
                        unquote(fields),
                        {__ENV__.file, unquote(line)}
                      )
    end
  end

  @doc "A zone placed in the layer."
  defmacro zone(name, fields) do
    line = __CALLER__.line

    quote do
      @cauldron_layer Cauldron.Scene.__zone__(
                        @cauldron_layer,
                        unquote(name),
                        unquote(fields),
                        {__ENV__.file, unquote(line)}
                      )
    end
  end

  @doc "A region layer's regions."
  defmacro regions(opts) do
    line = __CALLER__.line

    quote do
      @cauldron_layer Cauldron.Scene.__regions__(
                        @cauldron_layer,
                        unquote(opts),
                        @cauldron_size,
                        {__ENV__.file, unquote(line)}
                      )
    end
  end

  @doc false
  def __layer__(nil), do: raise(ArgumentError, "no layer")

  def __layer__(layer),
    do: %{layer | things: Enum.reverse(layer.things), zones: Enum.reverse(layer.zones)}

  @doc """
  The rows of a tile or region map: one string a row, each without its trailing spaces,
  the blank lines after the last row left off. A blank row inside the map stays, as a row
  of no tiles.
  """
  @spec map_rows(String.t()) :: [String.t()]
  def map_rows(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim_trailing/1)
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == ""))
    |> Enum.reverse()
  end

  @doc false
  def __tiles__(nil, _tile_set, _opts, _size, at),
    do: Declare.fail!(at, "tiles go inside a layer")

  def __tiles__(layer, tile_set, opts, size, at) do
    Declare.check!(layer.tiles == nil, at, "a layer has one set of tiles")

    Declare.check!(
      Declare.is?(tile_set, :tiles),
      at,
      "#{inspect(tile_set)} is not a Cauldron.Tiles module"
    )

    legend = Keyword.get(opts, :legend) || Declare.fail!(at, "tiles need legend: [char: tile]")
    known = tile_set.__cauldron__(:tiles)
    for {_char, entry} <- legend, do: Cells.check!(entry, tile_set, known, at)

    cells = grid(Keyword.get(opts, :map, ""), legend, size, at)
    tiles = Cells.tiles(cells)

    Cells.placed(
      %{layer | tiles: %{set: tile_set, cells: tiles}},
      cells,
      tiles,
      tile_set,
      size,
      at
    )
  end

  @doc false
  def __regions__(nil, _opts, _size, at), do: Declare.fail!(at, "regions go inside a layer")

  def __regions__(layer, opts, size, at) do
    legend =
      Keyword.get(opts, :legend) || Declare.fail!(at, "regions need legend: [char: region]")

    %{layer | regions: grid(Keyword.get(opts, :map, ""), legend, size, at)}
  end

  @doc false
  def __thing__(nil, _kind, _fields, at), do: Declare.fail!(at, "things go inside a layer")

  def __thing__(layer, kind, fields, at) do
    Declare.check!(Declare.is?(kind, :kind), at, "#{inspect(kind)} is not a Cauldron.Kind")
    Declare.check!(Keyword.has_key?(fields, :at), at, "a thing needs at: {x, y}")
    check_fields!(kind, fields, at)
    %{layer | things: [%{kind: kind, fields: fields, line: elem(at, 1)} | layer.things]}
  end

  @doc false
  def __zone__(nil, _name, _fields, at), do: Declare.fail!(at, "zones go inside a layer")

  def __zone__(layer, name, fields, at) do
    box =
      Keyword.get(fields, :box) ||
        Declare.fail!(at, "a zone needs box: {left, top, right, bottom}")

    Declare.check!(
      match?({l, t, r, b} when r > l and b > t, box),
      at,
      "a zone's box is {left, top, right, bottom}"
    )

    {sound, fields} = Keyword.pop(fields, :ambience)
    {fade, fields} = Keyword.pop(fields, :fade, 2.0)
    Declare.check!(sound == nil or is_atom(sound), at, "a zone's ambience is a sound's name")
    Declare.check!(is_number(fade) and fade >= 0, at, "a zone's fade is tiles, 0 or more")
    fields = Keyword.delete(fields, :box)
    ambience = %{ambience: sound, fade: fade / 1}

    zone =
      if Declare.is?(name, :kind) do
        check_fields!(name, fields, at)
        Map.merge(%{kind: name, name: nil, box: box, fields: fields}, ambience)
      else
        Declare.check!(is_atom(name), at, "a zone is named by an atom or a kind")
        Declare.check!(fields == [], at, "a named zone takes box:, ambience: and fade:")
        Map.merge(%{kind: nil, name: name, box: box, fields: []}, ambience)
      end

    %{layer | zones: [zone | layer.zones]}
  end

  @doc false
  def __fields__!(kind, fields, at), do: check_fields!(kind, fields, at)

  defp check_fields!(kind, fields, at) do
    declared = kind.__cauldron__(:kind)
    properties = Enum.map(declared.properties, & &1.name)
    abilities = Enum.map(declared.abilities, fn {module, _} -> Cauldron.Ability.name(module) end)
    allowed = Cauldron.Thing.reserved() ++ properties ++ abilities

    for {field, _value} <- fields,
        do:
          Declare.check!(
            field in allowed,
            at,
            "#{inspect(kind)} has no property or ability #{inspect(field)}"
          )
  end

  defp cell(cells, legend, char, {x, y}, at) do
    case Map.fetch(legend, char) do
      {:ok, value} ->
        Map.put(cells, {x, y}, value)

      :error when char == " " ->
        cells

      :error ->
        Declare.fail!(at, "map character #{inspect(char)} at #{x},#{y} is not in the legend")
    end
  end

  defp grid(text, legend, size, at) do
    rows = map_rows(text)
    legend = Map.new(legend, fn {char, value} -> {Atom.to_string(char), value} end)
    {columns, count} = size || Declare.fail!(at, "a scene's size comes before its maps")

    Declare.check!(
      length(rows) <= count,
      at,
      "the map has #{length(rows)} rows; the scene is #{count} tall"
    )

    for {row, y} <- Enum.with_index(rows), reduce: %{} do
      cells ->
        chars = String.graphemes(row)

        Declare.check!(
          length(chars) <= columns,
          at,
          "map row #{y} is #{length(chars)} wide; the scene is #{columns}"
        )

        chars
        |> Enum.with_index()
        |> Enum.reduce(cells, fn {char, x}, cells -> cell(cells, legend, char, {x, y}, at) end)
    end
  end

  defp kept_clauses(module) do
    view = Module.get_attribute(module, :cauldron_view)

    views =
      Module.get_attribute(module, :cauldron_views) ||
        Enum.uniq([view, :top, :iso, :first_person])

    kept = for {key, attribute} <- @kept, do: {key, Module.get_attribute(module, attribute)}

    for {key, value} <- [{:views, views} | kept] do
      quote(do: def(__cauldron__(unquote(key)), do: unquote(Macro.escape(value))))
    end
  end
end
