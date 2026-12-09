# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron2D.Field.centre/1` is `center/1`.
  - `Cauldron2D.Picture.recolour/2` is `recolor/2`.
  - `Cauldron2D.Projection.Lighting.Pass.colours/2` is `colors/2`.
  - `Cauldron2D.Projection.Lighting.World.storeys/3` is `stories/3`, and the `:storeys` field is `:stories`.
  - The `:colour` option and field (`Cauldron2D.Art`, `Cauldron2D.Projection.Light`, volumes) is `:color`, and `:colours` (`Cauldron2D.Menu.Layout`, glyph lighting) is `:colors`.
  - The `:centre` anchor is `:center`.
  - `Cauldron2D.Grid.Path`'s `:neighbours` is `:neighbors`.
  - An `atlas.txt` derivation's `colour` and `recolour` operations are `color` and `recolor`.

### Added

- `Cauldron2D.Sectors.Wad`: Doom-format levels read from a WAD (things, vertices, lines, sides and sectors), and the wall textures and flats they name, composed from their patches in the WAD's palette.
- `Cauldron2D.Map.Ldtk` reads the project's tilesets, the tileset of each tile layer, and the names of each IntGrid layer's values.
- `Cauldron2D.Map.Tiled` reads each tileset's tile size, margin, spacing and tiles' properties, and `read/1` reads external `.tsx` and `.tsj` tilesets from beside the map.
- `Cauldron2D.Physics`: rigid bodies of circles, boxes and convex polygons that fall, collide, bounce, rub, turn, rest and hang from hinge, rod and rope joints, with resting groups that sleep and one-way static bodies. Contacts are found a few `:slop`s early so bodies close no more than the gap between them, overlap is pushed apart without changing velocities, and a body moving more than half its thickness in a step stops where it first meets a static or kinematic body (`Cauldron2D.Physics.Sweep`, `Cauldron2D.Physics.Collide.separation/2`).
- `Cauldron2D.Client.Look`: `:turn_speed`, `turns_while_held?/1` and `held_turn/3`, so a turn key turns first person and mode 7 smoothly while it is held; `steered/2` marks their input `looking: true`.
- `Cauldron2D.Screen` fills take options (`:anchor`, `:pivot`, `:alpha`), as every other item does.
- `Cauldron2D.Shape` circles, capsules and polygons (`circle/2`, `capsule/3`, `polygon/1`), a polygon split into convex parts (`Cauldron2D.Shape.Polygon`); `Cauldron2D.Overlap` tests every pair of forms, by geometry when neither has a mask.
- `Cauldron2D.Shape.Trace`: the outline of a picture's opaque pixels as a polygon, simplified to a tolerance. `Cauldron2D.Shape.Fit`: the box, circle or capsule that fits them.
- `Cauldron2D.Shape.Move`: a body's shapes moved against solid shapes and per-tile shapes, sliding along what stops them, with one-way sides.
- `Cauldron2D.Art`: an art's pictures, poses and frames read from `.pic` and `.png` files, and the atlas built from them.
- `Cauldron2D.Camera.Follow`: following a point with a deadzone, within bounds, looking ahead along its motion.
- Walking, steering, routes, bodies and projectile patterns use `Cauldron.Math`, so they move the same on every machine.
- Eight facings for movers: an art with `front_side` and `back_side` poses (three-quarter views) shows eight directions in every projection, and `side_left`, `front_side_left` and `back_side_left` replace the mirrored pictures of an art that is not the same both ways. `Cauldron2D.Atlas.Facing` chooses the pose, `Cauldron2D.Atlas.facing/5` and `Cauldron2D.Draw.pose/3` choose among an art's own poses, and `atlas.txt` names the new poses. An art with front, back and side poses only is drawn as before.
- `recolor KEYS COLOR` in `atlas.txt` derivations (from `Linocut.Derive`).
- Lighting in every projection and in the glyph modes: `Cauldron2D.Projection.Lighting` and `Cauldron2D.Projection.Light`, taken as `:lighting` by `Cauldron2D.Surface.compose/4`, `Projection.Iso`, `Projection.Oblique`, `Projection.Mode7`, `Projection.FirstPerson` and `Projection.Glyphs`, and as a scene's `:lighting` by `Cauldron2D.Draw`. A light has a place, a height in stories, a color, a reach and a falloff; standing arts cast shadows. Lights that stay put are baked per tile into the atlas's cache, lights that move are worked out per pixel in C (`c_src/light_nif.c`), and an Elixir copy of the same arithmetic is used where the library did not build. The ambient light is one color or a function of a tile.
- `Cauldron2D.Surface.compose/4` takes `:origin` and `:cell`, the world the rows sit in, which lighting reads.
- `Cauldron2D.Projection.Reveal`, taken as `:reveal` by `Projection.Iso` and `Projection.Oblique` and as a scene's `:reveal` by `Cauldron2D.Draw`: a mover marked `%{reveal: true}` in its fourth element, or every mover, stays in sight behind walls as a silhouette, a ghost, the walls fading, or the walls cut away; what counts as hiding it (walls, and other figures) is a setting.
- A compositor in C (`c_src/canvas_nif.c`, `Cauldron2D.Projection.Canvas.Native`): a canvas made `Canvas.deferred/1` keeps what is painted on it and lays it all down at once when read or `Canvas.settled/2`; `Canvas.paint/4` mixes a stamp in at an opacity, or as one see-through layer with `{:veil, opacity}`. The isometric and oblique views paint this way, about three times as fast.

