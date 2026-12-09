# Changelog

## [0.5.2]

### Added

- `Cauldron2D.Drafter.Test.step/3` steps a paused world and returns once the client has drawn the frames it sent.
- `Cauldron2D.Drafter.Test.send_click/2` clicks the widget an id names.
- `Cauldron2D.Drafter.Test.start/2` takes `:app` to run another Drafter app, such as the easel editor, under the harness.

### Changed

- Every input function in `Cauldron2D.Drafter.Test` returns once the client has handled the input and drawn the result, and `sync/1` also waits for messages from elsewhere, such as a world's frames. A test reads the screen straight after the input, with no `wait_for/3`.

### Fixed

- The lobby chat box follows the newest message.

## [0.5.0]

- The end of a round names where `Esc` goes for the game's flow (lobby, title or quit); `Cauldron2D.Drafter.Client.home/1` follows `Cauldron.Client.Start.home/1`.
- `Cauldron2D.Drafter.Surface` takes `:lighting` and `:reveal`, as `Cauldron2D.Draw` does; text mode lights its glyphs, and a lit pane is sent as a picture a frame rather than as stored tiles.
- `Ctrl+Q` leaves a world, the lobby and the title, as `Esc` does; `q` is the game's.
- A sixel picture is resampled to the pixels of the cells it covers when the terminal tells its cell size; voice and ambience levels in the settings.

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron2D.Drafter.Client.Sprites.colour/1` is `color/1`.
  - The `:colour` and `:colours` options are `:color` and `:colors`.

### Added

- The settings screen offers the game's options (`options_offered/0`) after its actions; leaving it seats or unseats local seats when they change how many play.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.

## [0.4.0]

- `Cauldron2D.Drafter.Test`: a game's terminal client run in a test, `start/2` registering the surface widget itself.
- `Cauldron2D.Drafter.Server.start_telnet/2` serves a game over telnet with no accounts.
- Where the graphics card is not drawn on (`software`, or the card did not open), a scene with a `:gpu` and no `:picture` of its own is drawn on the CPU by `Cauldron3D.Scene.Software` (`Cauldron2D.Drafter.Client.SoftwareStage`).

### Changed

- Depends on `cauldron_core` 0.4 and `cauldron_2d` 0.4: the engine modules that moved from `cauldron_2d` are named `Cauldron.*`, and test and example games write `use Cauldron2D.Client.Game`.

### Breaking changes

- Licensed under AGPL-3.0-only from this release; earlier releases were MIT. A game or
  service that uses it and does not publish its source needs a commercial license: see
  `COMMERCIAL.md`. `linocut` and `quake_c` stay MIT.
- `Cauldron2D.Drafter.Chat` is removed. Use `Cauldron.Chat` from `cauldron_2d`, which
  the `:cauldron_2d` application starts; its rooms are `:lobby` and `{:world, id}`.
- `Cauldron2D.Drafter.Client.Controllers` and `Cauldron2D.Drafter.Client.Seats` are
  removed. Use `Cauldron.Client.Controllers` and `Cauldron.Client.Seats`.
- `Cauldron2D.Drafter.Client.eye_height/2` is removed. Use `Cauldron2D.Draw.eye_height/2`.
- `Cauldron2D.Drafter.Client.steered/2` is removed. Use `Cauldron2D.Client.Look.steered/2`.

### Changed

- The surface draws its pictures with `Cauldron2D.Draw`, the renderer the browser and the
  desktop window use too; `Cauldron2D.Drafter.Surface.zoom_levels/2,3` call
  `Cauldron2D.Draw.zoom_levels/2,3`.
- The client reads the look, its own keys, the game's menu, its fronts and where it
  starts through `Cauldron2D.Client.Look`, `Keys`, `Menus`, `Fronts` and `Start`, as
  the browser and the desktop window do.
- A label that goes from a scene is taken off a kitty terminal's placements; it stayed
  on screen before.
- A game drawn on the graphics card in the pane is streamed: the renderer draws at the
  client's frame rate and each picture is the newest frame, not a capture waited for. On a
  terminal on this machine that stores kitty images, frames reach it through shared memory
  (`Cauldron2D.Drafter.Surface.stores_pictures?/1`), with no pixels compressed on the way.
- The `auto` frame rate is 60 where the graphics card's frames reach a local kitty terminal
  through shared memory; 30 elsewhere on a local terminal, as before.
- The fps row, and a hud row a game tags `:status`, are drawn as a light bar with dark text.

### Added

- A scene's `:screen` (`Cauldron2D.Screen`) is drawn over the world in every way the surface
  draws: composed frames, kitty placements (an image of its own above the sprites, sent
  again only when it changes), block and braille cells, the projections, and plain
  glyphs (its text as characters).
- A game's own title and summary (`fronts/1`, `Cauldron.Front`): the client draws the
  front's scene, ticks it, hands it every key, and makes the move it answers
  (`Cauldron.Client.Fronts`).
- A mover's `:tint` (`{art, {x, y}, heading, %{tint: name}}`), in composed frames, kitty
  placements (tinted sprites stored the first time they are used) and glyphs.
- `Cauldron2D.Drafter.Surface.snapshot/2`: the frame a pixel terminal is sent, as a
  raster.

- A scene's `:gpu_size` (`{width, height}`): the size the graphics card draws the pane's
  picture at, the terminal scaling it to the pane. Without it the card draws at the pane's
  own pixels, as before.
- The fps row (the `fps` key) shows the frames the graphics card drew a second beside the
  world's, and a game's look `fps?: true` starts with it shown.

- A game drawn in a window of its own (`window`) gets the window's mouse: moves, drags,
  buttons and the wheel reach the client as a terminal's pixel mouse events
  (`Cauldron2D.Drafter.Client.WindowMouse`). When the player's bindings steer with the
  pointer, a click in the window captures the pointer, so turning never meets the
  window's edge; the window losing focus, or bindings without the pointer, let it go.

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

### Added

- The launcher's Drawing field says whether a graphics card renderer is built, and when
  none is, that `mix cauldron_gpu.setup` sets one up.

## [0.3.0]

### Added

* The asks `{:options, changes}`, `{:clipboard, text}`, `{:return, props}` and
  `{:on_return, props}` (`Cauldron2D.Client.Game`): a world entered with `{:enter,
  props}` can send the player back to the world they came from with props for that
  join, or name the props to join with should it go down.
* Each player's input carries the device they last used (`:device`) and their key
  bindings (`:keys`).
* `Cauldron2D.Drafter.Client.Sprites` draws `Cauldron2D.DrawList` items on the graphics
  card as `CauldronGPU` sprites, uploading each picture once, and keeps canvases by name.

### Changed

* A world entered with `{:enter, props}` that cannot be joined sends the player back to
  the world they came from, with `refused: true` among that join's props.

## [0.2.6]

### Changed

* A world the client starts for a game (an entry's `world: {module, opts}`) is started
  unlinked and linked once it runs; one that cannot start, such as a follower whose host
  cannot be reached, is a "could not join" note instead of a crash.

### Removed

* The client no longer passes frames through a game's `received/3`.

## [0.2.5]

### Added

* The client passes each frame's
 view and events through the game's `received/3`
  (`Cauldron2D.Client.Game`) and keeps what it returns for the next frame, from a
  world's first frame on.

## [0.2.2]

### Added

* `Cauldron2D.Drafter.Client.Picture`: how a game's picture reaches a terminal that
  keeps images (`native`, `native:N`, `size:WxH`, `png`, `swap`, `none`), read from the
  client's `:picture` mount prop, the application env `config :cauldron_2d_drafter,
  picture:`, the `CAULDRON_PICTURE` environment variable or the game's look, with
  `parse/1` for a mix task's `--picture`. Default `native:2,swap`.
* A look's `:native` and `:picture` keys: a picture's own size, and the game's default
  picture options.
* The client's `:mute` mount prop, `config :cauldron_2d_drafter, mute: true` and
  `CAULDRON_MUTE=1`: no sound, whatever sink the game or session would have had.

### Breaking changes

* A scene's `:native_scale`, `:picture_format` and `:swap` keys are no longer read; the
  client's picture options decide them. A scene's `:native` still declares the
  picture's own size.

## [0.2.0]

### Breaking changes

* The `:start` mount prop names a flow, not a first screen. `:lobby` now opens on the
  title, then the lobby; pass `{:lobby, title: false}` for the lobby first (what
  `start: :lobby` did before, and what an embedding game passes). `:title` is read as
  `:lobby`.
* A game embedding the client under its own `Drafter.App` must add `controller: true`
  and `mouse_hover: true` to its `use Drafter.App` line.
* The client binds keys of its own by default: `v` cycles the projection, `[`/`]` turn,
  `'`/`;` tilt or pitch, and the controller's `Start` and bumpers. A game using any of
  them for its own actions rebinds or drops them through `client_keys/0` and
  `client_pad/0`.
