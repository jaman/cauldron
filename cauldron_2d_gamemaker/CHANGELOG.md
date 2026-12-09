# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron2D.GameMaker.Colour` is `Cauldron2D.GameMaker.Color`.
  - `Cauldron2D.GameMaker.Bytes.colour/1` is `color/1`.
  - `Cauldron2D.GameMaker.PartSystems.type_colour1/3` and `type_colour_hsv/5` are `type_color1/3` and `type_color_hsv/5`.
  - `Cauldron2D.GameMaker.Options`' `:window_colour` field is `:window_color`, and the `:colour` fields of rooms, instances, layers and particles are `:color`.
  - A room's `:pixels_per_metre` is `:pixels_per_meter`.
  - The `:randomised_block` error is `:randomized_block`.
  - Documentation keeps GameMaker's own function names, such as `part_type_colour1`.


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

### Added

- Data files of GameMaker 2024.14: QOI and bzip2-compressed QOI textures
  (`Cauldron2D.GameMaker.Qoi`, `Cauldron2D.GameMaker.Bzip2`), the runtime version read
  from the data (`Cauldron2D.GameMaker.Runtime`, `General.at_least?/5`) and the object, sprite
  (nine-slice included), font, background, room and layer records of that version.
- `Collide.place/4` and `Collide.meeting?/4` take `{:id, instance}`.

### Changed

- A room entered goes on at once to the room its creation code or room start events
  go to (`Rooms.enter/2`), before any step in it, as the runner does.

## [0.2.6]

### Added

- `World.detached/1` and `World.attached/3`: a world without what its data file gives
  it, its picture lookup or its surfaces' pixels, and that world filled in again on
  another machine with the same data file, its surfaces clear at their sizes.

### Removed

- `Surfaces.take_ops/1`, `Surfaces.replay/2`, `Surfaces.snapshot/1`, `Surfaces.Mirror`
  and a world's surfaces' `ops`.

## [0.2.5]

### Added

- `Surfaces.take_ops/1`
: every change made to the surfaces (create, free, clear, copy,
  draw) since they were last taken, as operations. `Surfaces.replay/2` applies them to a
  `Surfaces.Mirror`, a copy of a world's surfaces held apart from the world, and
  `Surfaces.snapshot/1` is the operation that sets a mirror to the surfaces as they are.
  A client on another machine keeps its surfaces this way instead of being sent their
  pixels.

### Changed

- The `Surfaces` functions that read or change surfaces take a `Surfaces.Mirror` as well
  as a `World`. A world's `surfaces` holds `ops`, the operations not yet taken.

## [0.2.0]

### Added

- `Data.read/1` and `Data.parse/1` for GameMaker data files from GameMaker: Studio 1 and
  GameMaker Studio 2 up to 2.3: the header, options, sprites with masks, texture pages
  and their regions, backgrounds and tilesets, objects with events and physics, rooms
  with views, instances, backdrops, tiles and layers, sounds and stored audio, fonts,
  paths and scripts. `Data.index/3` reads a table of names made when the file is read.
- `Pictures` cuts regions, sprite frames, backgrounds and tiles from the decoded pages;
  `Pictures.table/2` cuts every glyph of a font as `{:glyph, font, character}`.
- `Wave.read/1`: stored WAVE sounds, the extensible format included, as 16-bit PCM.
- `Event.handler_name/3` names the compiled function of an object's event.
- `mix gamemaker.info`.
- A runtime for a game's code written in Elixir: `World`, `Step`, `Rooms`, `Collide`,
  `Draw`, `Instance` and the `Code` behavior, with `Pictures.table/2` and
  `Pictures.sprite_part/3` for drawing its frames through `Cauldron2D.DrawList`.
- `World.new/3` takes `:seed` for the world's random numbers, `:pictures` for drawing
  onto surfaces, and `:object_depths`, the depths by object name at which
  `World.create/4` makes instances (`object_get_depth`, for a GameMaker Studio 2 game
  converted from GameMaker: Studio 1).