- First person draws in C (`c_src/first_person_nif.c`, `Cauldron2D.Projection.FirstPerson.Native`): the rays, walls, tops, figures, floor and sky of every pixel, through a grid of the cells in view built once a picture; the Elixir drawing stays where the library did not build, and `native: false` asks for it. About fifteen times as fast unlit.

### Fixed

- A screen fill or box with no width or no height draws nothing instead of raising.
- `Cauldron2D.Surface` passes over labels and movers with empty pictures in text mode instead of raising, which ended a terminal session drawing in cells.
- First person draws a story that lies wholly below the eye; with an eye higher than a story the lower stories of a wall were left out and a wall lower than the eye was not drawn at all. A wall lower than the eye shows its top.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.
- `Cauldron2D.Surface.compose/4` draws labels after volumes, as the isometric and oblique views do, so a volume no longer tints a label.
- `Cauldron2D.Projection.Ground.rows/1` takes `levels: 0` for a plane with no fade.
- Projections take a mover as `{art, {x, y}, heading, opts}` as well; `Cauldron2D.Draw` passes a scene's movers on with their options, and `Draw.posed_movers/1` is gone.
- A stamp carries `:packed`, its runs as the C compositor reads them.

## [0.4.0]

### Changed

- `Cauldron2D.Native`, the folder of the compiled NIFs, is `Cauldron2D.Nifs`; `Cauldron2D.Native` names the modules of `cauldron_2d_native`.

### Added

- `Cauldron2D.Draw.props/4` passes a scene's `:gpu` and `:gpu_size` on, for a drawer that sends 3D scenes.
- Picture modules for games, so a game needs no other package: `Cauldron2D.Picture` (sprites as text, headings, `.png` and `.pic` files, flips, turns, tints, scaling, frames), `Cauldron2D.Shapes` (lines, rectangles, circles, polygons), `Cauldron2D.Raster` (a picture's pixels) and `Cauldron2D.Font` (an atlas's pixel fonts); `Cauldron2D.Palette.names/0`. The atlas manifest's docs list the derivation operations.

### Breaking changes

- Licensed under AGPL-3.0-only from this release; earlier releases were MIT. A game or
  service that uses it and does not publish its source needs a commercial license: see
  `COMMERCIAL.md`. `linocut` and `quake_c` stay MIT.
- The parts of the engine with no way of drawing moved to the new `cauldron_core` package, under `Cauldron.*`: games and worlds (`Cauldron.Game`, `Cauldron.World`, `Cauldron.Worlds`, `Cauldron.Player`, `Cauldron.Robot`, `Cauldron.Replay`, `Cauldron.Test`), play across machines, input, menus, the shared client modules (`Cauldron.Client.*`), sound, saving and the game-state helpers. `Cauldron2D.X` for any of them is now `Cauldron.X`. Tile worlds, atlases, drawing, projections, maps, grids, sectors and 2D bodies stay here.
- The shared client contract is `Cauldron.Client.Game`, with a new required `view/0`. `Cauldron2D.Client.Game` is now the 2D contract over it: a game writes `use Cauldron2D.Client.Game` (a game that declared `@behaviour Cauldron2D.Client.Game` writes the `use` instead), which names the 2D view, `Cauldron2D.Client.View`, and declares `atlas/0`.
- `Cauldron2D.Client.Look.given/4` is `Cauldron.Client.View.given/4`.
- `Cauldron.Client.Hud.color/2` takes the lookup for named colors: `&Cauldron2D.Palette.rgb/1`.
- `config :cauldron_2d, sweeper:` and `beacon_port:` are `config :cauldron_core, ...`.

### Added

