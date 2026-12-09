# Changelog

## [Unreleased]

### Breaking changes

- Names use American spelling, and the old names are gone:
  - `Cauldron.Hearth.Import.Sheet.colour/1` is `color/1`.
  - `Cauldron.Hearth.Theme.Panes.true_colour/1` is `true_color/1`.
  - Credits use `:license` in place of `:licence`, and imported tiles use `:color` in place of `:colour`.
  - A theme description may still say "grey" as well as "gray".

### Added

- `Cauldron.Hearth.Build`: the code that starts a game on each target — Mix tasks for the terminal, ssh, a browser server (drawn with `Cauldron3D.Net.Mixed` when the project has 3D views) and a desktop window (`Cauldron.Hearth.Build.Tasks`), and for the Mac (drawn by the graphics card), iOS and Android the project's `cauldron_native:` description, a release and the native client's config — with the dependencies each needs added to `mix.exs` as the project writes its others (`Cauldron.Hearth.Build.MixFile`).
- `Cauldron.Hearth.Credits`: a game's credits made from what it uses — the Studio models `priv/models.json` names with what made them and their licenses (terms that forbid commercial use called out), its art, songs and song bundles, registered sampled instruments and its dependencies' licenses — written as `GAME.Credits`, keeping lines of the game's own groups, and named in the project.
- MCP tools `build` and `credits`.
- `Cauldron.Hearth.Mcp`: the Model Context Protocol's answers for Hearth's MCP endpoint, with tools to read the project, a file and its elements, apply the editor's operations, create, save, undo and redo, wait for compiling, import levels, and play the running game — controls, a look at the world, seats that hold actions (`Cauldron.Hearth.Seat`), the trace, rewinding, recordings and checks.
- `Cauldron.Hearth.Running`: robots added and taken out (`add_robot/3`, `remove_robot/2`, noted in recordings), seats, a look at the world, checking an expression's value, and stepping several ticks.
- `Cauldron.Hearth.Running`: the game running in the editor's node — pause, step, the restarts and going to a scene, rewinding by seconds or to a kept tick (the trace staying on), the trace and the rules that ran across the kept ticks, recording play with checks and running every recording.
- `Cauldron.Hearth.Import`: LDtk levels, Tiled maps, text maps with a legend, GameMaker rooms and Doom-format levels written into the game as scene modules, with their own tile sets and sheets where they bring their own pictures.
- A kind's abilities are read with every setting they declare, written or default, with the range of a `{:number, low, high}` setting.
- A tile map is read as the scene reads it, short rows and legend entries that place things included; painting past a row's end fills the row out with spaces, and painting below the map adds rows.
- First release: reading a game's source as modules and elements (`Cauldron.Hearth.Source`, `Cauldron.Hearth.Element`), what each panel shows (`Cauldron.Hearth.Read`), operations made into patches (`Cauldron.Hearth.Operation`, `Cauldron.Hearth.Patch`) formatted with the game's own formatter settings (`Cauldron.Hearth.Format`), undo and redo per editor (`Cauldron.Hearth.History`), buffers, the document server with compiling into the node, file watching and PubSub (`Cauldron.Hearth.Document`), opening a game (`Cauldron.Hearth.Game`), compiling a buffer and refreshing the running game (`Cauldron.Hearth.Compiler`), and Hearth's theme (`Cauldron.Hearth.Theme`, `Cauldron.Hearth.Theme.Panes`).

### Changed

- Documentation and messages use American spelling: color, center, gray, license, behavior and the -ize words.
