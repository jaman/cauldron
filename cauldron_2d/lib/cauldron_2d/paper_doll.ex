defmodule Cauldron2D.PaperDoll do
  @moduledoc """
  A 2D paper-doll composer for `Cauldron2D.Atlas` supporting both full-canvas layered
  sprites and per-pose / per-frame socketed rigid decorations.

  A `PaperDoll` composes a character's base body and equipped gear into ordinary
  `Cauldron2D.Raster` frames and pose tables, then installs them into any
  `Cauldron2D.Atlas` via `install/4` or `install/5`. Every existing `Cauldron2D`
  projection — top-down, isometric (with stamp caching), oblique, and first-person
  billboards — renders composed characters without modification.

      doll =
        Cauldron2D.PaperDoll.new(:knight,
          size: {16, 16},
          order: %{
            front: [:back, :body, :chest, :head, :off_hand, :main_hand],
            back: [:off_hand, :main_hand, :body, :chest, :head, :back],
            side: [:off_hand, :back, :body, :chest, :head, :main_hand]
          },
          sockets: %{
            main_hand: %{front: [{12, 10}, {13, 9}], back: {3, 10}, side: {11, 10}}
          }
        )
        |> Cauldron2D.PaperDoll.put_layer(:body, :human_a, %{front: [f1, f2], back: b1, side: s1})
        |> Cauldron2D.PaperDoll.put_decoration(:main_hand, :longsword,
          socket: :main_hand,
          anchor: {1, 5},
          poses: %{front: sword_front, back: sword_back, side: sword_side}
        )

      {atlas, art_key} = Cauldron2D.PaperDoll.install(atlas, doll, wardrobe, loadout)
  """

  alias Cauldron.Wardrobe
  alias Cauldron.Wardrobe.{Item, Loadout}
  alias Cauldron2D.{Atlas, Picture, Raster}

  @default_poses [:front, :back, :side]
  @default_order [
    :back,
    :body,
    :legs,
    :feet,
    :chest,
    :hands,
    :shoulders,
    :waist,
    :hair,
    :beard,
    :head,
    :off_hand,
    :main_hand
  ]
  @mirror_source %{
    side_left: :side,
    front_side_left: :front_side,
    back_side_left: :back_side
  }

  @type pose :: Atlas.pose()
  @type point :: {integer(), integer()}
  @type socket_spec :: point() | [point()]
  @type recolor_fn :: (Raster.color(), term() -> Raster.color())

  @type part :: %{
          kind: :layer | :decoration,
          poses: %{pose() => [Raster.t()]},
          fallback: [Raster.t()],
          socket: atom() | nil,
          anchor: point(),
          color_zone: atom() | nil,
          tint_amount: float(),
          recolor: recolor_fn() | nil
        }

  @type t :: %__MODULE__{
          name: atom(),
          size: {pos_integer(), pos_integer()},
          fps: pos_integer(),
          poses: [pose()],
          order: %{pose() => [atom()]},
          sockets: %{atom() => %{pose() => socket_spec()}},
          parts: %{{atom(), term()} => part()},
          glyph: String.t(),
          color: Atlas.rgb(),
          stand: number() | nil,
          eye: number() | nil
        }

  @enforce_keys [:name, :size]
  defstruct [
    :name,
    :size,
    fps: 8,
    poses: @default_poses,
    order: %{},
    sockets: %{},
    parts: %{},
    glyph: "@ ",
    color: {240, 240, 240},
    stand: nil,
    eye: nil
  ]

  @doc """
  Starts a new 2D paper-doll template.

  ## Options

    * `:size` — `{width, height}` of composed frames in pixels. Required
    * `:fps` — animation frames per second. Default `8`
    * `:poses` — poses to generate (default `[:front, :back, :side]`)
    * `:order` — per-pose Z-order map `%{pose => [slot]}` (back to front) or a single
      slot list used for every pose
    * `:sockets` — `%{socket_name => %{pose => {x, y} | [{x, y}]}}`
    * `:glyph`, `:color`, `:stand`, `:eye` — forwarded to `Cauldron2D.Atlas.put/4`
  """
  @spec new(atom(), keyword()) :: t()
  def new(name, opts) when is_atom(name) and is_list(opts) do
    {w, h} = size = Keyword.fetch!(opts, :size)

    unless is_integer(w) and w > 0 and is_integer(h) and h > 0 do
      raise ArgumentError, "paper doll size must be positive integers, got: #{inspect(size)}"
    end

    poses = Keyword.get(opts, :poses, @default_poses)
    order = normalize_order(Keyword.get(opts, :order, @default_order), poses)

    %__MODULE__{
      name: name,
      size: size,
      fps: Keyword.get(opts, :fps, 8),
      poses: poses,
      order: order,
      sockets: Keyword.get(opts, :sockets, %{}),
      glyph: Keyword.get(opts, :glyph, "@ "),
      color: Keyword.get(opts, :color, {240, 240, 240}),
      stand: Keyword.get(opts, :stand),
      eye: Keyword.get(opts, :eye)
    }
  end

  @doc """
  Registers a full-canvas layered art under `{slot, id}`.

  `art` may be a single `Cauldron2D.Raster`, a list of frames, or a map of
  `%{pose => raster | [raster]}`.

  ## Options

    * `:color_zone` — color key from `loadout.colors` (e.g. `:primary`, `:hair`, `:skin`)
    * `:tint_amount` — mix factor in `0.0..1.0` used with `Cauldron2D.Picture.tint/3`
      when `:recolor` is not provided. Default `0.5`
    * `:recolor` — custom `fn rgba, zone_color -> rgba end` pixel recolor function
  """
  @spec put_layer(t(), atom(), term(), Raster.t() | [Raster.t()] | map(), keyword()) :: t()
  def put_layer(%__MODULE__{} = doll, slot, id, art, opts \\ []) when is_atom(slot) do
    {pose_map, fallback} = normalize_art(art)

    part = %{
      kind: :layer,
      poses: pose_map,
      fallback: fallback,
      socket: nil,
      anchor: {0, 0},
      color_zone: Keyword.get(opts, :color_zone),
      tint_amount: Keyword.get(opts, :tint_amount, 0.5),
      recolor: Keyword.get(opts, :recolor)
    }

    %{doll | parts: Map.put(doll.parts, {slot, id}, part)}
  end

  @doc """
  Registers a socketed rigid decoration (weapon, shield, hat) under `{slot, id}`.

  ## Options

    * `:socket` — required socket name from `doll.sockets`
    * `:poses` — required `Raster.t()`, `[Raster.t()]`, or `%{pose => raster | [raster]}`
    * `:anchor` — `{ax, ay}` pixel on the decoration aligned with the socket pixel.
      Default `{0, 0}`
    * `:color_zone`, `:tint_amount`, `:recolor` — optional dyeing
  """
  @spec put_decoration(t(), atom(), term(), keyword()) :: t()
  def put_decoration(%__MODULE__{} = doll, slot, id, opts) when is_atom(slot) and is_list(opts) do
    socket = Keyword.fetch!(opts, :socket)
    {pose_map, fallback} = normalize_art(Keyword.fetch!(opts, :poses))

    part = %{
      kind: :decoration,
      poses: pose_map,
      fallback: fallback,
      socket: socket,
      anchor: Keyword.get(opts, :anchor, {0, 0}),
      color_zone: Keyword.get(opts, :color_zone),
      tint_amount: Keyword.get(opts, :tint_amount, 0.5),
      recolor: Keyword.get(opts, :recolor)
    }

    %{doll | parts: Map.put(doll.parts, {slot, id}, part)}
  end

  @doc """
  Composes all configured poses and frames for either a `Wardrobe` + `Loadout` or a plain
  `%{slot => item_id}` map.

  Returns `%{frames: [Raster.t()], poses: %{pose => [Raster.t()]}}`.
  """
  @spec compose(t(), Wardrobe.t(), Loadout.t()) :: %{
          frames: [Raster.t()],
          poses: %{pose() => [Raster.t()]}
        }
  @spec compose(t(), %{optional(atom()) => term()}, keyword()) :: %{
          frames: [Raster.t()],
          poses: %{pose() => [Raster.t()]}
        }
  def compose(doll, wardrobe_or_worn, loadout_or_opts \\ [])

  def compose(%__MODULE__{} = doll, %Wardrobe{} = wardrobe, %Loadout{} = loadout) do
    resolved = Wardrobe.resolve(wardrobe, loadout)

    worn =
      Enum.reduce(resolved.visible_items, %{body: resolved.body}, fn %Item{} = item, acc ->
        Map.put(acc, item.slot, Wardrobe.asset_for(item, resolved.body) || item.id)
      end)

    compose(doll, worn, colors: resolved.colors)
  end

  def compose(%__MODULE__{} = doll, worn, opts) when is_map(worn) and is_list(opts) do
    colors = Keyword.get(opts, :colors, %{})

    composed_poses =
      Map.new(doll.poses, fn pose ->
        {pose, compose_pose(doll, pose, worn, colors)}
      end)

    primary = Map.get(composed_poses, :front) || Map.fetch!(composed_poses, hd(doll.poses))
    %{frames: primary, poses: composed_poses}
  end

  @doc """
  Composes a single `{pose, frame_index}` frame into a `Cauldron2D.Raster`.
  """
  @spec compose_frame(t(), pose(), non_neg_integer(), %{optional(atom()) => term()}, keyword()) ::
          Raster.t()
  def compose_frame(%__MODULE__{} = doll, pose, frame_index, worn, opts \\ []) do
    colors = Keyword.get(opts, :colors, %{})
    {width, height} = doll.size
    canvas = Raster.new(width, height, background: {0, 0, 0, 0})

    order = Map.get(doll.order, pose, @default_order)

    Enum.reduce(order, canvas, fn slot, acc ->
      case resolve_part(doll, slot, worn) do
        nil -> acc
        part -> draw_part(acc, doll, part, pose, frame_index, colors)
      end
    end)
    |> Raster.finalize()
  end

  @doc """
  Composes and installs the paper-doll character into `atlas`, returning `{atlas, art_key}`.

  If `art_key` already exists in `atlas.entries` (unless `force: true` is passed), composition
  is skipped and the cached entry is reused.
  """
  @spec install(Atlas.t(), t(), Wardrobe.t(), Loadout.t(), keyword()) :: {Atlas.t(), term()}
  def install(
        %Atlas{} = atlas,
        %__MODULE__{} = doll,
        %Wardrobe{} = wardrobe,
        %Loadout{} = loadout,
        opts \\ []
      ) do
    resolved = Wardrobe.resolve(wardrobe, loadout)

    worn =
      Enum.reduce(resolved.visible_items, %{body: resolved.body}, fn %Item{} = item, acc ->
        Map.put(acc, item.slot, Wardrobe.asset_for(item, resolved.body) || item.id)
      end)

    install_worn(atlas, doll, worn, Keyword.put(opts, :colors, resolved.colors))
  end

  @doc """
  Composes a plain `worn` slot map and installs it into `atlas`, returning `{atlas, art_key}`.
  """
  @spec install_worn(Atlas.t(), t(), %{optional(atom()) => term()}, keyword()) ::
          {Atlas.t(), term()}
  def install_worn(%Atlas{} = atlas, %__MODULE__{} = doll, worn, opts \\ [])
      when is_map(worn) and is_list(opts) do
    colors = Keyword.get(opts, :colors, %{})
    art_key = Keyword.get(opts, :as, art_key(doll.name, worn, colors))
    force? = Keyword.get(opts, :force, false)

    if not force? and Map.has_key?(atlas.entries, art_key) do
      {atlas, art_key}
    else
      %{frames: frames, poses: poses} = compose(doll, worn, colors: colors)

      put_opts =
        [fps: doll.fps, poses: poses, glyph: doll.glyph, color: doll.color]
        |> maybe_opt(:stand, doll.stand)
        |> maybe_opt(:eye, doll.eye)

      {Atlas.put(atlas, art_key, frames, put_opts), art_key}
    end
  end

  @doc """
  Alpha-blends `src` onto `dst` with its top-left pixel placed at `{ox, oy}`, clipping at
  `dst`'s boundaries.
  """
  @spec blit(Raster.t(), Raster.t(), integer(), integer()) :: Raster.t()
  def blit(dst, src, ox, oy) do
    {dst_w, dst_h} = Raster.dimensions(dst)
    {src_w, src_h} = Raster.dimensions(src)

    writes =
      for sy <- 0..(src_h - 1)//1,
          dy = oy + sy,
          dy >= 0 and dy < dst_h,
          sx <- 0..(src_w - 1)//1,
          dx = ox + sx,
          dx >= 0 and dx < dst_w,
          {_sr, _sg, _sb, sa} = src_px = Raster.get_pixel(src, sx, sy),
          sa > 0 do
        {{dx, dy}, blend_over(src_px, Raster.get_pixel(dst, dx, dy))}
      end

    Enum.reduce(writes, dst, fn {{x, y}, color}, acc -> Raster.put_pixel(acc, x, y, color) end)
  end

  defp compose_pose(doll, pose, worn, colors) do
    count = pose_frame_count(doll, pose, worn)

    for frame_index <- 0..(count - 1)//1 do
      compose_frame(doll, pose, frame_index, worn, colors: colors)
    end
  end

  defp pose_frame_count(doll, pose, worn) do
    order = Map.get(doll.order, pose, @default_order)

    counts =
      for slot <- order,
          part = resolve_part(doll, slot, worn),
          part != nil do
        length(part_frames(part, pose))
      end

    Enum.max(counts, fn -> 1 end)
  end

  defp resolve_part(doll, slot, worn) do
    case Map.fetch(worn, slot) do
      {:ok, id} -> Map.get(doll.parts, {slot, id})
      :error -> nil
    end
  end

  defp draw_part(canvas, _doll, %{kind: :layer} = part, pose, frame_index, colors) do
    frame =
      part
      |> frame_for(pose, frame_index)
      |> apply_color(part, colors)

    blit(canvas, frame, 0, 0)
  end

  defp draw_part(canvas, doll, %{kind: :decoration} = part, pose, frame_index, colors) do
    case socket_point(doll, part.socket, pose, frame_index) do
      nil ->
        canvas

      {sx, sy} ->
        {frame, {ax, ay}} = decoration_frame(part, pose, frame_index)
        dyed = apply_color(frame, part, colors)
        blit(canvas, dyed, sx - ax, sy - ay)
    end
  end

  defp decoration_frame(part, pose, frame_index) do
    case Map.fetch(part.poses, pose) do
      {:ok, frames} ->
        {pick_frame(frames, frame_index), part.anchor}

      :error ->
        mirrored_decoration_frame(part, pose, frame_index)
    end
  end

  defp mirrored_decoration_frame(part, pose, frame_index) do
    case Map.fetch(@mirror_source, pose) do
      {:ok, right_pose} ->
        base =
          part.poses
          |> Map.get(right_pose, part.fallback)
          |> pick_frame(frame_index)

        {w, _h} = Raster.dimensions(base)
        {ax, ay} = part.anchor
        {Picture.flip(base, :horizontal), {w - 1 - ax, ay}}

      :error ->
        {pick_frame(part.fallback, frame_index), part.anchor}
    end
  end

  defp frame_for(part, pose, frame_index) do
    case Map.fetch(part.poses, pose) do
      {:ok, frames} ->
        pick_frame(frames, frame_index)

      :error ->
        mirrored_layer_frame(part, pose, frame_index)
    end
  end

  defp mirrored_layer_frame(part, pose, frame_index) do
    case Map.fetch(@mirror_source, pose) do
      {:ok, right_pose} ->
        part.poses
        |> Map.get(right_pose, part.fallback)
        |> pick_frame(frame_index)
        |> Picture.flip(:horizontal)

      :error ->
        pick_frame(part.fallback, frame_index)
    end
  end

  defp part_frames(part, pose) do
    case Map.fetch(part.poses, pose) do
      {:ok, frames} ->
        frames

      :error ->
        right = Map.get(@mirror_source, pose)
        Map.get(part.poses, right, part.fallback)
    end
  end

  defp pick_frame(frames, index), do: Enum.at(frames, rem(index, length(frames)))

  defp socket_point(doll, socket_name, pose, frame_index) do
    case Map.fetch(doll.sockets, socket_name) do
      {:ok, by_pose} -> resolve_socket_pose(by_pose, pose, frame_index, elem(doll.size, 0))
      :error -> nil
    end
  end

  defp resolve_socket_pose(by_pose, pose, frame_index, width) do
    case Map.fetch(by_pose, pose) do
      {:ok, spec} ->
        pick_socket(spec, frame_index)

      :error ->
        mirror_socket_pose(by_pose, pose, frame_index, width)
    end
  end

  defp mirror_socket_pose(by_pose, pose, frame_index, width) do
    with {:ok, right_pose} <- Map.fetch(@mirror_source, pose),
         {:ok, spec} <- Map.fetch(by_pose, right_pose) do
      {x, y} = pick_socket(spec, frame_index)
      {width - 1 - x, y}
    else
      :error -> nil
    end
  end

  defp pick_socket({x, y}, _index), do: {x, y}

  defp pick_socket(points, index) when is_list(points),
    do: Enum.at(points, rem(index, length(points)))

  defp apply_color(raster, %{color_zone: nil}, _colors), do: raster

  defp apply_color(raster, %{color_zone: zone, recolor: recolor, tint_amount: amount}, colors) do
    case Map.fetch(colors, zone) do
      :error -> raster
      {:ok, color} when is_function(recolor, 2) -> Picture.recolor(raster, &recolor.(&1, color))
      {:ok, color} -> Picture.tint(raster, color, amount)
    end
  end

  defp blend_over({sr, sg, sb, 255}, _dst), do: {sr, sg, sb, 255}
  defp blend_over(src, {_dr, _dg, _db, 0}), do: src

  defp blend_over({sr, sg, sb, sa}, {dr, dg, db, da}) do
    alpha = sa / 255.0
    inv = 1.0 - alpha
    out_a = alpha + da / 255.0 * inv

    if out_a <= 0.0 do
      {0, 0, 0, 0}
    else
      out_r = round((sr * alpha + dr * (da / 255.0) * inv) / out_a)
      out_g = round((sg * alpha + dg * (da / 255.0) * inv) / out_a)
      out_b = round((sb * alpha + db * (da / 255.0) * inv) / out_a)
      {clamp_byte(out_r), clamp_byte(out_g), clamp_byte(out_b), clamp_byte(round(out_a * 255))}
    end
  end

  defp clamp_byte(value), do: value |> max(0) |> min(255)

  defp normalize_art(%FrenchCurve.Raster{} = raster), do: {%{}, [raster]}
  defp normalize_art([%FrenchCurve.Raster{} | _] = frames), do: {%{}, frames}

  defp normalize_art(map) when is_map(map) do
    normalized =
      Map.new(map, fn
        {pose, %FrenchCurve.Raster{} = raster} -> {pose, [raster]}
        {pose, frames} when is_list(frames) -> {pose, frames}
      end)

    fallback = Map.get(normalized, :front) || normalized |> Map.values() |> hd()
    {normalized, fallback}
  end

  defp normalize_order(order, poses) when is_list(order) do
    Map.new(poses, &{&1, order})
  end

  defp normalize_order(order, poses) when is_map(order) do
    default = Map.get(order, :front, @default_order)
    Map.new(poses, &{&1, Map.get(order, &1, default)})
  end

  defp art_key(name, worn, colors) do
    {:paper_doll, name, :erlang.phash2({worn, colors})}
  end

  defp maybe_opt(opts, _key, nil), do: opts
  defp maybe_opt(opts, key, value), do: Keyword.put(opts, key, value)
end