- `Cauldron2D.Client.View`, the `Cauldron.Client.View` of a 2D game; `Cauldron2D.Palette`, the color names the 2D front ends draw.
- `Cauldron.Client.Stage.rest/1` and `wake/1`: the player stepped away from the client and came back. `rest/1` opens the game's menu unless it is open (pausing a world of the player's own), or pauses a game without a menu; `wake/1` resumes a game without a menu.
- A `static` target in the Makefile builds the NIFs as static archives for `cauldron_mobile`.

- `Cauldron.Menu.pad?/1`: whether the last key came from a controller. A confirm prompt opened from a controller reads `A YES  B NO` instead of `Y / N`.

### Fixed

- A press that begins and ends between two of a world's steps counts for one step (`Cauldron.World.Pending`); a quick tap on a phone's on-screen button was lost.

- A controller's `A`, d-pad and `B` (`{:key, key, [:pad]}`) work menus and fronts again: `Cauldron.Input.spec_of/1` no longer treats the `:pad` marker as a modifier.

### Breaking changes

- `Cauldron.Client.Game`'s optional `map/1` callback and the `static_map/2` function are
  removed. No front end draws a static layer any more: every front end draws the scene
  from `scene/1` (or `scene/2`) with `Cauldron2D.Draw`. Delete a game's `map/1`.

### Added

- `Cauldron2D.Draw`: a scene drawn as one picture — the world from the atlas in its
  projection, parallax layers, movers, labels, volumes, and the `:screen` and
  `:outlines` over them. It is the renderer of every front end: the terminal's
  `Cauldron2D.Drafter.Surface`, the desktop window and the browser all draw through it.
- The client modules every front end shares, under `Cauldron2D.Client`: `Look` (the
  view and how input turns with it), `Keys` (the client's own keys and controller
  buttons), `Menus` (the game's own menu), `Start` (where a client starts), `Fronts` (the
  game's own title and summary), `Stage` (a player's client-side state in a world, for a
  client run in Elixir), `Controls` (what a player holds, from raw key, mouse and
  controller events), `Party` (the players on one machine and which controller plays
  whom), `Seats` (the further players on one machine) and `Controllers` (controllers by
  name, and which player each plays).
- `Cauldron.Chat`, started by the `:cauldron_2d` application: rooms `:lobby` and
  `{:world, id}` that a terminal, a desktop and a browser share. It replaces
  `Cauldron2D.Drafter.Chat`.
