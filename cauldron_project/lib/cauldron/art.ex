defmodule Cauldron.Art do
  @moduledoc """
  A project's art: the pictures under `priv/`, and for every frame of every animation
  its duration, origin, named points, collision shapes and flags.

      defmodule Emberwick.Art do
        use Cauldron.Art, dir: "priv/art", tile: 32

        art :keeper, picture: [front: "keeper_front.pic", back: "keeper_back.pic", side: "keeper_side.pic"],
                     glyph: "@", color: "#e0a95a" do
          animation :stand do
            frame 0, origin: {16, 28}, shapes: [solid: polygon([{9, 14}, {23, 14}, {26, 30}, {6, 30}])]
          end

          animation :walk, rate: 8 do
            frame 1, origin: {16, 28}, shapes: [solid: polygon([{9, 14}, {23, 14}, {26, 30}, {6, 30}])]
            frame 2, shapes: :same
          end
        end

        art :cobble, picture: "cobble.pic", glyph: ".", color: "#8a8478"
      end

  ## `use Cauldron.Art`

    * `:dir` — where the pictures are, under the project's `priv/`. Required
    * `:tile` — how many of the art's pixels make a tile of the world. Default `32`

  ## `art name, options`

    * `:picture` — a `.pic` or `.png` file in `:dir`, or a keyword list of poses to
      files (`front`, `back`, `side`, and the rest of `Cauldron2D.Atlas.Facing`'s), every
      pose with the same frames. A `.pic` holds its frames one after another
    * `:glyph` — what a terminal drawing glyphs shows, one or two characters
    * `:color` — the glyph's color, `"#rrggbb"`
    * `:height`, `:stand` — how many stories the art stands and how tall it is drawn as a
      billboard, as `Cauldron2D.Atlas.put/4` takes them
    * `:faces` — a keyword list of faces (`top`, `side`, `north`, …) to files

  An art without a block has one animation, `:still`, showing frame 0.

  ## `animation name, options`

    * `:rate` — frames a second, for frames that give no `:ms`. Default `8`
    * `:loop` — whether it starts again at its end. Default `true`
    * `:ping_pong` — forward and then back. Default `false`
    * `:still` — frames to choose from rather than to play: a thing showing it stays on
      the frame `show_frame` gives it. Default `false`

  ## `frame index, options`

  `index` is the frame of the picture shown.

    * `:ms` — how long it shows
    * `:origin` — the point of the picture, in its pixels, that lands on the thing's
      place. Default: the previous frame's in the animation, or `{0, 0}`
    * `:shapes` — a keyword list of shapes, or `:same` for the previous frame's. A key
      `:solid` or `:sensor` is an unnamed shape of that role; any other key names a
      shape given by `solid/2` or `sensor/2`
    * `:points` — named points in the picture's pixels
    * `:flags` — atoms marking the frame

  Shapes are measured in the picture's pixels: `box/1`, `circle/2`, `capsule/3`,
  `polygon/1`, and `mask/0`, the frame's solid pixels.
  """

  alias Cauldron.Project.Declare
  alias Cauldron2D.Shape

  @roles [:solid, :sensor]
  @default_rate 8

  @type spec :: map()

  defmacro __using__(opts) do
    dir = Keyword.get(opts, :dir) || Declare.fail!(__CALLER__, "use Cauldron.Art needs dir:")
    tile = Keyword.get(opts, :tile, 32)

    Declare.check!(
      is_binary(dir) and String.starts_with?(dir, "priv/"),
      __CALLER__,
      "an art directory lies under priv/, got: #{inspect(dir)}"
    )

    quote do
      import Cauldron.Art,
        only: [
          art: 1,
          art: 2,
          art: 3,
          animation: 2,
          animation: 3,
          frame: 1,
          frame: 2,
          box: 1,
          circle: 2,
          capsule: 3,
          polygon: 1,
          mask: 0,
          solid: 1,
          solid: 2,
          sensor: 1,
          sensor: 2
        ]

      Module.register_attribute(__MODULE__, :cauldron_arts, accumulate: true)
      @cauldron_dir unquote(dir)
      @cauldron_tile unquote(tile)
      @cauldron_app Mix.Project.config()[:app]
      @before_compile Cauldron.Art
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __cauldron__(:role), do: :art
      def __cauldron__(:arts), do: Enum.reverse(@cauldron_arts)
      def __cauldron__(:dir), do: @cauldron_dir
      def __cauldron__(:tile), do: @cauldron_tile
      def __cauldron__(:app), do: @cauldron_app
    end
  end

  @doc "Declares an art with one animation, `:still`, showing frame 0."
  defmacro art(name, opts \\ []), do: art_ast(name, opts, nil, __CALLER__)

  @doc "Declares an art whose animations are in the block."
  defmacro art(name, opts, do: block), do: art_ast(name, opts, block, __CALLER__)

  @doc "Declares an animation of the art around it."
  defmacro animation(name, opts \\ [], do: block) do
    line = __CALLER__.line

    quote do
      Module.put_attribute(__MODULE__, :cauldron_frames, [])
      unquote(block)

      Cauldron.Art.__animation__(
        __MODULE__,
        unquote(name),
        unquote(opts),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "Declares a frame of the animation around it."
  defmacro frame(index, opts \\ []) do
    line = __CALLER__.line

    quote do
      Cauldron.Art.__frame__(
        __MODULE__,
        unquote(index),
        unquote(opts),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "A box `{left, top, right, bottom}` in the picture's pixels."
  @spec box({number(), number(), number(), number()}) :: Shape.form()
  def box(edges), do: Shape.box(edges)

  @doc "A circle around `center` in the picture's pixels."
  @spec circle({number(), number()}, number()) :: Shape.form()
  def circle(center, radius), do: Shape.circle(center, radius)

  @doc "A capsule: every point within `radius` of the segment from `from` to `to`."
  @spec capsule({number(), number()}, {number(), number()}, number()) :: Shape.form()
  def capsule(from, to, radius), do: Shape.capsule(from, to, radius)

  @doc "A polygon through `points` in the picture's pixels; its edges may not cross."
  @spec polygon([{number(), number()}]) :: Shape.form()
  def polygon(points), do: Shape.polygon(points)

  @doc "The frame's solid pixels, read from its picture when the art is installed."
  @spec mask() :: :mask
  def mask, do: :mask

  @doc "A solid shape: it blocks moving things on layers that meet its own. Options `:layers` and `:one_way`."
  @spec solid(Shape.form() | :mask, keyword()) :: map()
  def solid(form, opts \\ []), do: shape(:solid, form, opts)

  @doc "A sensor shape: it reports touches and blocks nothing. Option `:layers`."
  @spec sensor(Shape.form() | :mask, keyword()) :: map()
  def sensor(form, opts \\ []), do: shape(:sensor, form, opts)

  @doc """
  The arts of an art module as `Cauldron2D.Art` values, their pictures read and their
  masks made: what `Cauldron.Project.Assets` installs.
  """
  @spec load(module()) :: [Cauldron2D.Art.t()]
  def load(module) do
    dir = runtime_dir(module)
    Enum.map(module.__cauldron__(:arts), &loaded(&1, dir))
  end

  @doc "Where an art module's pictures are when the project runs."
  @spec runtime_dir(module()) :: Path.t()
  def runtime_dir(module) do
    "priv/" <> under = module.__cauldron__(:dir)
    Path.join(:code.priv_dir(module.__cauldron__(:app)), under)
  end

  @doc false
  def __art__(module, name, opts, at) do
    Declare.check!(is_atom(name), at, "an art is named by an atom, got: #{inspect(name)}")

    picture =
      Keyword.get(opts, :picture) || Declare.fail!(at, "art #{inspect(name)} needs picture:")

    count = picture_frames!(module, picture, at)

    declared =
      case Module.get_attribute(module, :cauldron_animations) do
        [] ->
          [
            still: %{
              frames: [
                %{picture: 0, ms: 1000, origin: {0, 0}, points: %{}, shapes: [], flags: []}
              ],
              loop: true,
              ping_pong: false
            }
          ]

        found ->
          Enum.reverse(found)
      end

    animations = Map.new(declared)

    for {animation, %{frames: frames}} <- animations, %{picture: index} <- frames do
      Declare.check!(
        index < count,
        at,
        "art #{inspect(name)} animation #{inspect(animation)} shows frame #{index}, but its picture has #{count}"
      )
    end

    Module.put_attribute(module, :cauldron_animations, [])

    Module.put_attribute(module, :cauldron_arts, %{
      name: name,
      picture: picture,
      glyph: glyph(Keyword.get(opts, :glyph, String.slice(Atom.to_string(name), 0, 2))),
      color: color(Keyword.get(opts, :color, "#ff00ff"), at),
      height: Keyword.get(opts, :height, 0),
      stand: Keyword.get(opts, :stand),
      faces: Keyword.get(opts, :faces, []),
      animations: animations,
      first: declared |> hd() |> elem(0),
      frames: count
    })
  end

  @doc false
  def __animation__(module, name, opts, at) do
    Declare.check!(is_atom(name), at, "an animation is named by an atom, got: #{inspect(name)}")
    frames = module |> Module.get_attribute(:cauldron_frames) |> Enum.reverse()
    Declare.check!(frames != [], at, "animation #{inspect(name)} has no frames")
    rate = Keyword.get(opts, :rate, @default_rate)

    frames =
      Enum.map(frames, fn frame -> Map.put_new_lazy(frame, :ms, fn -> round(1000 / rate) end) end)

    animation = %{
      frames: frames,
      loop: Keyword.get(opts, :loop, true),
      ping_pong: Keyword.get(opts, :ping_pong, false),
      still: Keyword.get(opts, :still, false)
    }

    existing = Module.get_attribute(module, :cauldron_animations) || []

    Declare.check!(
      not List.keymember?(existing, name, 0),
      at,
      "animation #{inspect(name)} is declared twice"
    )

    Module.put_attribute(module, :cauldron_animations, [{name, animation} | existing])
    Module.put_attribute(module, :cauldron_frames, [])
  end

  @doc false
  def __frame__(module, index, opts, at) do
    Declare.check!(
      is_integer(index) and index >= 0,
      at,
      "a frame is a picture frame number from 0, got: #{inspect(index)}"
    )

    previous = module |> Module.get_attribute(:cauldron_frames) |> List.first()

    shapes =
      case Keyword.get(opts, :shapes, []) do
        :same when previous == nil ->
          Declare.fail!(at, "shapes: :same on an animation's first frame")

        :same ->
          previous.shapes

        list ->
          shapes(list, at)
      end

    frame =
      %{
        picture: index,
        origin: Keyword.get(opts, :origin, if(previous, do: previous.origin, else: {0, 0})),
        points: Map.new(Keyword.get(opts, :points, [])),
        shapes: shapes,
        flags: Keyword.get(opts, :flags, [])
      }
      |> then(&if(ms = Keyword.get(opts, :ms), do: Map.put(&1, :ms, ms), else: &1))

    Module.put_attribute(module, :cauldron_frames, [
      frame | Module.get_attribute(module, :cauldron_frames)
    ])
  end

  defp art_ast(name, opts, block, caller) do
    line = caller.line

    quote do
      Module.put_attribute(__MODULE__, :cauldron_animations, [])
      Module.put_attribute(__MODULE__, :cauldron_frames, [])
      unquote(block)

      Cauldron.Art.__art__(
        __MODULE__,
        unquote(name),
        unquote(opts),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  defp shape(role, form, opts),
    do: %{
      role: role,
      form: form,
      name: nil,
      layers: Keyword.get(opts, :layers),
      one_way: Keyword.get(opts, :one_way)
    }

  defp shapes(list, at) when is_list(list) do
    Enum.map(list, fn
      {role, form} when role in @roles ->
        shape(role, form, [])

      {name, %{role: _} = shape} when is_atom(name) ->
        %{shape | name: name}

      other ->
        Declare.fail!(
          at,
          "a shape is solid: form, sensor: form or name: solid(form), got: #{inspect(other)}"
        )
    end)
  end

  defp shapes(other, at),
    do: Declare.fail!(at, "shapes: is a keyword list or :same, got: #{inspect(other)}")

  defp picture_frames!(module, files, at) when is_list(files) do
    counts = Enum.map(files, fn {_pose, file} -> picture_frames!(module, file, at) end)

    Declare.check!(
      Enum.uniq(counts) |> length() == 1,
      at,
      "every pose of an art has the same frames"
    )

    hd(counts)
  end

  defp picture_frames!(module, file, at) do
    path = Path.join([File.cwd!(), Module.get_attribute(module, :cauldron_dir), file])
    Declare.check!(File.exists?(path), at, "no picture #{path}")
    Module.put_attribute(module, :external_resource, path)

    case Path.extname(file) do
      ".pic" -> path |> File.read!() |> Linocut.Pic.read() |> pic_count(at, path)
      ".png" -> 1
      other -> Declare.fail!(at, "a picture is a .pic or .png, got #{other}")
    end
  end

  defp pic_count({:ok, %{frames: frames}}, _at, _path), do: length(frames)

  defp pic_count({:error, reason}, at, path),
    do: Declare.fail!(at, "#{path} does not read: #{inspect(reason)}")

  defp glyph(text) do
    case String.length(text) do
      1 -> text <> " "
      _ -> String.slice(text, 0, 2)
    end
  end

  defp color("#" <> hex, at) do
    case Base.decode16(hex, case: :mixed) do
      {:ok, <<r, g, b>>} -> {r, g, b}
      _other -> Declare.fail!(at, "a color is \"#rrggbb\", got: #{inspect("#" <> hex)}")
    end
  end

  defp color({_r, _g, _b} = rgb, _at), do: rgb
  defp color(other, at), do: Declare.fail!(at, "a color is \"#rrggbb\", got: #{inspect(other)}")

  defp loaded(spec, dir) do
    pictures = Cauldron2D.Art.read!(dir, spec.picture)
    masks = masks(pictures)

    animations =
      Map.new(spec.animations, fn {name, animation} ->
        {name, %{animation | frames: Enum.map(animation.frames, &with_masks(&1, masks))}}
      end)

    Cauldron2D.Art.new(spec.name, pictures,
      glyph: spec.glyph,
      color: spec.color,
      animations: animations,
      height: spec.height,
      stand: spec.stand,
      faces:
        Map.new(spec.faces, fn {face, file} -> {face, hd(Cauldron2D.Art.read!(dir, file))} end)
    )
  end

  defp masks(pictures) when is_list(pictures),
    do: pictures |> Enum.map(&Cauldron2D.Mask.from_raster/1) |> List.to_tuple()

  defp masks(poses), do: poses |> Map.get(:front, poses |> Map.values() |> hd()) |> masks()

  defp with_masks(frame, masks) do
    %{frame | shapes: Enum.map(frame.shapes, &mask_form(&1, elem(masks, frame.picture)))}
  end

  defp mask_form(%{form: :mask} = shape, mask), do: %{shape | form: {:mask, mask}}
  defp mask_form(shape, _mask), do: shape
end
