# Changelog

## [Unreleased]

### Fixed

- `Cauldron3D.Scene.Character.Baker.bake/2` could return a frame drawn before its camera and pose were applied, often all black. Each frame is now drawn from the scene as the baker last set it.

### Added

- `Cauldron3D.Scene.Software.frame/2` draws the scene with every change the caller has sent so far and returns the frame. `:present` is optional; without it, frames are drawn only when `frame/2` asks.

## [0.5.0]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron3D.Scene.Sectors.Live.Geometry.neighbours/2` is `neighbors/2`.
  - `Cauldron3D.Scene.Sectors.Live.Pictures.colours/2` is `colors/2`.
  - The `:centre`, `:colour`, `:colours` and `:neighbours` options and fields (`Cauldron3D.Scene.Scatter`, billboards, stream sprites, sector pictures) are `:center`, `:color`, `:colors` and `:neighbors`.

### Added

- `Cauldron3D.Scene.Shape`: 3D collision shapes (boxes, spheres, capsules, convex hulls, triangle meshes) with closest distance by GJK, swept movement by conservative advancement, rays, and a bounding-volume tree over a mesh's triangles (`Cauldron3D.Scene.Shape.Convex`, `Tree`, `Query`); `Cauldron3D.Scene.Block`: blocks made into meshes with parts per face, and their shapes.
- `Cauldron3D.Scene.Gltf.Animator.poses/5`: poses with the document's bone physics run
  live by a `Sinew` body, the instance placed in the world so its bones answer its moves.

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.

## [0.4.0]

- The package is `cauldron_3d_scene`, and its modules are `Cauldron3D.Scene.*` (`Cauldron3D.Scene.Mesh`, `Cauldron3D.Scene.Stream`, `Cauldron3D.Scene.Target`, the converters…), in place of `cauldron_gpu_scene` and `CauldronGPU.*`: the scene is drawn by any renderer, not only the graphics card.
- `Cauldron3D.Scene.Target.capabilities/1` and `Cauldron3D.Scene.Capabilities`: the effects a renderer draws (ray tracing, upscaling, frame generation), so a game offers only those.
- Morph targets: `Cauldron3D.Scene.Mesh` `morphs` and `Cauldron3D.Scene.Pose` `weights`, in stream operations 24 and 25, drawn by the software renderer. `Cauldron3D.Scene.Gltf.upload/3` uploads a mesh's first 64 morph targets and returns `morphs`, the instances that have them.
- `Cauldron3D.Scene.Gltf.Animator`: plays a document's clips on the instances `Cauldron3D.Scene.Gltf.upload/3` placed, as poses.
- `Cauldron3D.Scene.Software`: a `Target` drawn on the CPU by `cauldron_3d`, for a machine whose graphics card will not draw a scene; frames go to a function of the caller's. `Cauldron3D.Scene.Software.Picture` lists what it draws.

The first release, holding the plain-Elixir modules that were in `cauldron_gpu`, with the
same names.

### Added

- Licensed under AGPL-3.0-only, with a commercial license for a game or service that does
  not publish its source: see `COMMERCIAL.md`.
- `CauldronGPU.Texture.encoded/2`: a PNG or JPEG texture kept as its file bytes, with
  its size read from the header; streamed as op 23.
- `CauldronGPU.Gltf.upload/3`: a glTF document (`Cauldron3D.Formats.Gltf`) through any
  `CauldronGPU.Target`, with `:first_id`, `:place`, `:places` and `:shadows`. Only the
  meshes its nodes place, and the materials and images those use, are uploaded. Meshes
  with joints and weights are uploaded skinned, and the result lists the skinned
  instances (`skins`) for posing.
