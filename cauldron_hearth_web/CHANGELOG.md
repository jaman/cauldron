# Changelog

## [Unreleased]

### Added

- The play pane draws a project with 3D views through `Cauldron3D.Net.Mixed`, so a scene's `:three_d` view plays in the pane; the project tree lists 3D levels (`Cauldron.Scene3D` modules), which open in the code pane.
- The MCP endpoint at `/mcp` on the editor's port (`Cauldron.Hearth.Web.Mcp`), over HTTP, answering requests from this machine only.
- The players tab: everyone in the running world, robots and seats taken out, how many play in the play pane, adding a robot, and opening the game to the network — its pages and its terminal client over ssh (`--network-ssh-port`, default 4403) on every address, the editor staying on localhost (`Cauldron.Hearth.Web.Network`).
- The bottom of the editor has tabs for the problems, the trace and the recordings. The trace shows, while the game is paused, a scrubber over the kept ticks, the rules each tick ran with their bindings and actions, and the rules that ran in the kept ticks; each rule and action opens its line. Back 1 s and 5 s, and play from the chosen tick.
- Recording play from now, saved under `test/recordings` with checks written one a line, and running every recording, showing where one differs and what ran there.
- The import dialog: a level from an LDtk project, a Tiled map, a text map, a GameMaker game or a WAD, its scene module, a text map's tile for each character or a Doom level's kind for each thing type, the files it writes and what it leaves out.
- Command palette entries for stepping, rewinding, the trace, recordings, the bottom tabs and importing.
- The kind panel lists every setting of each ability, and draws a ranged number as a slider that edits the running game as it moves.
- The play pane's picture: drawn by the browser, drawn by the server, or the game's terminal client in a terminal in the pane (xterm.js, over ssh on localhost at `--terminal-port`), where `F2` switches pictures and cells and `F3` steps through the cell sets.
- The game takes the keyboard when the play pane opens and after each of its controls; the play pane's game listens on localhost only.
- First release: Hearth in a browser (`Cauldron.Hearth.Web`, `mix hearth PATH`). The project tree; a scene's viewport with selecting, dragging things and points, placing kinds dragged in, painting tiles, zoom and pan; a rules module as a sheet with palette search; a kind's properties and abilities; the inspector; the code pane (CodeMirror 6 with the Elixir grammar); the problems list; the play pane running the game in the editor's node with pause, step and restart; the status bar; undo, redo and save; the command palette and keys.

### Changed

- The page's style names and text use American spelling (`center`).
