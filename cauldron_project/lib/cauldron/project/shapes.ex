defmodule Cauldron.Project.Shapes do
  @moduledoc """
  A thing's shapes as they stand in the world: its look's current frame placed at the
  thing, turned, scaled and mirrored with it, or a zone's box. Collision is worked out
  in the art's pixels, a tile being `Cauldron.Project.Assets.tile/1` of them; shapes
  are given in those pixels.

      Cauldron.Project.Shapes.placed(world, keeper)
      #=> [%{name: nil, role: :solid, layers: [:keeper], one_way: nil, shape: %Cauldron2D.Shape{}}]
  """

  alias Cauldron.Project.{Assets, World}
  alias Cauldron2D.{Overlap, Shape}

  @type placed :: %{
          name: atom() | nil,
          role: :solid | :sensor,
          layers: [atom()],
          one_way: atom() | nil,
          shape: Shape.t()
        }

  @doc "The frame of its look `thing` shows, or `nil` for a thing with no look."
  @spec frame(World.t(), map()) :: map() | nil
  def frame(_world, %{kind: nil}), do: nil

  def frame(world, thing) do
    case look_art(world, thing) do
      nil -> nil
      art -> art |> animation(thing) |> frame_of(thing)
    end
  end

  @doc "The art `thing` is drawn with, or `nil`."
  @spec look_art(World.t(), map()) :: Cauldron2D.Art.t() | nil
  def look_art(_world, %{kind: nil}), do: nil

  def look_art(world, thing) do
    case thing.kind.__cauldron__(:kind).look.art do
      nil -> nil
      name -> Assets.art(world.project, name)
    end
  end

  @doc "`thing`'s shapes placed in the world's pixels."
  @spec placed(World.t(), map()) :: [placed()]
  def placed(world, %{box: {left, top, right, bottom}} = thing) do
    tile = Assets.tile(world.project)
    form = Shape.box({left * tile, top * tile, right * tile, bottom * tile})

    [
      %{
        name: nil,
        role: :sensor,
        layers: layers(thing),
        one_way: nil,
        shape: Shape.new(form, {0, 0})
      }
    ]
  end

  def placed(world, thing) do
    case frame(world, thing) do
      nil -> []
      frame -> place(frame, thing, Assets.tile(world.project), layers(thing))
    end
  end

  @doc "The solid ones among `thing`'s placed shapes."
  @spec solids(World.t(), map()) :: [placed()]
  def solids(world, thing), do: world |> placed(thing) |> Enum.filter(&(&1.role == :solid))

  @doc "The collision layers of `thing`'s kind, `[]` for none."
  @spec layers(map()) :: [atom()]
  def layers(%{kind: nil}), do: []
  def layers(%{kind: kind}), do: kind.__cauldron__(:kind).layers

  @doc "Whether shapes on `a` and `b` layers meet in `world`'s project; with no layers declared, everything meets."
  @spec meet?(World.t(), [atom()], [atom()]) :: boolean()
  def meet?(world, a, b) do
    declared = world.project.__cauldron__(:project)

    cond do
      declared.layers == [] -> true
      a == [] or b == [] -> true
      true -> Enum.any?(a, fn la -> Enum.any?(b, &MapSet.member?(declared.meets, {la, &1})) end)
    end
  end

  @doc """
  Whether `a` and `b` share any area: each a thing, `{:shape, id, name}` (a named
  shape, as `keeper.light` reads), or a kind or family module meaning any of its live
  things. Option `:shape`, a name `b`'s shapes must have.
  """
  @spec touching?(World.t(), term(), term(), keyword()) :: boolean()
  def touching?(world, a, b, opts) do
    first = shapes_of(world, a, nil)
    second = shapes_of(world, b, Keyword.get(opts, :shape))

    Enum.any?(first, fn {id, s1} ->
      Enum.any?(second, fn {other, s2} -> id != other and Overlap.shapes?(s1, s2) end)
    end)
  end

  @doc "Whether the world point `{x, y}` in tiles lies in one of `thing`'s shapes."
  @spec contains?(World.t(), map(), {number(), number()}) :: boolean()
  def contains?(world, thing, {x, y}) do
    tile = Assets.tile(world.project)
    world |> placed(thing) |> Enum.any?(&Shape.contains?(&1.shape, {x * tile, y * tile}))
  end

  @doc "The flags of the frame `thing` shows."
  @spec flags(World.t(), map()) :: [atom()]
  def flags(world, thing) do
    case frame(world, thing) do
      nil -> []
      frame -> Map.get(frame, :flags, [])
    end
  end

  @doc "Where `thing`'s art point `name` lies in the world, in tiles; its place when the frame has none."
  @spec point(World.t(), map(), atom()) :: {float(), float()}
  def point(world, thing, name) do
    tile = Assets.tile(world.project)

    case frame(world, thing) do
      %{points: %{^name => local}} = frame ->
        shape = Shape.new({:rectangle, 1, 1}, px(thing.at, tile), transform(frame, thing))
        {x, y} = Shape.to_world(shape, local)
        {x / tile, y / tile}

      _none ->
        thing.at
    end
  end

  @doc "The named shape references a thing carries for its look's named shapes, `%{light: {:shape, id, :light}}`."
  @spec named(World.t(), map()) :: %{atom() => {:shape, pos_integer(), atom()}}
  def named(world, thing) do
    case look_art(world, thing) do
      nil ->
        %{}

      art ->
        for {_name, animation} <- art.animations,
            frame <- animation.frames,
            %{name: name} when name != nil <- frame.shapes,
            into: %{},
            do: {name, {:shape, thing.id, name}}
    end
  end

  defp shapes_of(world, {:shape, id, name}, _only) do
    case World.thing(world, id) do
      nil -> []
      thing -> for %{name: ^name, shape: shape} <- placed(world, thing), do: {id, shape}
    end
  end

  defp shapes_of(world, %{id: id} = thing, only) do
    current = World.reread(world, thing)

    for placed <- placed(world, current),
        only == nil or placed.name == only,
        do: {id, placed.shape}
  end

  defp shapes_of(world, kind, only) when is_atom(kind),
    do: world |> World.of_kind(kind) |> Enum.flat_map(&shapes_of(world, &1, only))

  defp place(frame, thing, tile, kind_layers) do
    opts = transform(frame, thing)
    at = px(thing.at, tile)

    for shape <- Map.get(frame, :shapes, []) do
      %{
        name: Map.get(shape, :name),
        role: shape.role,
        layers: Map.get(shape, :layers) || kind_layers,
        one_way: Map.get(shape, :one_way),
        shape: Shape.new(shape.form, at, opts)
      }
    end
  end

  defp transform(frame, thing) do
    {sx, sy} = thing.scale
    mirror = if thing.mirror, do: -1, else: 1
    [origin: Map.get(frame, :origin, {0, 0}), scale: {sx * mirror, sy}, angle: thing.angle]
  end

  defp px({x, y}, tile), do: {x * tile, y * tile}

  defp animation(art, thing),
    do: Map.get(art.animations, thing.animation) || art.animations |> Map.values() |> hd()

  defp frame_of(animation, thing) do
    frames = played(animation)
    Enum.at(frames, rem(thing.frame, length(frames)))
  end

  defp played(%{frames: frames} = animation) do
    if Map.get(animation, :ping_pong, false) and length(frames) > 2,
      do: frames ++ (frames |> Enum.drop(1) |> Enum.drop(-1) |> Enum.reverse()),
      else: frames
  end
end
