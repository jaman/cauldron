# Cauldron Project

Cauldron games written as modules: a project, kinds of thing, scenes, rules, art, tiles,
tables, screens, dialogue, sequences, motions, sound effects, songs and a soundtrack. The
package also holds the runtime that plays them. A project module is a `Cauldron.Game`, so
every Cauldron front end plays it: the terminal, the browser, the desktop window and ssh.

Each module states what it is with its `use` line and declares what it holds with calls.
A wrong declaration is a `CompileError` at its own file and line. Rules are compiled into
functions; nothing is interpreted while the game runs. Randomness comes only from the
world's `Cauldron.Rng`, so a game plays the same on every machine. Hearth, Cauldron's
editor ([`cauldron_hearth`](../cauldron_hearth)), reads and edits these same modules.

## Installation

```elixir
def deps do
  [
    {:cauldron_project, "~> 0.4.0"}
  ]
end
```

Import the DSL's formatter settings in `.formatter.exs`, so declarations format without
parentheses:

```elixir
[import_deps: [:cauldron_project], inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"]]
```

## A game

The project: players, actions, collision layers, globals, and the modules it is made of.

```elixir
defmodule Emberwick do
  use Cauldron.Project, name: "Emberwick", tick: 30, start: Emberwick.Square

  players 4, seats: 2
  action :up, keys: [:up, :w], pad: :dpad_up
  action :use, keys: [:" ", :e], pad: :a

  collision_layers [:keeper, :hearth, :items]
  meets :keeper, [:hearth, :items]

  global :warmth, :integer, 5

  art Emberwick.Art
  sounds Emberwick.Sounds
end
```

A kind of thing, with its look, its collision layers, its abilities and its properties:

```elixir
defmodule Emberwick.Keeper do
  use Cauldron.Kind

  look :keeper
  layers [:keeper]
  ability Cauldron.Abilities.Walks, speed: 4.0
  property :carrying, :boolean, false
  per_player true
end
```

A scene, in tiles: its size, its points, a tile layer drawn as a map, and the things it
places:

```elixir
defmodule Emberwick.Square do
  use Cauldron.Scene, space: :plane

  size {48, 36}
  point :start, {24.0, 20.6}

  layer :ground do
    tiles Emberwick.Tiles, legend: [g: :grass, c: :cobble], map: """
    ggggcccc
    ggggcccc
    """
  end

  layer :play do
    thing Emberwick.Hearth, at: {24.0, 18.0}
  end

  rules Emberwick.Rules
end
```

Rules: a trigger, the things it binds, filters, and what happens:

```elixir
defmodule Emberwick.Rules do
  use Cauldron.Rules

  alias Emberwick.{Ember, Hearth, Keeper}

  rule "pick up an ember" do
    on touch_starts(keeper <- Keeper, ember <- Ember)
    where not keeper.carrying
    set keeper, carrying: true
    destroy ember
    play_sound :crackle, at: keeper
  end

  rule "feed the hearth" do
    on touch_starts(keeper <- Keeper, hearth <- Hearth)
    where keeper.carrying
    set keeper, carrying: false
    add_game warmth: 1
  end
end
```

The client every 2D front end draws the project with:

```elixir
defmodule Emberwick.Client do
  use Cauldron.Project.Client, project: Emberwick
end
```

`examples/games/emberwick` in `cauldron_examples` is a whole game made this way.

## What is in it

| Area | Modules |
| --- | --- |
| The project | `Cauldron.Project`, `Cauldron.Project.Client`, `Cauldron.Project.Type` |
| Things and scenes | `Cauldron.Kind`, `Cauldron.Family`, `Cauldron.Scene`, `Cauldron.Thing` |
| Rules | `Cauldron.Rules`, `Cauldron.Rules.Palette`, the built-in actions (`Cauldron.Rules.Actions`) and values (`Cauldron.Rules.Values`) |
| Abilities | `Cauldron.Ability` and the built-ins under `Cauldron.Abilities` (walking, platform bodies, grid steps, shooting, striking, seeing, steering, routes, orbits and the rest) |
| Content | `Cauldron.Art` (frames, origins, points and collision shapes), `Cauldron.Tiles`, `Cauldron.Table`, `Cauldron.Talk` |
| Story and time | `Cauldron.Sequence`, `Cauldron.Motion` |
| Screens | `Cauldron.Screen` |
| Sound and music | `Cauldron.Sounds`, `Cauldron.Song`, `Cauldron.Soundtrack` |
| The runtime | `Cauldron.Project.Runtime` and the modules under `Cauldron.Project` |

`mix cauldron.project.check` finds calls that would differ between machines and runs every
recording under `test/recordings`, failing at the first tick that no longer matches.

## License

AGPL-3.0-only, with a commercial license for anyone who cannot publish their source: see
`LICENSE` and `COMMERCIAL.md`.
