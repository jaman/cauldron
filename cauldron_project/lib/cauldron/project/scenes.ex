defmodule Cauldron.Project.Scenes do
  @moduledoc """
  The scene a world is in: entering one, and what rules read from it — its points,
  zones, paths and tiles.

      world = Cauldron.Project.Scenes.enter(world, Emberwick.Square, [])
      Cauldron.Project.Scenes.point(world, :start)
  """

  alias Cauldron.Project.{Music, Sequences, Things, World}

  @doc """
  `world` in `scene`: the old scene's things gone but for those whose kind persists,
  the new scene's things and zones made in its layers' order, one thing of each
  `per_player` kind made for each player who has none, the scene's mood and sequence
  started, and `scene_starts` due at the start of the next tick. Option `:at` names
  the point where things that came along arrive.
  """
  @spec enter(World.t(), module(), keyword()) :: World.t()
  def enter(%World{} = world, scene, opts) do
    kept =
      world
      |> World.things()
      |> Enum.filter(&(&1.kind != nil and &1.kind.__cauldron__(:kind).persist))

    arrive = Keyword.get(opts, :at)

    world = %{
      world
      | scene: scene,
        things: Map.new(kept, &{&1.id, place(&1, scene, arrive)}),
        touching: MapSet.new(),
        sequences: [],
        motions: [],
        schedule: %{world.schedule | every: %{}, becomes: %{}, later: []},
        starting: true,
        outcome: nil,
        talk: nil,
        camera: %{shake: nil},
        physics: nil
    }

    world =
      scene.__cauldron__(:layers)
      |> Enum.reduce(world, fn layer, world ->
        world = Enum.reduce(layer.things, world, &placed(&2, &1, layer.name))
        Enum.reduce(layer.zones, world, &zone(&2, &1, layer.name))
      end)

    world = Enum.reduce(World.players(world), world, &Things.for_player(&2, &1))

    world =
      if mood = scene.__cauldron__(:mood), do: Music.set_mood(world, mood, now: true), else: world

    world = World.event(world, Cauldron.Audio.ambience(ambience(scene)))

    case scene.__cauldron__(:sequence) do
      nil -> world
      sequence -> Sequences.start(world, sequence, nil)
    end
  end

  @doc """
  The ambience zones of `scene`, as `Cauldron.Audio.ambience/1` takes them: each zone with
  an `ambience:` sound, keyed by its name (or its kind and box).
  """
  @spec ambience(module() | nil) :: [map()]
  def ambience(nil), do: []

  def ambience(scene) do
    for layer <- scene.__cauldron__(:layers),
        zone <- layer.zones,
        zone.ambience != nil,
        do: %{
          key: zone.name || {zone.kind, zone.box},
          sound: zone.ambience,
          box: zone.box,
          fade: zone.fade
        }
  end

  @doc "The point `at` names, `{x, y}` in tiles: a scene point or zone by name (a zone's middle), a thing's place, or a point."
  @spec point(World.t(), atom() | map() | {number(), number()}) :: {number(), number()}
  def point(_world, {x, y}), do: {x, y}
  def point(_world, %{at: at}), do: at

  def point(world, name) when is_atom(name) do
    case Map.fetch(world.scene.__cauldron__(:points), name) do
      {:ok, at} ->
        at

      :error ->
        {left, top, right, bottom} = zone_box(world, name)
        {(left + right) / 2, (top + bottom) / 2}
    end
  end

  @doc "The area `{left, top, right, bottom}` in tiles of a zone given by name or as a zone thing."
  @spec zone_box(World.t(), atom() | map()) :: {number(), number(), number(), number()}
  def zone_box(_world, %{box: box}) when box != nil, do: box

  def zone_box(world, name) when is_atom(name) do
    world.scene.__cauldron__(:layers)
    |> Enum.flat_map(& &1.zones)
    |> Enum.find_value(fn zone -> if zone.name == name, do: zone.box end)
    |> Kernel.||(raise ArgumentError, "#{inspect(world.scene)} has no zone #{inspect(name)}")
  end

  @doc "The scene's path `name`, a list of points."
  @spec path(World.t(), atom()) :: [{number(), number()}]
  def path(world, name), do: Map.fetch!(world.scene.__cauldron__(:paths), name)

  @doc "The names of the tiles at the tile under `{x, y}`, layer by layer."
  @spec tiles_at(World.t(), {number(), number()}) :: [atom()]
  def tiles_at(world, {x, y}) do
    position = {floor(x), floor(y)}

    for %{tiles: %{cells: cells}} <- world.scene.__cauldron__(:layers),
        name = Map.get(cells, position),
        name != nil,
        do: name
  end

  @doc "The tile data `field` of the topmost tile under `{x, y}` that gives it, or `nil`."
  @spec tile_data(World.t(), {number(), number()}, atom()) :: term()
  def tile_data(world, {x, y}, field) do
    position = {floor(x), floor(y)}

    world.scene.__cauldron__(:layers)
    |> Enum.reverse()
    |> Enum.find_value(fn
      %{tiles: %{set: set, cells: cells}} ->
        with name when name != nil <- Map.get(cells, position),
             do: set.__cauldron__(:tiles) |> Map.fetch!(name) |> Map.get(:data) |> Map.get(field)

      _layer ->
        nil
    end)
  end

  @doc "The region under `{x, y}` in the scene's region layers, or `nil`."
  @spec region(World.t(), {number(), number()}) :: atom() | nil
  def region(world, {x, y}) do
    position = {floor(x), floor(y)}

    Enum.find_value(world.scene.__cauldron__(:layers), fn
      %{regions: regions} when regions != nil -> Map.get(regions, position)
      _layer -> nil
    end)
  end

  @doc """
  How the tiles at `{tx, ty}` block what moves, every layer's together, as
  `Cauldron2D.Shape.Move` takes a tile. Past the edges of a scene whose `edges` are
  `:solid` (the default), every tile blocks.
  """
  @spec tile_rule(module(), {integer(), integer()}) :: Cauldron2D.Shape.Move.tile_rule()
  def tile_rule(scene, {x, y} = position) do
    case {scene.__cauldron__(:edges), scene.__cauldron__(:size)} do
      {:solid, {columns, rows}} when x < 0 or y < 0 or x >= columns or y >= rows ->
        %{sides: [:top, :bottom, :left, :right], shapes: []}

      _inside ->
        layer_rule(scene, position)
    end
  end

  defp layer_rule(scene, position) do
    rules =
      for %{tiles: %{set: set, cells: cells}} <- scene.__cauldron__(:layers),
          name = Map.get(cells, position),
          name != nil,
          rule = Cauldron.Tiles.rule(set, name),
          rule != nil,
          do: rule

    case rules do
      [] ->
        nil

      found ->
        %{
          sides: found |> Enum.flat_map(& &1.sides) |> Enum.uniq(),
          shapes: Enum.flat_map(found, & &1.shapes)
        }
    end
  end

  defp place(thing, _scene, nil), do: thing

  defp place(thing, scene, name),
    do: %{thing | at: Map.get(scene.__cauldron__(:points), name, thing.at)}

  defp placed(world, %{kind: kind, fields: fields}, layer) do
    if kind.__cauldron__(:kind).per_player do
      world
    else
      {_thing, world} =
        Things.make(world, kind, fields |> Map.new() |> Map.put_new(:layer, layer))

      world
    end
  end

  defp zone(world, %{kind: nil}, _layer), do: world

  defp zone(world, %{kind: kind, box: {left, top, right, bottom} = box, fields: fields}, layer) do
    fields =
      fields
      |> Map.new()
      |> Map.merge(%{layer: layer, box: box, at: {(left + right) / 2, (top + bottom) / 2}})

    {_thing, world} = Things.make(world, kind, fields)
    world
  end
end