- `Cauldron.Client.Game.player_label/2` (how a player's id is written in a lobby and a
  chat line), `frame_rates/1` (the frame rates a settings screen offers) and `padmap/3`
  (the game's `padmap/1`, or the default map passing over the buttons the client keeps).
- `Cauldron.Client.Game`'s moduledoc lists which front end reads which callback.
- `use Cauldron.Client.Game`: overridable `toggles/0`, `hud/1`, `listener/1`,
  `sounds/0`, `music/0`, `cue/2`, and `scene/1` from the game's `scene/2`.
- `Cauldron.Launch`: one order for a run's settings — the option given, the game's saved
  launch values, the environment, application config, the default.
- Gameplay modules: `Projectiles`, `Projectiles.Pattern`, `Box`, `BoxBody`, `Jump`,
  `Presses`, `Walk`, `Moves`, `Impact`, `Effects`, `Timers`, `Scores`, `Steering`, `Ease`,
  `Tween`, `Grid.Ray`, `Particles.Emitter`, `Map.Tiled` and `Map.Ldtk`; camera bounds
  and a deadzone in `Camera` and `Camera.Follow`; `States` counted in seconds; a scene's
  `:outlines`.
- `Cauldron.Menu` and `Cauldron.Menu.Item`: how a game's menu behaves — pages, the cursor,
  toggles, choices, sliders, key binding, typed text, yes/no prompts — with nothing about
  how it looks; it answers `open_menu/1` and `menu_event/3` as they are.
- `Cauldron2D.Menu.Layout`: a menu as screen items in the game's own fonts, panel, cursor and
  colors.
- `Cauldron2D.Screen` and a scene's `:screen`: art, text, nine-slice panels, bars and fills
  fixed to the pane by anchor and pivot, for huds, menus and titles.
- `Cauldron.Front` and the client's `fronts/1`: a title or summary the game draws and runs
  itself, the client keeping the moves between screens.
- Pixel fonts on the atlas: `Atlas.put_font/3`, `font!/2`, `white_font!/2`, and
  `Atlas.load/3`'s `:fonts`.
- `Surface.sprite_rgba/5` takes a tint.
- `Cauldron.Audio.Recording`: WAV files read as `%{rate:, channels:, pcm:}`.
- A music layer can be a recording at any rate and channels,
  `{:pcm, pcm, rate, channels}`, fitted to the stage's.
- A game's `audio/0` can set the stage's `:rate`.
- `Parallax.panorama/1` takes `cover: true`: the picture enlarged by whole pixels to fill
  the pane's height, for a sky behind everything.

### Fixed

- Music recorded at a rate other than the stage's no longer plays slow and flat: a
  recording given with its rate is fitted to the stage's.

## [0.3.4]

### Changed

- No changes in this package; released with the rest of the cauldron packages.

## [0.3.3]

### Changed

- No changes in this package; released with the rest of the cauldron packages.

## [0.3.2]

### Changed

- No changes in this package; released with the rest of the cauldron packages.

## [0.3.1]

### Changed

- No changes in this package; released with the rest of the cauldron packages.

## [0.3.0]

### Added

* `Cauldron2D.World`'s `:rollback`: a follower that plays the host's game with rollback
  (`Cauldron2D.World.Rollback`), each world on its own clock, its own players' input
  stamped a few frames ahead and frames run again when the other's arrives late.
* `Cauldron2D.Link`: two worlds playing with rollback over one TCP connection, without
  BEAM distribution: `listen/2`, `port/1`, `connect/3`, `ping/3`, `close/1` and `drop/1`.
  A world follows one with `follow: {:link, address, port}`.
* `Cauldron2D.World`'s `:join_props`, added to every join a follower sends its host,
  and `round_trip` added to them by a world playing with rollback.
* `Cauldron2D.Game`'s optional `input_delay/1`: the frames a world playing with rollback
  stamps its players' input ahead, changed while it plays.
* `Cauldron2D.Beacon` calls with fields (`put/2`), which `Cauldron2D.Beacon.Listener`
  keeps by their `"id"`; `Cauldron2D.Input.keymap/1`.

## [0.2.6]

### Added

* `Cauldron2D.World`'s `:follow`: a world on this machine or another that runs a host
  world's game on its own copy of the state. The host sends it, after each tick, the
  joins, leaves and input it applied and the steps it ran, with a checksum every 60
  steps (`Cauldron2D.World.Lockstep`); the follower's players' joins, leaves and input
  go to the host. Only those cross between machines, never views. A follower that falls
  out of step takes the host's state again, and stops when the host does.
* `Cauldron2D.Game`'s optional `export/1`, `restore/1` and `checksum/1`: what a follower
  starts from, how its machine fills it in, and what host and follower compare.
* `Cauldron2D.World.start/1`, a world not linked to the caller.

### Removed

* `Cauldron2D.Client.Game.received/3`.

## [0.2.5]

### Added

* `Cauldron2D.Client.Game.received/3`
, optional: a game's view of each frame's view and
  events, keeping what it learns between frames, for a world that sends a client part of
  what it shows as operations.

## [0.2.4]

### Fixed

* `Cauldron2D.Ledger.Lock` finds the holder with `tasklist` on Windows and `ps` on Unix,
  where it ran `kill`, which Windows lacks, so a lock left by a crash stopped the ledger
  from starting there. A lock whose process id now belongs to a program other than an
  Erlang VM counts as free.
* `Cauldron2D.Distribution.join/3` names the joining node at this machine's address on
  the host's network (`address_toward/1`, new), not the first private address, which on
  Windows could be a VPN's.
* `Cauldron2D.Distribution` starts `epmd` on Windows when none answers, through a
  short-lived `erl -sname` whose launcher starts it detached, so it outlives the game and
  its console; it waits for `epmd` to answer before starting the node. Starting it while
  one runs changes nothing.

## [0.2.3]

### Fixed

* On Windows the NIFs are built into `priv/native/<system architecture>`, where they are loaded from, instead of `priv/`.

## [0.2.0]

### Breaking changes

* `Cauldron2D.Grid.Coarse` routes through regions of open tiles instead of whole
  blocks: a path is tile centers ending at the goal point, placed continuously across
  a wrapping grid's edges, and covers the next `:ahead` regions (default 3) of a longer
  way. `find/4` takes options (`:ahead`) where it took a search limit, `:block` defaults
  to 8, and `passable?/2`, `block_of/2` and `center/2` are gone. `waypoint/4` takes the
  body's radius (default 0.0) and looks at the first 16 points.
* `Cauldron2D.Arenas`, `Arenas.Table`, `Arenas.OnDemand` and `Arenas.Sweeper` are now
  `Cauldron2D.Worlds`, `Worlds.Table`, `Worlds.OnDemand` and `Worlds.Sweeper`, with the
  same functions. Rename the module in every call.
* The registry and supervisor the worlds run under are `Cauldron2D.Worlds.Registry` and
  `Cauldron2D.Worlds.Supervisor`. A world's own supervisor is registered under
  `Worlds.via({:supervisor, id})`, not `{:arena, id}`.
* `Cauldron2D.Worlds.start/1` returns `{:error, :unknown_world}` for an unregistered id
  (was `:unknown_arena`).
* `Cauldron2D.Client.Game` callback `arenas/1` is now `worlds/1`, and the `arena()` type
  is `world()`. Rename the callback; the entries keep the same keys.
* `arena/3` in `Cauldron2D.Client.Game` is now `Cauldron2D.Client.Game.world/3`.
* The screen a world is played on is `:play`, not `:arena`: `cue(view, :play)` and
  `cue(view, {:static, :play})`, and `:play` in the `screen()` type.
* `outcome/1`'s `:next` is `:next_world` or `:same_world` (was `:next_arena` or
  `:same_arena`).
