# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron.Client.Hud.colour/2` is `color/2`.
  - `Cauldron.Client.Stage.recentre/1` is `recenter/1`.
  - `Cauldron.Audio.Clock`'s `:metre` option and field are `:meter`.
  - `Cauldron.Palette` names `:gray` and no longer `:grey`.

### Added

- `Cauldron.Client.Party`: while a game's local seats play, a key a seat's keymap binds is that seat's alone, and the player's own keymap has it back when the seats leave. `Party.reseated/2` seats the party again when its settings change how many play on the machine. `Cauldron.Client.Controls.keys/2`.
- `Cauldron.Client.Game`'s `options_offered/0`: the game options a settings screen offers, each with its choices (`Cauldron.Client.Game.options_offered/1`).
- `Cauldron.World.read/2` and `across_kept/2`: a function run in the world's process on its state now, or on each state it keeps, so a caller copies only what it needs.
- `Cauldron.World.update/3` writes a note of the change in the replay, `{tick, {:note, note}}`; `Cauldron.Replay.run/4` passes over notes.
- `Cauldron.World`'s `:history` keeps the last game states, one a step (`Cauldron.World.History`); `history/1`, `kept/2` and `rewind/2` put the world back to one of them, paused, rejoining players who joined since and taking out those who left. `Cauldron.Replay.cut/2`.
- `Cauldron.Client.Start.lobby?/1` and `home/1`: whether a flow has a lobby, and where leaving a world goes in it.
- `Cauldron.Audio.Buses`: music, effects, voice and ambience buses with levels, ducking with attack and release, snapshots of each bus's level and low-pass, and ambience zones that fade in and out round the listener (`Cauldron.Audio.ambience/1`); a keyed sound's `:bus`; a music cue's `:snapshot`.
- `Cauldron.Client.View` callbacks `turns_while_held?/1` and `held_turn/3`, and `Cauldron.Client.Stage.key_up/2` and `held/2`: a turn key held turns the look every frame where the view turns smoothly.
- `Cauldron.Math`: trigonometry, `exp`, `log`, `pow`, `sqrt` and `hypot` computed the same on every machine, for game arithmetic that must not differ between players. `Cauldron.Ease` uses it.
- `Cauldron.Audio.Clock`: music time from a tempo, meter, markers and sections, and the next beat, bar, section end or marker after a moment.
- `Cauldron.Audio.Music` cues take `:at` (now, the next beat, bar, bars, section end or marker), `:fade`, `:from`, `:change`, `:cutoffs` (a low-pass on the music that eases in), `:scale` and `:stingers`, played once over the music, which is ducked under them.
- `Cauldron.World.step/2` runs steps of a paused world, and `Cauldron.World.update/2` changes a world's game state between ticks.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.
- A game that names no `start/0` (and no `lobby?/0`) starts at its title and plays its first world, `{:play, :first, title: true}`, instead of offering a lobby of worlds; a game whose players choose among worlds asks for `:lobby`.
- `Cauldron.Client.Keys`: `title` and `leave_world` are `Ctrl+Q` by default rather than `q`, so a game may put `q` on a turn or a move. `Cauldron.Client.Stage.takes_key?/3` takes the modifiers held.

### Fixed

- A world registered with `Cauldron.Worlds.register/2` keeps the `:history` it was registered with.

## [0.4.0]

### Fixed

- `Cauldron.OpenWorld.Store.Files` reads cells with `binary_to_term/2` and `[:safe]`, so a
  cell file naming an atom the node does not know is refused instead of creating it.

### Added

- Licensed under AGPL-3.0-only, with a commercial license for a game or service that does
  not publish its source: see `COMMERCIAL.md`.

- `Cauldron.Palette`: the color names a hud uses, as RGB, for any drawer.
- First release: the parts of `cauldron_2d` 0.3 with no way of drawing, under `Cauldron.*` — games and worlds, play across machines, input, menus, the client modules every front end shares, sound, saving and the game-state helpers.
- `Cauldron.Client.View`: how a kind of game is drawn and looked at, named by a game's new required `c:Cauldron.Client.Game.view/0`. `Cauldron.Client.Stage`, `Party` and `Controls` turn the look, step the zoom and draw scenes through it.
- `Cauldron.Client.Hud.color/2` takes the front end's lookup for named colors.
- `Cauldron.World.Pending`: a press that begins and ends between two of a world's steps counts for one step.
- Sound modules for games, so a game needs no other package: `Cauldron.Audio.Voice`, `Envelope`, `Filter`, `Curve` and `Sample` make sounds; `Cauldron.Audio.Score` and `Part` write music; `Cauldron.Audio.Decoder` decodes MP3, Ogg Vorbis, FLAC and WAV; `Cauldron.Audio.Sink` names where sound goes (`speaker/0`, `silent/0`, `process/2`, `pulse/1`); `Cauldron.Audio.cache_dir/0`. Depends on `tuning_fork_speaker`, so sound plays through the speaker without a dependency of the game's own.
- Configuration is `config :cauldron_core, sweeper: ..., beacon_port: ...`.