* `arenas/1` in `Cauldron2D.Drafter.Client` is now `worlds/1`, calling the game's
  `worlds/1`.
* `next_arena/1` in `Cauldron2D.Drafter.Client` is now `next_world/1`, reading `:next_world`
  and `:same_world` from the outcome.
* The screen a world is played on is `:play` (was `:arena`), and the geometry event is
  `:play_geometry` (was `:arena_geometry`). The client's state holds the joined world as
  `:joined` (was `:arena`) and the summary's as `:summary_world` (was `:summary_arena`).
  Chat inside a world arrives as `{:chat, {:world, id}, message}`.
* `arena/1` in `Cauldron2D.Drafter.Client.Screens` is now `play/1`, and `arena_at/3` is now
  `world_at/3`.

### Added

* Three options for a surface's `:picture` on a kitty terminal, each independent and
  off by default: `:native` `{width, height}` asks the picture at its own size times a
  whole number (`:native_scale`, `:fit` or a number) for the terminal to scale to the
  pane; `picture_format: :png` sends it as a PNG; `swap: true` replaces it without a
  blank pane between frames. A game's scene gives them by the same names.
* `Cauldron2D.Drafter.Server.start/1` takes `port: 0` for any free port, and returns the
  port it serves on as `:port`.
* A world can ask the client to open the game's menu with an argument (`{:menu, arg}`),
  which a game answers with `open_menu/2`; one without it gets `open_menu/1`.
