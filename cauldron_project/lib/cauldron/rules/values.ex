defmodule Cauldron.Rules.Values do
  @moduledoc """
  The built-in conditions, values, draws and generators: what a rule reads.

  Each takes the world first; a rule writes the call without it (`touching?(wisp,
  Hearth)`). Draws take random numbers from the world's `Cauldron.Rng`, so a rule draws
  them before the line they are in runs.

  | Group | Entries |
  | --- | --- |
  | Game | `count`, `random`, `random_point`, `chance`, `point`, `distance`, `timer_left`, `timer_running?` |
  | Things | `nearest`, `within`, `flag?`, `state?`, `player_of`, `point_of` |
  | Touch | `touching?`, `touching`, `inside?`, `on_tile?`, `tile_data` |
  | Input | `held?`, `pointer`, `pointer_over?` |
  | Screen and story | `element_shown?`, `talking?` |
  | Music | `note_due`, `pressed_on_note?`, `mood` |
  """

  use Cauldron.Rules.Palette

  alias Cauldron.Project.{Music, Scenes, ScreenView, Shapes, World}

  @typep world :: World.t()

  @doc "How many live things of `kind` there are, or how many `filter` holds for."
  @palette :value
  @spec count(world(), module(), (map() -> boolean()) | nil) :: non_neg_integer()
  def count(world, kind, filter \\ nil) do
    things = World.of_kind(world, kind)
    if filter, do: Enum.count(things, filter), else: length(things)
  end

  @doc "One of `choices` (a list or a range), drawn: `random(1..6)`."
  @palette :draw
  @spec random(world(), Enum.t()) :: {term(), world()}
  def random(world, choices), do: World.draw(world, &Cauldron.Rng.pick(&1, Enum.to_list(choices)))

  @doc "A number from `low` to `high`, drawn: whole when both are whole."
  @palette :draw
  @spec random(world(), number(), number()) :: {number(), world()}
  def random(world, low, high) when is_integer(low) and is_integer(high),
    do: World.draw(world, &Cauldron.Rng.between(&1, low, high))

  def random(world, low, high) do
    {roll, world} = World.draw(world, &Cauldron.Rng.between(&1, 0, 1_000_000))
    {low + (high - low) * roll / 1_000_000, world}
  end

  @doc "A point inside the zone `zone` (a name or a zone thing), drawn."
  @palette :draw
  @spec random_point(world(), atom() | map()) :: {{float(), float()}, world()}
  def random_point(world, zone) do
    {left, top, right, bottom} = Scenes.zone_box(world, zone)
    {x, world} = random(world, left / 1, right / 1)
    {y, world} = random(world, top / 1, bottom / 1)
    {{x, y}, world}
  end

  @doc "`true` with probability `p`, from 0 to 1, drawn."
  @palette :draw
  @spec chance(world(), number()) :: {boolean(), world()}
  def chance(world, p) do
    {roll, world} = World.draw(world, &Cauldron.Rng.between(&1, 1, 1_000_000))
    {roll <= p * 1_000_000, world}
  end

  @doc "The scene's point `name`, `{x, y}` in tiles; a thing's place; a point as it is."
  @palette :value
  @spec point(world(), atom() | map() | {number(), number()}) :: {number(), number()}
  def point(world, at), do: Scenes.point(world, at)

  @doc "The distance in tiles between two things or points."
  @palette :value
  @spec distance(world(), term(), term()) :: float()
  def distance(world, a, b) do
    {ax, ay} = Scenes.point(world, a)
    {bx, by} = Scenes.point(world, b)
    :math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by))
  end

  @doc "The seconds left on timer `name`, `0` when it is not running."
  @palette :value
  @spec timer_left(world(), atom()) :: number()
  def timer_left(world, name), do: Map.get(world.schedule.timers, name, 0)

  @doc "Whether timer `name` is running."
  @palette :condition
  @spec timer_running?(world(), atom()) :: boolean()
  def timer_running?(world, name), do: Map.has_key?(world.schedule.timers, name)

  @doc "The live thing of `kind` nearest `from` (a thing or point), or `nil`."
  @palette :value
  @spec nearest(world(), module(), term()) :: map() | nil
  def nearest(world, kind, from) do
    world
    |> World.of_kind(kind)
    |> Enum.reject(&(is_map(from) and Map.get(from, :id) == &1.id))
    |> Enum.min_by(&distance(world, &1, from), fn -> nil end)
  end

  @doc "The live things of `kind` within `tiles` of `from`, nearest first: a generator, `wisp <- within(Wisp, lantern, 3)`."
  @palette :generator
  @spec within(world(), module(), term(), number()) :: [map()]
  def within(world, kind, from, tiles) do
    world
    |> World.of_kind(kind)
    |> Enum.map(&{distance(world, &1, from), &1})
    |> Enum.filter(fn {d, thing} ->
      d <= tiles and not (is_map(from) and Map.get(from, :id) == thing.id)
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  @doc "Whether the frame `thing` shows carries `flag`."
  @palette :condition
  @spec flag?(world(), map(), atom()) :: boolean()
  def flag?(world, thing, flag), do: flag in Shapes.flags(world, thing)

  @doc "Whether `thing` is in `state` of its kind's state graph."
  @palette :condition
  @spec state?(world(), map(), atom()) :: boolean()
  def state?(_world, thing, state), do: thing.state == state

  @doc "The player `thing` belongs to, or `nil`."
  @palette :value
  @spec player_of(world(), map()) :: map() | nil
  def player_of(world, thing), do: Map.get(world.players, thing.player)

  @doc "The world place of `thing`'s named art point `name` in its current frame, `{x, y}` in tiles."
  @palette :value
  @spec point_of(world(), map(), atom()) :: {float(), float()}
  def point_of(world, thing, name), do: Shapes.point(world, thing, name)

  @doc """
  Whether `a` and `b` share any area, by their shapes: each a thing, a named shape of a
  thing (`keeper.light`), or a kind or family, meaning any of its live things. Layers
  are not consulted: naming the pair is enough. Option `:shape`, a shape name of `b`'s.
  """
  @palette :condition
  @spec touching?(world(), term(), term(), keyword()) :: boolean()
  def touching?(world, a, b, opts \\ []), do: Shapes.touching?(world, a, b, opts)

  @doc "The live things of `kind` touching `thing`: a generator, `ember <- touching(Ember, keeper)`."
  @palette :generator
  @spec touching(world(), module(), term()) :: [map()]
  def touching(world, kind, thing),
    do: world |> World.of_kind(kind) |> Enum.filter(&Shapes.touching?(world, thing, &1, []))

  @doc "Whether `thing`'s place lies inside the zone `zone` (a name or a zone thing)."
  @palette :condition
  @spec inside?(world(), map(), atom() | map()) :: boolean()
  def inside?(world, thing, zone) do
    {x, y} = thing.at
    {left, top, right, bottom} = Scenes.zone_box(world, zone)
    x >= left and x < right and y >= top and y < bottom
  end

  @doc "Whether the tile under `thing` is named `tile` in any of the scene's tile layers."
  @palette :condition
  @spec on_tile?(world(), map() | {number(), number()}, atom()) :: boolean()
  def on_tile?(world, at, tile), do: tile in Scenes.tiles_at(world, Scenes.point(world, at))

  @doc "Whether the tile data `field` under `thing` is `value`."
  @palette :condition
  @spec on_tile?(world(), map() | {number(), number()}, atom(), term()) :: boolean()
  def on_tile?(world, at, field, value), do: tile_data(world, at, field) == value

  @doc "The tile data `field` of the topmost tile under `at` (a thing or point) that gives it, or `nil`."
  @palette :value
  @spec tile_data(world(), map() | {number(), number()}, atom()) :: term()
  def tile_data(world, at, field), do: Scenes.tile_data(world, Scenes.point(world, at), field)

  @doc "Whether any player holds `action`."
  @palette :condition
  @spec held?(world(), atom()) :: boolean()
  def held?(world, action),
    do: Enum.any?(Map.values(world.players), &MapSet.member?(&1.held, action))

  @doc "Whether `player` holds `action`; `false` for no player."
  @palette :condition
  @spec held?(world(), map(), atom()) :: boolean()
  def held?(_world, nil, _action), do: false
  def held?(world, player, action), do: MapSet.member?(world.players[player.id].held, action)

  @doc "Where the first player points, `{x, y}` in tiles, or `nil`."
  @palette :value
  @spec pointer(world()) :: {number(), number()} | nil
  def pointer(world), do: world |> World.first_player() |> then(&(&1 && &1.aim))

  @doc "Whether the first player points at `thing`'s shapes."
  @palette :condition
  @spec pointer_over?(world(), map()) :: boolean()
  def pointer_over?(world, thing) do
    case pointer(world) do
      nil -> false
      point -> Shapes.contains?(world, thing, point)
    end
  end

  @doc "Whether the screen element `name` is shown."
  @palette :condition
  @spec element_shown?(world(), atom()) :: boolean()
  def element_shown?(world, name), do: ScreenView.shown?(world, name)

  @doc "Whether a conversation or a spoken line is on screen."
  @palette :condition
  @spec talking?(world()) :: boolean()
  def talking?(world), do: world.talk != nil

  @doc "The mood the music is in."
  @palette :value
  @spec mood(world()) :: atom() | nil
  def mood(world), do: Music.mood(world)

  @doc "The next note of the playable stem `stem` falling due within the timing window, `{beat, pitch}`, or `nil`."
  @palette :value
  @spec note_due(world(), atom()) :: {float(), term()} | nil
  def note_due(world, stem), do: Music.note_due(world, stem)

  @doc "Whether `player` pressed `action` this tick within the timing window of a note of `stem`."
  @palette :condition
  @spec pressed_on_note?(world(), map(), atom(), atom()) :: boolean()
  def pressed_on_note?(world, player, action, stem),
    do:
      MapSet.member?(world.players[player.id].pressed, action) and
        Music.note_due(world, stem) != nil
end
