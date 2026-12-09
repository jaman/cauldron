defmodule Cauldron2D.Art do
  @moduledoc """
  An art with animations: its pictures, and for every frame of every animation how long
  it shows, its origin, named points, collision shapes and flags. `put/2` adds it to a
  `Cauldron2D.Atlas`, one entry per picture, so a mover names the frame it shows.

      keeper =
        Cauldron2D.Art.new(:keeper, Cauldron2D.Art.read!("priv/art", "keeper.pic"),
          glyph: "@ ",
          color: {224, 169, 90},
          animations: %{
            walk: %{
              frames: [
                %{picture: 0, ms: 125, origin: {16, 28}, shapes: [%{role: :solid, form: body}]},
                %{picture: 1, ms: 125, origin: {16, 28}, shapes: [%{role: :solid, form: body}]}
              ]
            }
          }
        )

      atlas = Cauldron2D.Art.atlas(:emberwick, [keeper], tile: 32)
      {position, frame} = Cauldron2D.Art.frame_at(keeper.animations.walk, 300)
      {:keeper, frame.picture}

  ## Pictures

  `pictures` is a list of rasters, frame by frame, or a map of poses to such lists for an
  art that faces the camera several ways (`:front`, `:back`, `:side` and the rest of
  `Cauldron2D.Atlas.Facing`'s poses), every pose with the same frames. The atlas entry
  `{name, index}` is picture `index`, posed.

  ## Animations

  An animation is `%{frames: [frame], loop: boolean, ping_pong: boolean}`; `loop`
  defaults to `true` and `ping_pong` to `false`. A ping-pong animation plays its frames
  forward and then back, without repeating the end frames. A frame is a map:

    * `:picture` — the index of the picture it shows
    * `:ms` — how long it shows, in milliseconds
    * `:origin` — the point of the picture, in its pixels, that lands on the thing's
      place. Default `{0, 0}`
    * `:points` — named points in the picture's pixels, `%{muzzle: {30, 12}}`. Default `%{}`
    * `:shapes` — `[%{form, role, name, layers, one_way}]`: a `Cauldron2D.Shape` form in
      the picture's pixels, `:solid` or `:sensor`, an optional name, the collision
      layers it is on (`nil` for its thing's) and an optional one-way side
      (`Cauldron2D.Shape.Move`). Default `[]`
    * `:flags` — atoms marking the frame. Default `[]`
  """

  alias Cauldron2D.{Atlas, Picture, Raster, Shape}

  @enforce_keys [:name, :pictures]
  defstruct [
    :name,
    :pictures,
    glyph: "??",
    color: {255, 0, 255},
    animations: %{},
    height: 0,
    faces: %{},
    stand: nil
  ]

  @type side :: :top | :bottom | :left | :right
  @type shape :: %{
          required(:form) => Shape.form(),
          required(:role) => :solid | :sensor,
          optional(:name) => atom() | nil,
          optional(:layers) => [atom()] | nil,
          optional(:one_way) => side() | nil
        }
  @type frame :: %{
          required(:picture) => non_neg_integer(),
          required(:ms) => pos_integer(),
          optional(:origin) => {number(), number()},
          optional(:points) => %{atom() => {number(), number()}},
          optional(:shapes) => [shape()],
          optional(:flags) => [atom()]
        }
  @type animation :: %{
          required(:frames) => [frame(), ...],
          optional(:loop) => boolean(),
          optional(:ping_pong) => boolean()
        }
  @type pictures :: [Raster.t()] | %{atom() => [Raster.t()]}
  @type t :: %__MODULE__{
          name: atom(),
          pictures: pictures(),
          glyph: String.t(),
          color: Atlas.rgb(),
          animations: %{atom() => animation()},
          height: non_neg_integer(),
          faces: %{Atlas.face() => Raster.t()},
          stand: number() | nil
        }

  @doc """
  An art named `name` of `pictures`. Options: `:glyph` (two columns, as the atlas
  takes it), `:color`, `:animations`, and `:height`, `:faces` and `:stand` as
  `Cauldron2D.Atlas.put/4` takes them.
  """
  @spec new(atom(), pictures(), keyword()) :: t()
  def new(name, pictures, opts \\ []) when is_atom(name) do
    struct!(
      __MODULE__,
      [name: name, pictures: pictures] ++
        Keyword.take(opts, [:glyph, :color, :animations, :height, :faces, :stand])
    )
  end

  @doc """
  The pictures in `dir` named by `files`: a file, frame by frame (a `.pic`'s frames, or
  a `.png` as one frame), or a keyword list of poses to files. Raises `File.Error` or
  `ArgumentError` for a file that will not read.
  """
  @spec read!(Path.t(), Path.t() | keyword(Path.t())) :: pictures()
  def read!(dir, files) when is_list(files),
    do: Map.new(files, fn {pose, file} -> {pose, read!(dir, file)} end)

  def read!(dir, file) do
    path = Path.join(dir, file)

    case Path.extname(file) do
      ".pic" -> pic_frames!(path)
      ".png" -> [png!(path)]
      other -> raise ArgumentError, "an art picture is a .pic or .png, got #{other}: #{path}"
    end
  end

  @doc "How many pictures the art has."
  @spec picture_count(t()) :: non_neg_integer()
  def picture_count(%__MODULE__{pictures: pictures}) when is_list(pictures), do: length(pictures)

  def picture_count(%__MODULE__{pictures: poses}),
    do: poses |> Map.values() |> Enum.map(&length/1) |> Enum.min(fn -> 0 end)

  @doc "The atlas entry name of the art's picture `index`."
  @spec key(atom(), non_neg_integer()) :: {atom(), non_neg_integer()}
  def key(name, index), do: {name, index}

  @doc "`atlas` with an entry `{art.name, index}` for each of the art's pictures."
  @spec put(Atlas.t(), t()) :: Atlas.t()
  def put(%Atlas{} = atlas, %__MODULE__{} = art) do
    Enum.reduce(0..(picture_count(art) - 1)//1, atlas, fn index, acc ->
      {own, poses} = picture(art, index)

      Atlas.put(acc, key(art.name, index), own,
        glyph: art.glyph,
        color: art.color,
        height: art.height,
        faces: art.faces,
        poses: poses,
        stand: art.stand
      )
    end)
  end

  @doc "A new atlas named `name` holding every art in `arts`, with `Cauldron2D.Atlas.new/2`'s options."
  @spec atlas(Atlas.name(), [t()], keyword()) :: Atlas.t()
  def atlas(name, arts, opts), do: Enum.reduce(arts, Atlas.new(name, opts), &put(&2, &1))

  @doc "How long `animation` takes to play through once, in milliseconds."
  @spec length_ms(animation()) :: non_neg_integer()
  def length_ms(animation), do: animation |> sequence() |> Enum.map(& &1.ms) |> Enum.sum()

  @doc """
  The frame showing `ms` milliseconds into `animation`, with its place in the play order:
  `{position, frame}`. An animation that does not loop holds its last frame.
  """
  @spec frame_at(animation(), number()) :: {non_neg_integer(), frame()}
  def frame_at(animation, ms) do
    frames = sequence(animation)
    total = length_ms(animation)

    at =
      cond do
        total == 0 -> 0
        Map.get(animation, :loop, true) -> ms |> trunc() |> Integer.mod(total)
        true -> min(trunc(ms), total - 1)
      end

    showing(frames, at, 0)
  end

  @doc "Whether an animation that does not loop has played through by `ms`; a looping one never has."
  @spec ended?(animation(), number()) :: boolean()
  def ended?(animation, ms),
    do: not Map.get(animation, :loop, true) and ms >= length_ms(animation)

  @doc "Frame `shape` placed with `frame`'s origin at `at`, with `Cauldron2D.Shape.new/3`'s `:scale` and `:angle`."
  @spec place(shape(), frame(), {number(), number()}, keyword()) :: Shape.t()
  def place(shape, frame, at, opts \\ []),
    do: Shape.new(shape.form, at, Keyword.put(opts, :origin, Map.get(frame, :origin, {0, 0})))

  defp sequence(%{frames: frames} = animation) do
    if Map.get(animation, :ping_pong, false) and length(frames) > 2,
      do: frames ++ (frames |> Enum.drop(1) |> Enum.drop(-1) |> Enum.reverse()),
      else: frames
  end

  defp showing([frame], _at, position), do: {position, frame}

  defp showing([frame | rest], at, position) do
    if at < frame.ms, do: {position, frame}, else: showing(rest, at - frame.ms, position + 1)
  end

  defp picture(%__MODULE__{pictures: pictures}, index) when is_list(pictures),
    do: {Enum.at(pictures, index), %{}}

  defp picture(%__MODULE__{pictures: poses}, index) do
    posed = Map.new(poses, fn {pose, frames} -> {pose, Enum.at(frames, index)} end)
    own = Map.get(posed, :front) || posed |> Map.values() |> hd()
    {own, posed}
  end

  defp png!(path) do
    case Picture.load(path) do
      {:ok, raster} ->
        raster

      {:error, reason} ->
        raise ArgumentError, "#{path} does not read as a .png: #{inspect(reason)}"
    end
  end

  defp pic_frames!(path) do
    case Linocut.Pic.frames(File.read!(path)) do
      {:ok, frames} ->
        frames

      {:error, reason} ->
        raise ArgumentError, "#{path} does not read as a .pic: #{inspect(reason)}"
    end
  end
end