* Game controllers are tracked by name (`Cauldron2D.Drafter.Client.Controllers`): each
  plays a player of the client — the player itself, then its seats — by the settings'
  `pads` (a controller's name to a player number or `:none`), else the lowest free one
  in the order they connected; a controller with no player is ignored during play. A
  disconnect frees its player. The settings' `controllers` list the connected ones for
  the game's menus, and any controller works the game's menu while it is open.
* A game's `ask/1` can ask `{:enter, props}`: the client leaves its world, merges
  `props` into its mount props and joins the first world `worlds/1` then lists. When
  that world goes down, the client takes its earlier props back and joins the first of
  their worlds again.
* `local_seats/1` is given the client's props with `:settings`, and the seats take new
  keymaps when the game's menu changes the settings.
* The client acts on the game's `ask/1`: `:menu` opens the game's menu as the `menu`
  key does, `:quit` ends the client.
* A local seat joins with the prop `:seat_of`, the player's own username.
* Local seats: a game's `local_seats/1` keymaps each play a further player in the
  same world from the same terminal, joined as `"<username> 2"` and on without frames;
  keys reach every seat and count where they are mapped, and controllers go to the
  seats, the player's own first, in the order they first report
  (`Cauldron2D.Drafter.Client.Seats`).
* The client starts its audio with the game's `audio/0` settings (`:voices`,
  `:earshot`).
* The terminal client opens a game's own menu on its `menu` key (unbound until the game binds it): the player's held actions are let go, a world of their own is paused, and keys, mouse buttons, the wheel and the controller's d-pad, `A`, `B` and `Start` go to the game's `menu_event/3`; settings it changes are saved and take effect at once, and the scene is drawn again ten times a second for the menu's animations (`:menu_frame` on the look). Settings keep the game's own `:options`, which reach `scene/2` on the look and the world with every input, with the menu's requests.
* A game that binds the wheel gets it during play instead of the zoom, and a right stick
  the game's padmap binds holds the game's actions instead of nudging the aim. A notch
  of the wheel can be bound in the settings.
* Saved settings naming a preset the game no longer has start from the game's first
  preset, and the saved bindings go with the old preset.
* `Cauldron2D.Drafter.Surface` takes `:picture` — `fn {width, height}, aspect -> raster
  end` — and draws the game's own picture through the same pixel protocols and block
  glyphs as the atlas projections. The client passes a scene's `:picture` through.
* Five projections on `Cauldron2D.Drafter.Surface` through `:projection` — `:top`,
  `:oblique`, `:iso`, `:mode7`, `:first_person` — with `:facing`, `:facings` (a number,
  or a map per projection), `:tilt`, `:heading`, `:pitch`, `:eye` and `:density` (a
  number, or a map per projection). `Surface.projections/0`.
* `Surface` `:mode` takes the block-character glyph sets `:half`, `:quad`, `:sextant`
  and `:octant` beside `:braille`; every projection draws in them, and the plain glyph
  mode draws the isometric and oblique views.
* `Surface` options `:volumes` and `:layers` (`Cauldron2D.Parallax` layers, top-down);
  movers may be `{art, {x, y}, heading}` and are posed by their heading.
