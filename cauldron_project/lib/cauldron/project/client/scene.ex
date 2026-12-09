defmodule Cauldron.Project.Client.Scene do
  @moduledoc """
  A project's view (`Cauldron.Project.View`) as the scene a `Cauldron2D` client draws:
  the scene's tiles as cells, each thing as a mover showing its art picture with its
  origin on its place, particles as colored glyphs, the screen's items, the light, and
  every shape outlined when the look's `:shapes?` is on.

  The top-down view stands a mover's picture so its bottom sits on its tile; a thing
  is moved back by its origin so the origin lands where the thing is. The isometric
  and first-person views stand a figure at its place.

  A 3D scene, and a plane scene in its `:three_d` view, are drawn by
  `Cauldron.Project.Client.Scene3D`.

  The scene's `:heading`, where the first-person eye looks, is the player's own thing's
  heading; for a thing that walks by the player's eye (the view's `me.eye`) the scene
  gives none, and the client draws its own eye, as the player turns it.
  """

  alias Cauldron.Project.Assets
  alias Cauldron.Project.Client.Scene3D
  alias Cauldron.Project.Effects
  alias Cauldron.Project.Sectors
  alias Cauldron2D.{Atlas, Projection}

  @doc "The scene to draw for `view` in `look`."
  @spec build(map(), map()) :: Cauldron2D.Client.Game.scene()
  def build(%{scene: nil}, _look),
    do: %{focus: {0.0, 0.0}, bounds: {1, 1}, cell: fn _ -> :void end, movers: []}

  if Code.ensure_loaded?(Cauldron3D.WalkGrid) and Code.ensure_loaded?(Cauldron3D.Scene.Billboards) do
    def build(%{space: :three_d} = view, look), do: Scene3D.build(view, look)
    def build(view, %{projection: :three_d} = look), do: Scene3D.build(view, look)
  end

  def build(%{space: :sectors} = view, look) do
    heading = Map.get(look, :heading, 0.0)

    %{
      focus: view.focus,
      bounds: :unbounded,
      cell: fn _position -> :void end,
      movers: [],
      screen: view.screen,
      heading: heading,
      picture: fn size, _aspect -> Sectors.picture(view, size, heading) end
    }
  end

  def build(view, look) do
    project = view.project
    scene = view.scene
    atlas = Atlas.fetch(Assets.install(project))
    projection = Map.get(look, :projection, :top)
    {dx, dy} = view.shake
    {fx, fy} = view.focus

    %{
      focus: {fx + dx, fy + dy},
      bounds: view.size || :unbounded,
      cell: fn position -> Assets.cell(project, scene, position) end,
      movers: Enum.map(view.things, &mover(&1, atlas, projection)),
      labels: Enum.map(view.particles, &{&1.glyph, &1.at, &1.color}),
      screen: view.screen,
      subject: view.me && view.me.thing,
      heading: heading(view),
      outlines: if(Map.get(look, :shapes?, false), do: view.shapes, else: [])
    }
    |> Map.reject(fn {_key, value} -> value == nil end)
    |> lit(view)
  end

  defp mover(thing, atlas, projection) do
    key = Cauldron2D.Art.key(thing.art, thing.picture)
    {art, at} = {key, placed(thing, atlas, key, projection)}

    opts =
      if thing.tint,
        do: %{reveal: thing.player != nil, tint: thing.tint},
        else: %{reveal: thing.player != nil}

    {art, at, thing.heading, opts}
  end

  defp placed(thing, atlas, key, :top) do
    tile = atlas.tile
    {width, height} = Atlas.entry(atlas, key).size
    {ox, oy} = thing.origin
    {x, y} = thing.at
    {x - (ox + (tile - width) / 2) / tile, y - (oy + tile - height) / tile}
  end

  defp placed(thing, _atlas, _key, _projection), do: thing.at

  defp heading(%{me: %{eye: true}}), do: nil

  defp heading(%{me: %{thing: id}, things: things}) when id != nil do
    case Enum.find(things, &(&1.id == id)) do
      nil -> nil
      thing -> thing.heading
    end
  end

  defp heading(_view), do: nil

  defp lit(scene, %{lighting: nil, ambient: nil}), do: scene

  defp lit(scene, view) do
    opts = view.lighting || []

    ambient =
      view.ambient || Effects.color(Keyword.get(opts, :ambient)) ||
        {255, 255, 255}

    live =
      for light <- view.lights,
          do:
            Projection.Light.new(
              at: light.at,
              reach: light.reach,
              color: light.color,
              height: light.height
            )

    opts = opts |> Keyword.put(:ambient, ambient) |> Keyword.put(:live, live)
    Map.put(scene, :lighting, Projection.Lighting.new(opts))
  end
end
