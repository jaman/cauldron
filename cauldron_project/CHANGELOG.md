# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron.Project.Effects.colour/1` and `Cauldron.Project.Space3D.colour/1` are `color/1`, and the type `Cauldron.Project.Space3D.colour/0` is `color/0`.
  - Project code writes `color:` in place of `colour:` for art, lights, scenes and 3D levels, and `colors:` and `fog_color:` in place of `colours:` and `fog_colour:`.
  - A credit takes `license:` in place of `licence:`.
  - `use Cauldron.Song` and a soundtrack's bundle take `meter:` in place of `metre:`.

### Added

- `Cauldron.Credits`: the people and work a game is made with, as `credit group, what, source:, license:, terms:` lines; a project's `credits module` shows them as a page from the title (the project client's `pages/1`).
- `Cauldron.Scene3D`: a 3D level in the scene's own measures, for a `space: :three_d` scene or a plane scene's `:three_d` view (`scene_3d`): `floor` or `terrain` (open-world cells from a `Cauldron.OpenWorld.Store`, with ground kinds, water, things and cover), `sky` (with `fog` and `fog_color`), `block`, `prop`, `model` and `light`.
- `Cauldron.Project.Space3D`: a scene's 3D level built once and kept, with its walk grid. Things in a `space: :three_d` scene walk on it, and `height/2` is how high a thing stands, on the ground or on a block low enough to step on.
- `Cauldron.Project.Client.Scene3D`: a 3D view as a `:gpu` scene for every client: the level, the terrain's cells a few a frame nearest the eye first (`Cauldron.Project.Client.Scene3D.Terrain`), things of a kind with a model as that model (`Cauldron.Project.Client.Scene3D.Figures`) and every other thing as its art standing upright, lights, and the camera at the player's eye or behind them. The camera's aspect is left to the picture where its pixels are square.
- `Cauldron.Project.Figure`: a kind's model read once and kept, posed in the clip of its thing's animation. A kind's `model` takes `clips:` naming the model's own animations or glTF files moving the same skeleton, and `height:`, how tall it stands.
- The view's things carry `animation`, `since` and `playing`.
- `mix cauldron.models`: copies the models `priv/models.json` names out of an imachine library into `priv/models/`.
- `seat number, keys: [action: key]` in a project: the keys a further player on the same machine plays with. Project clients have the player option `players_here` (offered from one to the project's seats) and give the seats it asks for as `local_seats/1`; Emberwick's second seat plays with the arrows, Enter, `.` and `,`.
- `Cauldron.Project.Check.value/2`: a check's expression's value in a world.
- Recording edits `{:add_robot, name, skill}` and `{:remove_robot, name}`.
- `Cauldron.Project.Trace`: with the trace on, a world keeps what its last tick did — each rule that ran with what its trigger bound, its passes, its actions with their lines, how often it ran to its end and how long it took. `ran/1` lists the rules that ran to their end.
- `Cauldron.Project.Recording.from_play/5` records play in a running world; recordings keep a checksum per tick, and `differs_at/1` and `trace_at/2` give the first tick the current code differs at and what ran there. Restarts and scene changes noted in the replay play back with it.
- Recording checks written as rule expressions in the game's words (`Cauldron.Project.Check`), at `:end`, `:always` or a tick.
- A tile's `picture: {width, height}`: a picture of its own size for a sector map's walls, floors and ceilings; a plane map refuses such a tile.
- `Cauldron.Abilities.Walks`' `stride:`: the tiles one cycle of the walking animation covers, so the animation plays as fast as the thing covers ground. Every thing has an `:animation_rate`, how fast its animation plays.
- The value type `{:number, low, high}`, a number in a range; `Walks`' `speed` and `stride` use it.
- `Cauldron.Abilities.HasMass` and the project's `physics gravity:, iterations:`: things that move as rigid bodies against the scene's tiles, solid things and each other (`Cauldron.Project.Physics`).
- A tile legend entry `{tile, Kind, fields}` puts a thing of the kind in each of its cells, and `point:` makes the step inside them a scene point, so a door is one character of the map (`Cauldron.Scene.Cells`). A map's rows may be shorter than the scene, and a map may have fewer rows.
- A screen menu's `close:` actions close it with nothing picked.
- `sound name, bus:`, the soundtrack's `snapshot`, and scene zones' `ambience:` and `fade:`.
- Project clients put turning on `Q` and `E`, pictures or cells on `F2` and the next cell set on `F3`, where the project leaves those keys free.
- `Cauldron.Abilities.Walks` turns a thing walking by the player's eye to face where the player looks; the view's `me.eye` says so, and the client's scene then leaves the eye to the client.
- First release: games written as modules. The DSLs `Cauldron.Project`, `Cauldron.Kind`, `Cauldron.Family`, `Cauldron.Scene`, `Cauldron.Rules`, `Cauldron.Rules.Palette`, `Cauldron.Ability`, `Cauldron.Art`, `Cauldron.Tiles`, `Cauldron.Table`, `Cauldron.Sequence`, `Cauldron.Motion`, `Cauldron.Screen`, `Cauldron.Talk`, `Cauldron.Sounds`, `Cauldron.Song` and `Cauldron.Soundtrack`, each recording its declarations and raising `CompileError` at the line of a wrong one; rules compiled into functions; the built-in palette and abilities; and the runtime that plays a project as a `Cauldron.Game`, with plane, sector and 3D scenes, states, sequences, motions, screens, dialogue, saving, music moods and stingers.
- `Cauldron.Project.Client`: a project's client for every 2D front end.
- `Cauldron.Project.Assets.refresh/1` and `refresh_scenes/2`, `Cauldron.Project.Sectors.forget/1` and `Cauldron.Project.Things.adapt/2`: what the running game keeps from modules compiled again while it runs.
- `mix cauldron.project.check`: calls that differ between machines, and every recording's checks.

### Fixed

- A sectors scene's picture tile set is put in the atlas when no plane scene uses it.
- A recording written before a field existed reads with that field's default.
- A line said with `say` no longer stops the world when its time runs out.
- `Cauldron.Project.Recording.read!/1` reads a recording before the project's modules are loaded.
- A screen bar's filled part starts at the bar's edge, whatever its anchor.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.
- A world's timers, `every` countdowns, `later` blocks and `becomes` values are kept together in its `schedule`.
