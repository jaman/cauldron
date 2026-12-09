# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron2D.Easel.add_colour/3`, `colour/2`, `remove_colour/2` and `set_colour/3` are `add_color/3`, `color/2`, `remove_color/2` and `set_color/3`.
  - The `:too_many_colours` error is `:too_many_colors`.

### Added

- `Cauldron2D.Easel.Sectors.encode/1`: the JSON `save/2` writes. `load/1` reads any line flag name the document holds.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.

## [0.4.0]

### Breaking changes

- Licensed under AGPL-3.0-only from this release; earlier releases were MIT. A game or
  service that uses it and does not publish its source needs a commercial license: see
  `COMMERCIAL.md`. `linocut` and `quake_c` stay MIT.

### Changed

- Depends on `cauldron_core` 0.4 and `cauldron_2d` 0.4: the engine modules that moved from `cauldron_2d` are named `Cauldron.*`, and test and example games write `use Cauldron2D.Client.Game`.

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

* `Cauldron2D.Easel.Sectors`, a sector map document: rooms drawn as polygons on a grid and
  joined where they share a wall, heights, pictures and light per room and per wall,
  undo and redo, JSON files, and `to_map/2` to a `Cauldron2D.Sectors.Map` with its BSP.
* `Cauldron2D.Easel.SectorArt`, a palette and wall, floor and ceiling textures for
  previewing a sector map with no game art.

