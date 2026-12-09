defmodule Cauldron.Project.ScreenView do
  @moduledoc """
  A scene's screen (`Cauldron.Screen`) worked out for one player: each element's values
  computed from the world and turned into `Cauldron2D.Screen` items, in the art's pixels,
  for a client to draw over the scene.

      Cauldron.Project.ScreenView.items(world, player)
  """

  alias Cauldron.Project.{Assets, Effects, World}

  @white {240, 236, 226}
  @shade {0, 0, 0, 150}

  @doc "Whether the element `name` of the scene's screen is shown."
  @spec shown?(World.t(), atom()) :: boolean()
  def shown?(world, name) do
    cond do
      MapSet.member?(world.screen.hidden, name) -> false
      MapSet.member?(world.screen.shown, name) -> true
      true -> not Enum.any?(elements(world), &(&1.name == name and &1.hidden))
    end
  end

  @doc "The screen's items for `player` (a player map, or `nil` for one watching)."
  @spec items(World.t(), map() | nil) :: [Cauldron2D.Screen.item()]
  def items(%World{scene: nil}, _player), do: []

  def items(world, player) do
    case world.scene.__cauldron__(:screen) do
      nil -> dialogue_only(world)
      screen -> Enum.flat_map(screen.__cauldron__(:elements), &element(world, screen, &1, player))
    end
  end

  defp elements(%World{scene: nil}), do: []

  defp elements(world) do
    case world.scene.__cauldron__(:screen) do
      nil -> []
      screen -> screen.__cauldron__(:elements)
    end
  end

  defp dialogue_only(%World{talk: nil}), do: []
  defp dialogue_only(world), do: talk_items(world, %{anchor: :bottom, offset: {0, -6}})

  defp element(world, screen, element, player) do
    values =
      Map.new(element.values, fn {key, index} -> {key, value(screen, index, world, player)} end)

    visible = Map.get(values, :visible, true) and shown?(world, element.name)

    if visible,
      do: draw(element.kind, values, Map.put(element.opts, :name, element.name), world),
      else: []
  end

  defp value(screen, index, world, player) do
    {value, _world} = screen.__cauldron_value__(index, world, %{player: player})
    value
  end

  defp draw(:text, values, opts, _world) do
    [
      {:text, Map.get(opts, :font, :small), to_string(Map.get(values, :value, "")), offset(opts),
       text_opts(opts)}
    ]
  end

  defp draw(:number, values, opts, _world) do
    digits = Map.get(opts, :digits, 1)

    number =
      values
      |> Map.get(:value, 0)
      |> round()
      |> Integer.to_string()
      |> String.pad_leading(digits, "0")

    [
      {:text, Map.get(opts, :font, :small), Map.get(opts, :label, "") <> number, offset(opts),
       text_opts(opts)}
    ]
  end

  defp draw(:picture, _values, opts, _world) do
    art = Map.fetch!(opts, :art)
    [{:art, Cauldron2D.Art.key(art, Map.get(opts, :frame, 0)), offset(opts), place(opts)}]
  end

  defp draw(:repeat, values, opts, world) do
    art = Map.fetch!(opts, :art)
    count = values |> Map.get(:count, 0) |> max(0) |> round()
    {width, _height} = art_size(world, art)
    spacing = Map.get(opts, :spacing, width + 2)
    {x, y} = offset(opts)

    direction =
      if Map.get(opts, :anchor, :top_left) in [:top_right, :right, :bottom_right], do: -1, else: 1

    for n <- 0..(count - 1)//1,
        do: {:art, Cauldron2D.Art.key(art, 0), {x + direction * n * spacing, y}, place(opts)}
  end

  defp draw(:bar, values, opts, _world) do
    {width, height} = Map.get(opts, :size, {40, 4})

    fraction =
      (Map.get(values, :value, 0) / max(Map.get(values, :max, 1), 1.0e-9)) |> max(0.0) |> min(1.0)

    color = rgba(Map.get(opts, :color, "#f0b050"))
    back = rgba(Map.get(opts, :back, "#202028"))

    up? = Map.get(opts, :direction, :right) == :up

    {filled_w, filled_h} =
      if up?, do: {width, round(height * fraction)}, else: {round(width * fraction), height}

    {across, down} = opts |> Map.get(:anchor, :top_left) |> Cauldron2D.Screen.fractions()
    {x, y} = offset(opts)

    corner =
      {x - round(width * across),
       y - round(height * down) + if(up?, do: height - filled_h, else: 0)}

    [
      {:fill, {x, y}, {width, height}, back, place(opts)},
      {:fill, corner, {max(filled_w, 0), max(filled_h, 0)}, color,
       place(opts) ++ [pivot: :top_left]}
    ]
  end

  defp draw(:panel, _values, opts, _world) do
    [
      {:panel, Cauldron2D.Art.key(Map.fetch!(opts, :art), 0), offset(opts),
       Map.get(opts, :size, {64, 32}), place(opts)}
    ]
  end

  defp draw(:menu, _values, opts, world) do
    items = Map.get(opts, :items, [])
    selected = Map.get(world.camera, {:menu, Map.get(opts, :name)}, 1)
    {x, y} = offset(opts)

    items
    |> Enum.with_index(1)
    |> Enum.map(fn {{_key, label}, n} ->
      color = if n == selected, do: {255, 220, 120}, else: @white

      {:text, Map.get(opts, :font, :small), if(n == selected, do: "> ", else: "  ") <> label,
       {x, y + (n - 1) * 8}, Keyword.put(text_opts(opts), :color, color)}
    end)
  end

  defp draw(:dialogue, _values, opts, world) do
    if world.talk, do: talk_items(world, opts), else: []
  end

  defp draw(:minimap, _values, opts, world), do: minimap(world, opts)

  defp talk_items(world, opts) do
    talk = world.talk
    speaker = speaker_name(world, talk.speaker)
    lines = [speaker && {speaker, {255, 210, 140}}, {talk.text, @white}] |> Enum.reject(&is_nil/1)

    choices =
      talk.choices
      |> Enum.with_index(1)
      |> Enum.map(fn {option, n} ->
        {if(n == talk.selected, do: "> ", else: "  ") <> option.text,
         if(n == talk.selected, do: {255, 220, 120}, else: {200, 200, 210})}
      end)

    rows = lines ++ choices
    {x, y} = offset(opts)
    anchor = Map.get(opts, :anchor, :bottom)
    height = length(rows) * 7 + 6
    width = Map.get(opts, :width, 220)

    [{:fill, {x, y}, {width, height}, @shade, anchor: anchor}] ++
      (rows
       |> Enum.with_index()
       |> Enum.map(fn {{text, color}, n} ->
         {:text, :small, text, {x, y - height + 4 + n * 7},
          anchor: anchor, pivot: :top, color: color, wrap: width - 8}
       end))
  end

  defp speaker_name(_world, nil), do: nil

  defp speaker_name(world, id) do
    case World.thing(world, id) do
      nil -> nil
      thing -> Map.get(thing, :name) || thing.kind |> Module.split() |> List.last()
    end
  end

  defp minimap(world, opts) do
    {width, height} = Map.get(opts, :size, {48, 36})
    {columns, rows} = world.scene.__cauldron__(:size) || {1, 1}
    {x, y} = offset(opts)
    anchor = Map.get(opts, :anchor, :top_right)
    cell_w = max(1, div(width, columns))
    cell_h = max(1, div(height, rows))
    atlas = Cauldron2D.Atlas.fetch(Assets.atlas_name(world.project))

    tiles =
      for row <- 0..(rows - 1),
          column <- 0..(columns - 1),
          cell = Assets.cell(world.project, world.scene, {column, row}),
          cell != :void do
        {base, _overlays, _tint} = cell
        {r, g, b} = Cauldron2D.Atlas.entry(atlas, base).color

        {:fill, {x + column * cell_w, y + row * cell_h}, {cell_w, cell_h}, {r, g, b, 220},
         anchor: anchor, pivot: :top_left}
      end

    marks =
      for thing <- World.things(world), thing.player != nil do
        {tx, ty} = thing.at

        {:fill, {x + round(tx * cell_w) - 1, y + round(ty * cell_h) - 1}, {2, 2},
         {255, 255, 255, 255}, anchor: anchor, pivot: :top_left}
      end

    tiles ++ marks
  end

  defp art_size(world, art) do
    case Map.fetch(Assets.get(world.project).arts, art) do
      {:ok, %{pictures: [first | _]}} ->
        Cauldron2D.Raster.dimensions(first)

      {:ok, %{pictures: poses}} when is_map(poses) ->
        poses |> Map.values() |> hd() |> hd() |> Cauldron2D.Raster.dimensions()

      _none ->
        {8, 8}
    end
  end

  defp offset(opts), do: Map.get(opts, :offset, {0, 0})
  defp place(opts), do: [anchor: Map.get(opts, :anchor, :top_left)]

  defp text_opts(opts) do
    [
      anchor: Map.get(opts, :anchor, :top_left),
      color: rgb(Map.get(opts, :color, @white)),
      shadow: {0, 0, 0}
    ]
    |> then(&if(align = Map.get(opts, :align), do: Keyword.put(&1, :align, align), else: &1))
  end

  defp rgb("#" <> _ = hex), do: Effects.color(hex)
  defp rgb({_r, _g, _b} = color), do: color

  defp rgba(color) do
    {r, g, b} = rgb(color)
    {r, g, b, 255}
  end
end