* `Surface.world_at/3` and `cell_at/3` map between a pane cell and a world point in
  every projection and drawing mode; `picture/2`, `drawn_mode/1`, `fitted/1`,
  `fitting_zoom/2`, `image_active?/1`, and `zoom_levels/3` for a projection.
* The isometric and oblique panes are stored once and shown through a moving source
  rectangle on a terminal with kitty placements; what moves is sent as patches
  (`Cauldron2D.Drafter.Surface.Patch.plan/4`).
* `Cauldron2D.Drafter.Client` flows: `enter/3`, `to_lobby/1`, `to_title/1`, `to_guide/1`
  and `home/1` for a game's own `start/0` function.
* Controllers: `{:controller, event}` goes through the game's `padmap/1` into the input
  sent to the world. The right stick nudges the aim or looks around, the triggers tilt
  or pitch, the d-pad and `A` choose and join in the lobby. A stick bound to `:aim`
  aims eight tiles from the focus and follows the focus while held.
* View keys and look: `client_keys/0` gains `projection`, `turn_left`, `turn_right`,
  `tilt_up`, `tilt_down`, and the unbound `display`, `glyphs` and `mouse_look`; the
  game's `look/0` sets the view a world opens in and `scene/2` is called when defined.
  A note under the world names the projection, its facing, tilt or heading and pitch,
  and how it is drawn.
* A drag turns and pitches the first-person and mode 7 eye, and turns an isometric view
  of more than four facings; a click still reaches the game. `turns_with_pointer?/1`.
* `Cauldron2D.Drafter.Client.steered/2`: direction actions turned with the isometric or
  oblique facing; in first person and mode 7 the input carries the eye's `:heading`.
* `Cauldron2D.Drafter.Client.scene/1`, `look/1` and `eye_height/2`; a scene's `:eye`,
  a height in tiles or an art, sets how high the first-person camera sits.
* `Cauldron2D.Drafter.Client.Settings` display choices `:half`, `:quad`, `:sextant` and
  `:octant`; `frame_rate/3` takes whether the terminal places images.

### Changed

* `gamepad` is a dependency, so the client's game controllers work in every game without
  the game listing it; a game that listed it only for the client can drop it.
* The client asks its world for frames at the rate it draws (20 a second over ssh, 30
  locally, or the frame rate chosen in settings) instead of every tick, so the world
  builds and sends no views that would not be drawn.
* `Cauldron2D.Drafter.Server.stop/2` takes a notice shown to each player it
  disconnects, whose terminal is restored. It returns once the port is closed, and
  disconnects the players and stops the accounts afterwards from a process of its
  own, so it can be called from a world those players' games call as they leave.
* A session served over ssh draws at 20 frames a second when its frame rate is
  `:auto`; local sessions keep 30.
* `Cauldron2D.Drafter.Server` gives each connection a 64 KiB send buffer (`:send_buffer`),
  so a session drawing faster than its connection carries skips frames instead of
  falling seconds behind, and players 10 minutes to log in (`:login_timeout`), ssh's
  host key question included, where they had two.
* A client whose name is already playing in a world joins it as `"<name> (2)"`, up to
  `"<name> (9)"`, instead of taking the other's player.
* `Cauldron2D.Drafter.Surface.world_at/3` on a `:picture` surface gives the point of the
  picture under the pointer as fractions of its width and height, and games playing a
  picture receive it as their input's `aim`. A scene with a `:frame` (the shape its
  screen is shown at) gets the point of that frame as `Cauldron2D.Fit.letterbox/3` places
  it, and `nil` on the bars around it. With the terminal reporting the pointer in pixels
  (drafter's `pixel_mouse`), a picture game's pointer is that pixel, not its cell.
* `:auto` frame rate is 12 on inline images (iTerm2's own, sixel), 20 on kitty without
  placements, 30 otherwise (was 15 and 30).
* `Surface.protocol/1` takes a forced mode, then `Cauldron2D.Renderer.resolved/1`, then
  `Drafter.Widget.Chart.Pixel.terminal/0`. Whether a terminal places stored images is
  `FrenchCurve.Capability.placements?/1` of the session's environment, which is false
  for every iTerm2.
* The client is `mouse_hover: true`, so a pointer aim previews without a click.
* Zoom levels follow the projection; zooming the isometric view out draws its world
  smaller in the same picture.

### Fixed

* A session served over ssh plays its sound to its account's tunnel port
  (`TuningFork.Sink.Tcp` to `127.0.0.1:<pulse_port>`), or nowhere without one.
* A player whose world stops — it crashed, or was stopped — is taken to the lobby and
  told "<world> stopped".
