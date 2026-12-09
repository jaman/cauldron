# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Linocut.Quantise` is `Linocut.Quantize`, and its type `colour/0` is `color/0`.
  - `Linocut.recolour/2` and `Linocut.Ramps.recolour/2` are `recolor/2`, and the type `Linocut.Ramps.colour/0` is `color/0`.
  - A derivation's `colour` and `recolour` operations are `color` and `recolor`.
  - The palette names `gray` and no longer `grey`.
  - `mix linocut.import`, `mix linocut.join` and `mix linocut.sheet` take `--colors` in place of `--colours`.
  - The `:centre` alignment (`Linocut.BitmapFont`, `Linocut.squash/3`) is `:center`.
  - `Linocut.Png`'s `:colour_type` is `:color_type`.

### Added

- `Linocut.Ramps`: a palette keyed in ramps, the shades of one hue dark to light in a run
  of keys of their own; `recolor/2` gives a color another's hue and saturation and
  keeps its lightness.
- `recolor KEYS COLOR` in `Linocut.Derive`: a run of keys recolored at once, each as
  light or dark as it was.
- `Linocut.Frames.keyed_pic/3`: frames written as a `.pic` with a palette already keyed.
- `Linocut.Palette.from_text/1`: a color as a `.pic` palette line writes it.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.
- `Linocut.Frames.to_pic/3` keys its palette in ramps (`Linocut.Ramps.keys/1`).

## [0.4.0]

### Added

- `Linocut.BitmapFont`: pixel fonts cut from a sheet, proportional, aligned, wrapped,
  outlined and shadowed.
- `Linocut.Slices`: a picture grown to any size by nine slices.
- `Linocut.Pixelate`: a generated or painted picture made into pixel art — its background
  keyed out from its edge, its pixel grid found (at fractional sizes too) and sampled, its
  colors held to a palette with optional ordered dithering, outlined, trimmed and fitted.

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

### Changed

- The README is rewritten in plain sentences.

## [0.2.0]

### Added

* `Linocut.squash/3`: a picture scaled to a share of its size on each axis and placed back
  in a canvas of the original size, `anchor: :center | :bottom`, `lean: -1.0..1.0`.
* `Linocut.Derive` op `scale N`: every key repeated `N` times each way.
* `Linocut.Resample.to/3`: a picture redrawn at another size, `mode: :area` (default) or
  `:nearest`.
* `Linocut.Quantize`: `reduce/3`, `palette/3`, `to_palette/3`, `nearest/2` — a picture
  reduced to a median-cut palette.
* `Linocut.Seam.close/2`: a picture made to tile along `:x` and `:y`.
* `Linocut.Sheet`: `cut/2`, `cut_all/2`, `rows/2`, `runs/2` — a sprite sheet with a clear
  background cut into same-size frames standing on one floor.
* `Linocut.Frames`: `align/2` lines separately drawn frames up on one canvas, `to_pic/3`
  writes them as `.pic` text with a shared palette.
* `Linocut.Pose`: `walk/2`, `skeleton/3`, `joints/0` — a walk cycle's joints and their
  OpenPose skeleton picture.
* Mix tasks `linocut.import` (an image to a `.pic` at a size and palette),
  `linocut.sheet` (a sprite sheet to a `.pic` of frames), `linocut.join` (separate
  pictures to the frames of one `.pic`) and `linocut.pose` (OpenPose skeletons for a
  cycle).