* `arenas/0` in `Cauldron2D.Stats` is now `Cauldron2D.Stats.worlds/0`, and its `arena()` type
  is `world()`.
* `Cauldron2D.Ledger.board/4` narrows to one world with `world:` (was `arena:`); an
  `arena:` option is ignored.
* `Cauldron2D.Ledger.record/4` stores the world's name on a row as `:label` (was
  `:arena`), so a `forget/2` predicate reads `row.label`. Rows recorded before still
  match `board/4`'s `world:`.
* `Cauldron2D.Ledger.Recorder` takes `:label` for the name results are kept under;
  `:arena` is still read when `:label` is absent.

### Added

* `Cauldron2D.Grid.Coarse.reachable?/3` and `spots/1`, and
  `Cauldron2D.Grid.Coarse.Space`, which measures positions across joined edges.
* A host is named `<name>@cauldron.host`, a name tied to none of its addresses, and
  `Cauldron2D.Distribution.join/3` points that name at the address given in its own
  host table, so a host is joined through any of its addresses (its home network's, a
  VPN's, `127.0.0.1` from the same machine).
* `Cauldron2D.Distribution.addresses/0`: every address of the machine's interfaces,
  private networks first and physical interfaces before virtual ones (a VPN's, a virtual
  machine's bridge). `address/0` is its first, so a host names itself on its home
  network rather than on whichever interface the system lists first.

* A player can ask for fewer frames than the world ticks: `Cauldron2D.World.join/4`'s
  `:frames` takes a number a second, and `Cauldron2D.World.frames/3`
  (`Cauldron2D.Player.frames/3`) changes it. The world builds a view only for a frame it
  sends, and each frame carries the events of every step since the last.

* `Cauldron2D.Distribution.join/3` says why a join failed: `:bad_address`,
  `:unreachable` (nothing answers at the address), `:not_hosting` (no such node there) or
  `:refused` (the node refused the code), where it said `:unreachable` for all.
* `Cauldron2D.Client.Game`: an `ask` of `{:menu, arg}` and the optional `open_menu/2`
  callback, so a world can ask a client to open a particular menu of the game's.
* `Cauldron2D.Audio.keyed/4` takes `music: true`: the sound's recording from the new
  `:recordings` option, played in its own channels as a looping stage music layer from
  its start, at the music level; `moved/2` sets its gain and `stopped/2` drops it.
* `Cauldron2D.Client.Game`'s optional `recordings/0`, passed to the audio by
  `audio_options/1`.
* `Cauldron2D.Audio`'s `:master` option, `:sfx` for the effects level to scale the music
  too; a game sets it through `Cauldron2D.Client.Game`'s `audio/0`.
* `Cauldron2D.Audio.muted/1`: the event that silences everything until another lets it
  sound again.

* `Cauldron2D.Loop.wait/2`: the milliseconds until the next step falls due.
* `Cauldron2D.DrawList.extent/2`: the rectangle an item's picture can cover.

* `{:gamemaker, mode}` drawing: a blend with GameMaker's factors applied to the alpha
  channel as well as the colors, as GameMaker draws onto a surface.

* `Cauldron2D.Blend` and `Cauldron2D.DrawList` draw with `mode: :subtract`, GameMaker's
  `bm_subtract`: each canvas channel times one less the picture's color times its
  alpha.

* `Cauldron2D.Distribution`: play across machines over BEAM distribution. `host/2`
  names the VM `<name>@<address>` with a fresh join code as its cookie and calls on the
  local network; `join/3` connects to a host with its code; `stop/1`, `address/0`,
  `code/0`.
* `Cauldron2D.Worlds.world_name/2`: the name of a world on a connected node, started
  there on first use.

* Additive drawing: a draw item's or placement's `mode: :add` adds the picture's color
  times its alpha to what is beneath (`Cauldron2D.Blend.draw/6`, `Cauldron2D.DrawList`).
* `Cauldron2D.Audio.keyed/4` takes `loop: true`: a voice playing a recording goes round
  it — its own loop, or the whole of it — until `stopped/2` lets it go.
* `Cauldron2D.Client.Game`'s optional `ask/1`: what the world asks of a player's client,
  `{number, :menu}` to open the game's menu or `{number, :quit}` to end the client,
  each number acted on once.
* `Cauldron2D.Audio.Music`: a piece with `render: :on_cue` renders a section only when it
  is cued and keeps only the playing section in memory, for pieces of whole recorded
  tracks.
* `Cauldron2D.Fit`: a frame of a fixed shape fitted into a picture of another, with
  bars, and the point of the frame under a picture fraction.
* `Cauldron2D.World.join/4` and `Cauldron2D.Player.join/4` take `frames: false` for a
  player that sends input and is sent no frames.
* `Cauldron2D.Client.Game` optional callback `local_seats/1`: further players on the
  same machine, a keymap each.

* `Cauldron2D.Blend.draw/6` draws a picture onto an RGBA canvas at a pixel position,
  with an origin, a scale per axis (negative mirrors), an angle, a blend color and an
  alpha, in C where the library loaded and in Elixir where it did not.
* `Cauldron2D.Render.render/3`: a frame drawn once from a list of operations, each drawn
  by its shape (`{:sprite, picture, placement}`, `{:raster, picture, {x, y}}`), in
  bands of rows across the schedulers, in C where the library loaded. `:format` is
  `:rgba` or `:rgb`; `:background` is a color or a picture the frame's size.
* `Cauldron2D.DrawList`: a frame as a list of pictures placed in world pixels, drawn
  greatest depth first through a view and a zoom into a raster for a `:picture` scene,
  leaving out items that cannot reach the frame.
* Collision by pixels: `Cauldron2D.Mask` (solid pixels, one bit each, from bits or from a
  raster's alpha), `Cauldron2D.Shape` (a rectangle or a mask placed with an origin, a
  scale and an angle), and `Cauldron2D.Overlap` testing shapes against each other, a
  point, a rectangle, a circle or a line.
* `Cauldron2D.Turn.cos_sin/1`, exact for whole quarter turns.
* Keyed sound events: `Cauldron2D.Audio.keyed/4` sounds a name under a key, replacing
  what sounds there; `moved/2` moves it and `stopped/2` lets it go. A keyed sound is
  placed again when the listener moves and when the effects level changes, and one past
  earshot keeps sounding at no level. They go to `Cauldron2D.Audio.play/2` with other
  events, as `Cauldron2D.Audio.Keyed` structs. A keyed sound given `{:level, gain, pan}`
  instead of a position plays at the game's own level, scaled by the effects level, and
  only `moved/2` changes it.
* `Cauldron2D.Client.Game` optional callback `audio/0`: `:voices` and `:earshot` for the
  game's sound, read with `Cauldron2D.Client.Game.audio_options/1`.
* A game's own menu, through optional `Cauldron2D.Client.Game` callbacks: `options/0` (the game's player options and defaults), `open_menu/1` and `menu_event/3` (the menu's state and its keys, mouse and controller buttons; it changes settings, plays sounds, sends the world numbered requests, or leaves), and `input_options/1` (`Cauldron2D.Input` options from the player's options). `Cauldron2D.Input.spec_of/1` turns a press into the key spec it binds.
* `Cauldron2D.Input` binds the wheel and the pointer's movement like tapped keys:
  `{:mouse, :wheel_up | :wheel_down}` and `{:mouse, :move_left | :move_right | :move_up |
  :move_down}`, each holding its actions for `:gesture_ms`. `Input.binds?/2` says whether
  a key spec is bound, and `Input.Pad.binds_axis?/2` whether a padmap binds a stick axis.
* Sector maps: `Cauldron2D.Sectors.Map` (rooms of any shape with their own floor and
  ceiling heights, joined by lines), `Sectors.Bsp` (front-to-back order and point
  location, read from a level or built from its lines), and `Sectors.View`, which draws one
  from inside it — walls with upper, lower and see-through middle pictures, perspective
  floors and ceilings, sky, and sprites clipped against the walls in front of them.
* `Cauldron2D.Sectors.Frame`: an indexed-color picture drawn a column, a plane or a line
  at a time, in C with an Elixir fallback that draws the same
  picture; `Sectors.Pictures` holds the textures and light tables it draws from.
* `Cauldron2D.Sectors.Light`: light tables built from a palette, and which table a surface
  is drawn through at a light level and distance.
* Movement and sight through sector maps: `Sectors.Blockmap` (lines and bodies filed by
  block), `Sectors.Trace` (what a straight line crosses, nearest first), `Sectors.Move`
  (fitting, stepping up, drop-offs, sliding along walls), `Sectors.Sight`,
  `Sectors.Noise` (how far a sound carries through open doors) and `Sectors.Automap`.
* `Sectors.Overlay`, a picture drawn flat over the view, for a held weapon or a status bar.
* `Cauldron2D.States` (state tables: a picture, a duration, an action and the next state),
  `Cauldron2D.Thinkers` (things that change by themselves each tick, in a fixed order) and
  `Cauldron2D.Steer` (choosing one of eight directions toward a target round obstacles).
* `Cauldron2D.Client.Game` scenes take a `:picture`, a raster the game draws itself.

* Five projections of the same world, each taking the atlas, a `:focus` or `:position`
  and the scene's `:cell`:
  * `Cauldron2D.Projection.Oblique` — a square grid seen from above and in front,
    standing arts as a front face with their top above it; `:facings` of `1` or `4`.
  * `Cauldron2D.Projection.Iso` — floors as diamonds, standing arts as blocks with a top
    and two shaded sides, movers upright; `:facing`, `:facings` (4 to 32 stamped, any
    other count or `:free` sampled), `:tilt` and `:shrink`.
  * `Cauldron2D.Projection.Mode7` — the ground plane in perspective to a horizon,
    turning freely, movers as billboards.
  * `Cauldron2D.Projection.FirstPerson` — raycast from `:position` along `:heading` with
    `:pitch` and `:eye`: walls from standing arts, textured floors, movers as billboards,
    fog to the atlas's void color.
  * Iso, Oblique and Mode7 answer `project/3`, `unproject/3` and `tile_at/3`, all taking
    the atlas first; Iso and Oblique also `cells/2` and `ground_map/2`, and Iso `up/1`.
* `Cauldron2D.Projection.Glyphs.compose/3`: an isometric or oblique view drawn as the
  atlas's two-character glyphs.
* `Cauldron2D.Projection.Canvas` (RGBA rows, stamps, `quad/5`) and
  `Cauldron2D.Projection.Ground` (the perspective ground sampler, in C with an Elixir
  fallback; `available?/0`).
* `Cauldron2D.Projection.Volume`: a colored region of space that tints what is seen
  through it, drawn by every projection and by `Cauldron2D.Surface`. A volume has `:at`,
  `:shape`, `:color`, `:strength`, a falloff of `:depth`, `:flat` or `:shell`, and
  `:follows` to move with a subject (`anchored/2`).
  `Cauldron2D.Projection.Volume.Shapes` gives a sphere, a cylinder, a cone, a beam and a
  set of whole tiles; `Cauldron2D.Projection.Volume.Shape` is the behavior for a shape of
  your own. `Volume.Native` paints the built-in shapes in C.
* `Cauldron2D.Parallax`: background layers each moved by their own share of the camera's
  motion (`factor`, `drift`, `origin`, `void`, `front: true` to draw over the world).
  `layer/1`, `strip/2` and `legend/2` for authored tiles, `scatter/1` for art placed by
  hashing the tile coordinate, `panorama/1` for one repeated picture, `bands/1` for a
  factor per range of rows, `compose/3`, `view/2`, `forget/1`. `Parallax.Preview.frames/3`
  runs a camera across a set of layers.
* `Cauldron2D.Blend.over/2`: source-over compositing of two RGBA binaries, in C with an
  Elixir fallback (`available?/0`).
* `Cauldron2D.Input.Pad`: a padmap from action to controller buttons and axes in the Xbox
  layout. `new/2`, `handle/2` for `Gamepad.Wire` events, `held/1`, `strength/1`,
  `default_map/1`; `{:stick, side}` or `{:stick, side, push: [...]}` bound to `:aim`
  makes that stick aim (`aim/1`, `aim_stick/1`, `push/1`).
* `Cauldron2D.Input.merge/3` takes how hard each outside action is held;
  `Cauldron2D.Input.state/1` carries `:strength` when any action is partly held.
* `Cauldron2D.Game.input()` type: the input a game's `handle_input/3` receives, which
  may carry `:strength` and, from a client looking through an eye, `:heading`.
* `Cauldron2D.Route`: a click on the ground turned into a walk. `to/4` finds the tile
  centers to pass through with `Cauldron2D.Grid.Path`; `advance/3`, `heading/2`,
  `arrived?/1`, `goal/1`.
* `Cauldron2D.Client.Game` optional callbacks: `start/0` (`:lobby`,
  `{:lobby, title: false}`, `{:play, id}`, `{:play, id, title: true}`, or a function of
  the client's state), `look/0` (the view a client opens in: projection, projections to
  cycle, facing, facings, tilt, heading, pitch, zoom, density, and keys of the game's
  own), `scene/2` (the scene given the look), `padmap/1` and `client_pad/0`.
  `client_keys/0` may bind a list of keys, and `{:look, key}` adds a key that flips a
  look key of the game's own.
* A scene may carry `:heading`, `:volumes` and `:layers`; movers may be
  `{art, {x, y}, heading}`.
* `Cauldron2D.Atlas.put/4` options `:height` (stories), `:faces` (`:top`, `:side`,
  `:north`, `:east`, `:south`, `:west`), `:poses` (`:front`, `:back`, `:side`), `:stand`
  and `:eye`; `Atlas.face/3`, `pose/4`, `standing/2`, `eye_height/2` and `tallest/1`.
* The atlas manifest (`atlas.txt`) takes four more columns after the derivation: height,
  faces, poses and stand. An art the manifest alone names is built from its faces or its
  front pose.
* `Cauldron2D.Surface.compose/4` options `:volumes`, `:void` (`:opaque` or
  `:transparent`) and `:under` (a raster drawn beneath); `Surface.stack/2`,
  `Surface.sprite_rgba/4`; `tile_binary/5` takes the void mode. A mover may be
  `{art, {x, y}, tint}` or `{art, {x, y}, tint, pose, flip}`.
* `Cauldron2D.Renderer.resolved/1`: the mode from `CAULDRON_MODE` and configuration,
  before any terminal is asked.

### Changed

* The compiled native code is built into and loaded from
  `priv/native/<system architecture>` (`Cauldron2D.Native`) instead of `priv/`, so builds
  for macOS and Linux in one checkout no longer overwrite each other.

* `Cauldron2D.Surface.compose/4` draws its grid, movers and labels, and
  `Cauldron2D.Parallax.compose/3` its layers, through `Cauldron2D.Render.render/3`;
  the pictures are the same.
* `available?/0` of `Blend`, `Projection.Ground`, `Projection.Volume.Native` and
  `Sectors.Frame` reports whether the C library loaded.
* Effects reach the stage through `TuningFork.Stage.play_pcm/3`: a process standing in
  for the stage in a test receives `{:play_pcm, pcm, opts}`, `opts` empty for an
  unkeyed sound.
* An art may be any size. A cell's base must still be one tile; a larger overlay stands
  on its cell, bottom edge on the cell's bottom and centered across it, and a mover is
  drawn at its own size. All frames of one art must be the same size.
* `Cauldron2D.Atlas.load/3` reads a multi-frame `.pic` frame by frame; a `.png` that is
  not one tile or a strip of tiles loads as one art of its own size instead of
  `{:error, {:art, file, :size}}`.
* `lobby?/0` is read as `start/0`: `false` means `{:play, :first, title: true}`.
* `Cauldron2D.Surface` blends tiles through `Cauldron2D.Blend`.
* The package builds C NIFs for the ground plane, volumes and blending through
  `elixir_make` (`c_src/`, `Makefile`, and `Makefile.win` for `nmake` and `cl` on Windows;
  `elixir_make` is a new dependency). Without a C
  compiler the build still succeeds and the Elixir code does the same work.

### Fixed

* `Cauldron2D.Distribution.join/3` accepts a host's code through any of the host's
  addresses, not only the one in its name.
* `Cauldron2D.World.join/4` refuses an id another process already plays as, with
  `{:error, :taken}`, where it gave that id to the newcomer and left the first process
  without its player.

* `Cauldron2D.World` times its next tick once the last has run, for when the next step
  falls due, so its mailbox never holds more than one tick. A world whose steps take
  longer than their time no longer queues ticks ahead of input; input waits at most one
  tick, and steps past `Cauldron2D.Loop`'s `:max_steps` are dropped.

* `Cauldron2D.Input` without key releases: a tapped key lets go after its tap window
  on a clock that reads below zero, as the BEAM's monotonic clock does. A tapped key
  stayed held for good.
* `Cauldron2D.Blend` and `Cauldron2D.Render` never write or read outside a picture: a
  placement with a huge or non-finite position, origin, scale or angle draws nothing
  beyond the frame's edges, negative and zero sizes are refused, and sizes are checked
  without overflowing.
* `:alpha` is held to `0.0`–`1.0` and each `:blend` channel to `0`–`255`, the same in C
  and in Elixir.
* `Cauldron2D.Render.render/3` raises `ArgumentError` for a picture or background of
  the wrong size and for a color that is not four values in `0..255`.
* `Cauldron2D.DrawList` keeps a picture whose origin lies outside it when the picture
  lands in the frame.
* `Cauldron2D.Surface.compose/4` keeps the color of the grid's see-through pixels.
* `-ffp-contract=off` is kept when `CFLAGS` is set in the environment, so C and Elixir
  draw the same pixels.
