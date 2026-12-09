defmodule Cauldron.Rules.Actions do
  @moduledoc """
  The built-in actions: what a rule's lines do to the world.

  Each takes the world first and returns it; a rule writes the call without the world
  (`destroy ember`). An action written as `name = action(...)` binds `name` to what the
  action gives back: `make` gives the new thing.

  | Group | Actions |
  | --- | --- |
  | Game | `set_game`, `add_game`, `reset_game`, `go_to_scene`, `restart_scene`, `end_round`, `start_timer`, `stop_timer`, `signal`, `group_on`, `group_off` |
  | Things | `make`, `destroy`, `move`, `step`, `set`, `add`, `face`, `show`, `hide`, `tint`, `set_ability`, `play_animation`, `show_frame`, `go_state` |
  | Motion | `tween`, `play_motion`, `stop_motion`, `follow_path` |
  | Effects | `burst`, `emit`, `stop_emitting`, `shake`, `hit_stop` |
  | Sound | `play_sound`, `stop_sound`, `set_mood`, `set_music`, `play_stinger`, `let_stem_sound`, `mute_stem` |
  | Screen | `show_element`, `hide_element`, `say` |
  | Story | `start_sequence`, `stop_sequence`, `converse`, `choose` |
  | Saving | `save_game`, `load_game`, `record_score` |
  | Players | `add_robot`, `set_player`, `add_player` |
  """

  use Cauldron.Rules.Palette

  alias Cauldron.Abilities.FollowsRoute
  alias Cauldron.Abilities.GridStep

  alias Cauldron.Project.{
    Effects,
    Motions,
    Music,
    Saving,
    Scenes,
    Sequences,
    States,
    Things,
    World
  }

  @typep world :: World.t()

  @doc "Sets globals: `set_game warmth: 0`."
  @palette :action
  @spec set_game(world(), keyword()) :: world()
  def set_game(world, values),
    do: %{world | game: Map.merge(world.game, Map.new(values)), result: nil}

  @doc "Adds to number globals: `add_game warmth: 1`."
  @palette :action
  @spec add_game(world(), keyword()) :: world()
  def add_game(world, amounts) do
    game =
      Enum.reduce(amounts, world.game, fn {name, amount}, game ->
        Map.update!(game, name, &(&1 + amount))
      end)

    %{world | game: game, result: nil}
  end

  @doc "Puts every global back to its default."
  @palette :action
  @spec reset_game(world()) :: world()
  def reset_game(world) do
    defaults = Map.new(world.project.__cauldron__(:project).globals, &{&1.name, &1.default})
    %{world | game: defaults, result: nil}
  end

  @doc "Goes to `scene` at the end of the tick; things whose kind persists go with it. Option `:at`, a point name where the players' things arrive."
  @palette :action
  @spec go_to_scene(world(), module(), keyword()) :: world()
  def go_to_scene(world, scene, opts \\ []), do: %{world | next_scene: {scene, opts}, result: nil}

  @doc "Starts the scene again at the end of the tick, its things as the scene places them."
  @palette :action
  @spec restart_scene(world()) :: world()
  def restart_scene(world), do: %{world | next_scene: {world.scene, restart: true}, result: nil}

  @doc ~s|Ends the round for every player: `end_round "The hearth went out", ["Best warmth 12"]`. The scene starts again when the players go on.|
  @palette :action
  @spec end_round(world(), String.t(), [String.t()]) :: world()
  def end_round(world, title, lines \\ []),
    do: %{world | outcome: %{title: title, lines: lines, next: :same_world}, result: nil}

  @doc "Starts a timer named `name` that runs out after `seconds`, firing `timer_done(name)`; a timer of that name already running starts again."
  @palette :action
  @spec start_timer(world(), atom(), number()) :: world()
  def start_timer(world, name, seconds),
    do: %{
      world
      | schedule: %{world.schedule | timers: Map.put(world.schedule.timers, name, seconds / 1)},
        result: nil
    }

  @doc "Stops a timer without it firing."
  @palette :action
  @spec stop_timer(world(), atom()) :: world()
  def stop_timer(world, name),
    do: %{
      world
      | schedule: %{world.schedule | timers: Map.delete(world.schedule.timers, name)},
        result: nil
    }

  @doc "Raises `signal(name)` for the rules, after this rule."
  @palette :action
  @spec signal(world(), atom()) :: world()
  def signal(world, name), do: %{world | signals: world.signals ++ [name], result: nil}

  @doc "Starts the rules of every group named `name`."
  @palette :action
  @spec group_on(world(), atom()) :: world()
  def group_on(world, name),
    do: %{world | groups_off: MapSet.delete(world.groups_off, name), result: nil}

  @doc "Stops the rules of every group named `name`."
  @palette :action
  @spec group_off(world(), atom()) :: world()
  def group_off(world, name),
    do: %{world | groups_off: MapSet.put(world.groups_off, name), result: nil}

  @doc "Makes a thing of `kind`: `make Ember, at: {4.5, 6.0}` (or a point's name, or another thing), any runtime key or property as an option. Gives the new thing."
  @palette :action
  @spec make(world(), module(), keyword()) :: world()
  def make(world, kind, fields \\ []) do
    fields = Map.new(fields)

    fields =
      if Map.has_key?(fields, :at),
        do: %{fields | at: Scenes.point(world, fields.at)},
        else: fields

    {thing, world} = Things.make(world, kind, fields)
    %{world | result: thing}
  end

  @doc "Destroys `thing`; `destroyed` fires before the next line."
  @palette :action
  @spec destroy(world(), map()) :: world()
  def destroy(world, thing), do: %{Things.destroy(world, thing) | result: nil}

  @doc "Puts `thing` at `to`, a point, a point name or another thing, or moves it `by` an offset: `move wisp, to: :gate` or `move wisp, by: {0, -1}`."
  @palette :action
  @spec move(world(), map(), keyword()) :: world()
  def move(world, thing, opts) do
    at =
      case {Keyword.get(opts, :to), Keyword.get(opts, :by)} do
        {nil, {dx, dy}} -> thing.at |> then(fn {x, y} -> {x + dx, y + dy} end)
        {to, _by} -> Scenes.point(world, to)
      end

    %{World.update_thing(world, thing.id, &%{&1 | at: at}) | result: nil}
  end

  @doc "Steps `thing` one cell in `direction` (`:up`, `:down`, `:left`, `:right`), as its `GridStep` ability moves."
  @palette :action
  @spec step(world(), map(), atom()) :: world()
  def step(world, thing, direction),
    do: %{GridStep.order(world, thing, direction) | result: nil}

  @doc "Sets `thing`'s properties or runtime keys: `set lantern, lit: true`."
  @palette :action
  @spec set(world(), map(), keyword()) :: world()
  def set(world, thing, values),
    do: %{World.update_thing(world, thing.id, &Map.merge(&1, Map.new(values))) | result: nil}

  @doc "Adds to `thing`'s number properties: `add keeper, carried: 1`."
  @palette :action
  @spec add(world(), map(), keyword()) :: world()
  def add(world, thing, amounts) do
    world =
      World.update_thing(world, thing.id, fn current ->
        Enum.reduce(amounts, current, fn {key, amount}, acc ->
          Map.update!(acc, key, &(&1 + amount))
        end)
      end)

    %{world | result: nil}
  end

  @doc "Turns `thing` to face `toward` (a thing or a point), or to a heading in radians."
  @palette :action
  @spec face(world(), map(), map() | {number(), number()} | number()) :: world()
  def face(world, thing, toward) do
    heading =
      case toward do
        %{at: {tx, ty}} -> heading_to(thing.at, {tx, ty})
        {tx, ty} -> heading_to(thing.at, {tx, ty})
        radians when is_number(radians) -> radians / 1
      end

    %{World.update_thing(world, thing.id, &%{&1 | heading: heading}) | result: nil}
  end

  @doc "Draws `thing` again."
  @palette :action
  @spec show(world(), map()) :: world()
  def show(world, thing), do: set(world, thing, visible: true)

  @doc "Stops drawing `thing`; it still touches and is touched."
  @palette :action
  @spec hide(world(), map()) :: world()
  def hide(world, thing), do: set(world, thing, visible: false)

  @doc "Draws `thing` in a named tint (`Cauldron.Project.Tints`): `tint wisp, :bright`; `nil` for none."
  @palette :action
  @spec tint(world(), map(), atom() | nil) :: world()
  def tint(world, thing, name), do: set(world, thing, tint: name)

  @doc "Changes settings of `thing`'s ability `name` (its short name) while it runs: `set_ability wisp, :steers, mode: :flee`."
  @palette :action
  @spec set_ability(world(), map(), atom(), keyword()) :: world()
  def set_ability(world, thing, name, settings) do
    world =
      World.update_thing(world, thing.id, fn current ->
        update_in(current, [:abilities, name], &Map.merge(&1, Map.new(settings)))
      end)

    %{world | result: nil}
  end

  @doc "Plays `animation` of `thing`'s look from its first frame."
  @palette :action
  @spec play_animation(world(), map(), atom()) :: world()
  def play_animation(world, thing, animation),
    do: set(world, thing, animation: animation, frame: 0, since: 0.0, playing: true)

  @doc "Shows frame `index` of `thing`'s animation and stops it there."
  @palette :action
  @spec show_frame(world(), map(), non_neg_integer()) :: world()
  def show_frame(world, thing, index), do: set(world, thing, frame: index, playing: false)

  @doc "Puts `thing` in `state` of its kind's state graph, running the leaving and entering lines."
  @palette :action
  @spec go_state(world(), map(), atom()) :: world()
  def go_state(world, thing, state),
    do: %{States.go(world, thing, state) | result: nil}

  @doc "Moves a number, point or color of `thing` to `to` over `seconds` along an easing curve (`Cauldron.Ease`)."
  @palette :action
  @spec tween(world(), map(), atom(), term(), number(), atom()) :: world()
  def tween(world, thing, key, to, seconds, curve \\ :linear),
    do: %{Motions.tween(world, thing, key, to, seconds, curve) | result: nil}

  @doc "Plays a motion (`Cauldron.Motion`) from its start, on `thing` or on the scene."
  @palette :action
  @spec play_motion(world(), module(), map() | nil) :: world()
  def play_motion(world, motion, thing \\ nil),
    do: %{Motions.play(world, motion, thing) | result: nil}

  @doc "Stops a motion where it is."
  @palette :action
  @spec stop_motion(world(), module()) :: world()
  def stop_motion(world, motion), do: %{Motions.stop(world, motion) | result: nil}

  @doc "Sends `thing` along the scene's path `path` at `speed` tiles a second, as its `FollowsRoute` ability moves."
  @palette :action
  @spec follow_path(world(), map(), atom(), number()) :: world()
  def follow_path(world, thing, path, speed),
    do: %{
      FollowsRoute.send(world, thing, Scenes.path(world, path), speed)
      | result: nil
    }

  @doc "A burst of particles at a thing or point: `burst ember, count: 12, color: \"#ffb040\"`."
  @palette :action
  @spec burst(world(), map() | {number(), number()}, keyword()) :: world()
  def burst(world, at, opts \\ []),
    do: %{Effects.burst(world, Scenes.point(world, at), opts) | result: nil}

  @doc "Starts a stream of particles from `thing`, kept up until `stop_emitting`."
  @palette :action
  @spec emit(world(), map(), keyword()) :: world()
  def emit(world, thing, opts \\ []), do: %{Effects.emit(world, thing, opts) | result: nil}

  @doc "Stops `thing`'s stream of particles."
  @palette :action
  @spec stop_emitting(world(), map()) :: world()
  def stop_emitting(world, thing), do: %{Effects.stop_emitting(world, thing) | result: nil}

  @doc "Shakes the players' views by `tiles` for `seconds`."
  @palette :action
  @spec shake(world(), number(), number()) :: world()
  def shake(world, tiles, seconds), do: %{Effects.shake(world, tiles, seconds) | result: nil}

  @doc "Holds the world still for `seconds`: no abilities step and no time passes for things, as a blow lands."
  @palette :action
  @spec hit_stop(world(), number()) :: world()
  def hit_stop(world, seconds), do: %{Effects.hit_stop(world, seconds) | result: nil}

  @doc """
  Plays sound `name`, at a thing or point (`at:`) so it is placed in the world. With
  `key:`, the sound keeps sounding under that key until `stop_sound` or another sound
  under the key; `loop: true` repeats it.
  """
  @palette :action
  @spec play_sound(world(), atom(), keyword()) :: world()
  def play_sound(world, name, opts \\ []) do
    at = if found = Keyword.get(opts, :at), do: Scenes.point(world, found)

    event =
      case {Keyword.get(opts, :key), at} do
        {nil, nil} -> name
        {nil, at} -> {name, at}
        {key, at} -> Cauldron.Audio.keyed(key, name, at, loop: Keyword.get(opts, :loop, false))
      end

    %{World.event(world, event) | result: nil}
  end

  @doc "Lets the sound kept under `key` go."
  @palette :action
  @spec stop_sound(world(), term()) :: world()
  def stop_sound(world, key), do: %{World.event(world, Cauldron.Audio.stopped(key)) | result: nil}

  @doc "Changes the music to `mood`, as the soundtrack's transitions say."
  @palette :action
  @spec set_mood(world(), atom()) :: world()
  def set_mood(world, mood), do: %{Music.set_mood(world, mood) | result: nil}

  @doc "Sets the soundtrack parameter `name` to `value`, from 0 to 1."
  @palette :action
  @spec set_music(world(), atom(), number()) :: world()
  def set_music(world, name, value), do: %{Music.set_parameter(world, name, value) | result: nil}

  @doc "Plays the soundtrack's stinger `name` over the music."
  @palette :action
  @spec play_stinger(world(), atom()) :: world()
  def play_stinger(world, name), do: %{Music.stinger(world, name) | result: nil}

  @doc "Lets the playable stem `stem` sound from now, as a hit does in a rhythm game."
  @palette :action
  @spec let_stem_sound(world(), atom()) :: world()
  def let_stem_sound(world, stem), do: %{Music.stem(world, stem, true) | result: nil}

  @doc "Mutes the playable stem `stem` from now, as a miss does."
  @palette :action
  @spec mute_stem(world(), atom()) :: world()
  def mute_stem(world, stem), do: %{Music.stem(world, stem, false) | result: nil}

  @doc "Shows the screen element `name`."
  @palette :action
  @spec show_element(world(), atom()) :: world()
  def show_element(world, name) do
    screen = %{
      shown: MapSet.put(world.screen.shown, name),
      hidden: MapSet.delete(world.screen.hidden, name)
    }

    %{world | screen: screen, result: nil}
  end

  @doc "Hides the screen element `name`."
  @palette :action
  @spec hide_element(world(), atom()) :: world()
  def hide_element(world, name) do
    screen = %{
      hidden: MapSet.put(world.screen.hidden, name),
      shown: MapSet.delete(world.screen.shown, name)
    }

    %{world | screen: screen, result: nil}
  end

  @doc "Shows `text` spoken by `thing` in the screen's dialogue element for `seconds`."
  @palette :action
  @spec say(world(), map() | nil, String.t(), number()) :: world()
  def say(world, thing, text, seconds \\ 3.0),
    do: %{
      world
      | talk: Sequences.spoken(world, thing && thing.id, text, world.time + seconds),
        result: nil
    }

  @doc "Starts a sequence (`Cauldron.Sequence`), on `thing` or on the scene."
  @palette :action
  @spec start_sequence(world(), module(), map() | nil) :: world()
  def start_sequence(world, sequence, thing \\ nil),
    do: %{Sequences.start(world, sequence, thing) | result: nil}

  @doc "Stops a running sequence where it is."
  @palette :action
  @spec stop_sequence(world(), module()) :: world()
  def stop_sequence(world, sequence), do: %{Sequences.stop(world, sequence) | result: nil}

  @doc "Runs a conversation (`Cauldron.Talk`) from its first line, or from `line`."
  @palette :action
  @spec converse(world(), module(), atom() | nil) :: world()
  def converse(world, talk, line \\ nil),
    do: %{Sequences.converse(world, talk, line) | result: nil}

  @doc "Picks option `number` (from 1) of the conversation's choice on screen, as the player's choose key does."
  @palette :action
  @spec choose(world(), pos_integer()) :: world()
  def choose(world, number), do: %{Sequences.choose(world, number) | result: nil}

  @doc "Saves the game in `slot`: the saved globals, the scene and its things, running sequences and the music."
  @palette :action
  @spec save_game(world(), atom()) :: world()
  def save_game(world, slot \\ :auto), do: %{Saving.save(world, slot) | result: nil}

  @doc "Loads the game saved in `slot`, at the end of the tick; nothing happens when there is none."
  @palette :action
  @spec load_game(world(), atom()) :: world()
  def load_game(world, slot \\ :auto), do: %{Saving.load(world, slot) | result: nil}

  @doc "Records `score` for `player` (or the first player) on the project's board, keeping the best."
  @palette :action
  @spec record_score(world(), number(), map() | nil) :: world()
  def record_score(world, score, player \\ nil),
    do: %{Saving.record_score(world, score, player) | result: nil}

  @doc "Adds a computer player named `name` at `skill` (`Cauldron.Robot`)."
  @palette :action
  @spec add_robot(world(), String.t(), number()) :: world()
  def add_robot(world, name, skill \\ 0.5),
    do: %{Things.add_robot(world, name, skill) | result: nil}

  @doc "Sets a player's own globals: `set_player player, role: :lantern`."
  @palette :action
  @spec set_player(world(), map(), keyword()) :: world()
  def set_player(world, player, values) do
    players =
      Map.update!(
        world.players,
        player.id,
        &%{&1 | globals: Map.merge(&1.globals, Map.new(values))}
      )

    %{world | players: players, result: nil}
  end

  @doc "Adds to a player's own number globals."
  @palette :action
  @spec add_player(world(), map(), keyword()) :: world()
  def add_player(world, player, amounts) do
    update = fn globals ->
      Enum.reduce(amounts, globals, fn {k, v}, acc -> Map.update!(acc, k, &(&1 + v)) end)
    end

    players = Map.update!(world.players, player.id, &%{&1 | globals: update.(&1.globals)})
    %{world | players: players, result: nil}
  end

  defp heading_to({x, y}, {tx, ty}), do: Cauldron.Math.atan2(ty - y, tx - x)
end
