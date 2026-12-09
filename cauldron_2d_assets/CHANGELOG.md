# Changelog

## [Unreleased]

### Added

- Rigged animations in four or eight facings: `motion: [facings: 4 | 8, pitch: degrees,
  mirror: false]` renders one movement from each angle, with the camera looking down
  `pitch` degrees. The facings are lined up on the character's ground point, finished
  together with one palette, written as `<name>_<pose>`, and `<name>` is written into the
  art directory's `atlas.txt` with those poses and the asset's `:fps`
  (`Cauldron2D.Assets.AtlasLines`).
- `format: :pic`, top level or per asset: finished pictures written as `.pic`, an
  animation's frames in one file, keyed with a keyword-list palette
  (`palette: [K: "#0a0a10", ...]`) or in ramps of one hue each, which the build logs.
- `motion: [capture: "walk"]`: a rigged animation of a captured movement, for rigs with
  labeled bones, with no movement made from words.
- `machine:` at the top level: the Studio machine every job runs on.
- `sample: :area` among the finishing options (`Cauldron2D.Assets.Frames.finish/2`):
  rendered frames averaged down to `:fit`; the default for several facings.
  `palette_from: :all` chooses a counted palette from every frame.
- `Cauldron2D.Assets.Frames.align/1` and `rows/1`.

### Changed

- Documentation and the picture prompts use American spelling ("centered", "color").

### Fixed

- Every job the build asks of the Studio carries the game's `commercial` declaration,
  which a Studio that asks for it requires: `commercial:` in `assets.exs`, else the
  `commercial` of `imachine.json` (or `nx_studio.json`) beside it. A Studio set to
  declare all of its work commercial or personal uses its own answer.
- A candidate sheet grows to hold a picture taller than 160 pixels instead of cutting
  it off.
- The Studio client's documentation says when a token is needed: a Studio people sign in
  to refuses a call without one, from its own machine as well.

## [0.4.0]

### Added

- First release. `Cauldron2D.Assets.Manifest`, `Spec`, `Lock`, `Build`, `Sheet` and
  `Studio`: a game's art asked of NxDiffusion Studio, chosen from sheets of candidates,
  finished as pixel art with `Linocut.Pixelate`, and kept reproducible by a lock file.
- `mix cauldron.assets` and `mix cauldron.assets.pick`.
- Edits of a chosen picture (`from:`) and animations from video (`video:`,
  `Cauldron2D.Assets.Frames`). An asset's `negative:` is kept out of its clip as well.
- A build finds the Studio jobs it asked for before, by their `assets-<name>-<digest>`
  label, and waits for or uses them instead of asking again.
- Licensed under AGPL-3.0-only, with a commercial license for a game or service that does
  not publish its source: see `COMMERCIAL.md`.

### Fixed

- A job longer than fifteen minutes no longer stops the build with a timeout: jobs are
  waited for in rounds until they end.
- `Cauldron2D.Assets.Lock.read/1` parses the lock file and accepts only literal maps,
  lists, tuples, atoms, strings and numbers, raising on anything else instead of
  evaluating the file.
