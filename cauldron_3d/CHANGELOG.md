# Changelog

## [Unreleased]

### Changed

- Names use American spelling, and the old names are gone:
  - `Cauldron3D.Bsp.Face.centre/1` is `center/1`.
  - `Cauldron3D.Texture.colour/2` and `colours/1` are `color/2` and `colors/1`, and its `:colours` field and option are `:colors`.
  - The `:colour` and `:centre` keys are `:color` and `:center`.
  - Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.
- `Cauldron3D.WalkGrid` measures from the ground under each cell: `:ground` gives the ground's height, `:climb` how high a surface a walker steps onto, and `:steepest`, `:water` and `:wade` block steep ground and deep water. `height/2` is how high a walker stands at a point, on the ground or on a curb, step or bridge. A cell is blocked where a triangle crosses the band above where a walker stands in it. Flat triangles are found by the cell centers they cover and steep ones by samples along their surface, so Emberwick's village builds its grid in 0.25 s where it took 1.3 s.

### Breaking changes

- `Cauldron3D.SpringBones` is gone. Spring chains, with soft mass that jiggles, rhythms
  and shivers, are in the `sinew` package (`Sinew`), which takes the same vectors,
  rotations and transforms. `Cauldron3D.Formats.Vrm.spring_bones/3` gives a `Sinew` body.

## [0.4.0]

### Breaking changes

- Licensed under AGPL-3.0-only from this release; earlier releases were MIT. A game or
  service that uses it and does not publish its source needs a commercial license: see
  `COMMERCIAL.md`. `linocut` and `quake_c` stay MIT.

- A `static` Makefile target builds the NIFs as static archives for `cauldron_mobile`, so the renderer has its C code in phone apps.

### Added

- `Cauldron3D.SpringBones`: bone chains that swing on their own (hair, sleeves, skirts),
  posed with the rest of a skeleton: drag, stiffness, gravity and collision spheres.
- `Cauldron3D.WalkGrid`: where something walking on a flat floor can go, as a grid of
  cells built from triangles, with `free?/3`, `slide/4` and `reach/4`.
- `Cauldron3D.Quat.axis_angle/2`, `multiply/2`, `conjugate/1` and `from_to/2`.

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

* The README is rewritten in plain sentences.

## [0.2.6]

### Fixed

* On Windows the NIFs are built into `priv/native/<system architecture>`, where they are loaded from, instead of `priv/`.

## [0.2.2]

### Added

* `Cauldron3D.Paint.Spans`: textured, shaded, lit-surface and tinted runs filled in C,
  with the same bytes made in Elixir where the C did not build.
* `Cauldron3D.Frame.Pixels`: `lay/2` and `through/2` over whole RGBA runs, in C likewise.
* `Cauldron3D.Texture.color/2`: one color of a color table.

### Changed

* Each band of `Cauldron3D.Render.draw_setups/3` is given only the setups crossing its
  rows.
* `Cauldron3D.Bsp.Draw.polygons/3` looks each face's surface up once a frame and
  dedups faces by face and mip.

### Breaking changes

* `Cauldron3D.Texture.colors/1` and a texture's `colors` are a 1024-byte RGBA binary,
  not a tuple of 256 binaries; read a color with `Cauldron3D.Texture.color/2`.
* `Cauldron3D.Bsp.Surfaces.cached/5` answers `{:ok, {index, mip}, surface}`.
* The package builds C with `elixir_make`.

## [0.2.0]

### Added

* `Cauldron3D.Camera` and `Cauldron3D.View`: perspective and orthographic cameras, with
  first-person, follow, side-on and top-down set-ups, fitted to a picture and its pixel
  shape.
* `Cauldron3D.Render`, `Setup`, `Raster` and `Paint`: polygons drawn into an
  indexed-color `Cauldron3D.Frame`, each row resolved into runs of the nearest polygon,
  bands of rows drawn in parallel; flat, textured, light-table, per-vertex shaded,
  surface, liquid, sky and game-defined paints; see-through and always-on-top polygons.
* Full color: `Render.draw/3` with `:palette` draws RGBA frames (`Cauldron3D.Paint.Rgba`);
  textures may carry their own palette or be RGBA; surfaces are built from gray or
  red-green-blue lightmaps (`Bsp.light_channels`) through a `:curve`; polygons blend by
  alpha or add (`Polygon.blend`); `Frame.blit/4` and `scale/3` take RGBA frames.
* `:masked` texture kind, `{:skybox, faces}` paint and `Bsp.Draw`'s `:skybox` option;
  brush models drawn turned (`{model, origin, angles}`).
* `Cauldron3D.Mesh` (keyframed, blended, lit by normals) and `Cauldron3D.Billboard`.
* `Cauldron3D.Bsp`, `Bsp.Face`, `Bsp.Draw` and `Bsp.Surfaces`: BSP worlds, what a leaf can
  see, faces drawn with lightmapped surfaces made in parallel and cached per mip level.
  `Bsp.visible_leaves/2` gives world leaves only (`Bsp.world_leaves`), never a brush
  model's. `Bsp.game` names the game a map was made for, `:quake` or `:half_life`.
* `Cauldron3D.Bsp.Light`, the light under a point, and `Bsp.Light.on_face/4`, a face's
  lightmap light at a point on it.
* `Cauldron3D.Quat` and `Cauldron3D.Skeleton` (bone transforms from parent-relative
  poses).
* `Cauldron3D.Hull` (point and box hulls, traces) and `Cauldron3D.Move` (sliding, stepping).
* `Cauldron3D.Texture`, `Cauldron3D.Frame` (`rgba/2`, `rgb/2`, `blit/4`, `scale/3`) and
  `Cauldron3D.Vec`.