- `World` keeps the ids of instances that were outside the room last step in its
  `outside` set, and its surfaces as `%{rasters: %{id => raster}, next: id}`;
  `Surfaces.rasters/1` gives the rasters by id. `World.instances_of/2` reads an index of
  each object's instances and descendants, kept as instances are made and removed.
- Draw order as the runtime has it: instances of equal depth draw newest first, the
  earliest made in front; at equal depth, instances a GameMaker Studio 2 room places on
  its own instance layer (`Instance.room_layer`) draw in front of instances code made.
  Instances made by code are numbered after the highest id any room places.
- Sprite masks are `Cauldron2D.Mask`s; `Sprite.mask/2` picks a frame's.
- `TileLayers`: a room's tile layer drawn as one picture, `{:tile_layer, room, layer,
  blend}`, which `Draw.run/1` gives; `raster/3` draws it and `Surfaces.lookup/2` gives it.
- `Text.items/5` lays a string out in a game's fonts as GameMaker's `draw_text` and
  `draw_text_ext` do (`#` line breaks, alignment, color, wrapping, line separation),
  with `:angle`, the whole text turned about its position, and `:mode`, the blend mode
  of its glyphs; `Text.width/4` and `Text.height/4` measure it, and `Draw.text/5` draws
  it from draw code.
- `Shapes`: GameMaker's ellipse (`draw_ellipse`) as a picture,
  `{:ellipse, {width, height}, :filled | :outline}`, which `Surfaces.lookup/2` gives.
- `Surfaces`: surfaces made, drawn onto, cleared, freed and drawn as pictures
  (`{:surface, id}`). Drawing onto one blends as GameMaker does, its blend factors
  applied to the alpha channel too. `Surfaces.draw/4` takes `:write`, the color
  channels drawing changes (`draw_set_colour_write_enable`); `Surfaces.part_item/5`
  draws part of a surface (`draw_surface_part_ext`); `Surfaces.copy/4` copies one
  surface's pixels exactly into another at a place (`surface_copy`).
- `World.put_layer/3` and `World.layers/1`: code changes a room's layers — shown or
  hidden, offset, speed, depth, a background layer's sprite, color, `:xscale` and
  `:yscale`, and an asset layer's `:tile_blend` (`layer_tile_blend`) — until the room
  is left. Room layers scroll by their speed every step (`World`'s `scroll`).
- `World.add_tile/5`: tiles added by code (`tile_add`), drawn as
  `{:part, {:sprite, sprite, 0}, rectangle}` until the room is left; `Surfaces.lookup/2`
  cuts `{:part, key, rectangle}` pictures.
- `World.hide_tiles/3`: a room's tiles at a depth hidden or shown again
  (`tile_layer_hide`, `tile_layer_show`) until the room is left.
- `Path.position/2`: a path's place at a fraction of its length (`path_get_x`,
  `path_get_y`), curved paths broken into points as GameMaker breaks them.
- `Collide.bounce/4`: `move_bounce_solid` and `move_bounce_all`, simple and advanced.
- `Random`: GameMaker's random numbers — the runtime's WELL512a generator and its
  seeding, `random`, `random_range`, `irandom`, `irandom_range` and `choose` as the
  runtime computes them.
- `Particles`: particles set loose by code, moving, animating and fading by themselves,
  drawn with the room and cleared on entering a room; `Particles.take/2` takes particles
  out of the world, picked by a function of each, and a particle may carry any
  `:picture` in place of a `:sprite`.
- `PartSystems`: GameMaker's particle systems, types and emitters as its runtime runs
  them — ranges, increments, wiggles, gravity, three alphas, HSV colors, death and
  step particles, region shapes and spreads, automatic or manual update and draw.
- `Color`: `hsv/3` (`make_color_hsv`) and `merge/3` (`merge_color`).
- `Draw.item/2`: draw code adds any picture of the game's own.
