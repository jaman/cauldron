# Cauldron Hearth Web

Hearth, Cauldron's game editor, in a browser. It opens a game written with
[`cauldron_project`](../cauldron_project) and edits the game's own source through
[`cauldron_hearth`](../cauldron_hearth). Each change compiles into the running game as
it is made. Nothing is written to the game's files until you save.

## Running it

From this package's directory, name the game's directory:

```bash
mix hearth ../cauldron_examples/games/emberwick
```

The editor is at `http://localhost:4400`. The game also runs alone at
`http://localhost:4401/play`, the same world the play pane shows. `--port` and
`--play-port` change the ports. The editor listens on localhost only. Anyone who can open
it can change the game's code, and so run code on this machine.

## The editor

| Part | What it does |
| --- | --- |
| Project tree | Every module grouped by role (scenes, kinds, rules, art and the rest). Unsaved files carry a dot, files with problems a count. Kinds drag into a scene. |
| Scene viewport | The scene's tiles, things, points and zones drawn from the game's own pictures. Click selects; drag moves a thing or point (snapped to a tenth of a tile; Alt for none, Shift holds an axis); drop a kind to place it; pick a tile and paint (B); Delete removes; the wheel zooms; space-drag pans; F fits. |
| Rules sheet | Each rule a card with its trigger, filters and statements, each with its palette entry's sentence. Statements edit in place (Enter keeps, Escape drops), move, and remove. Typing in a rule's last field searches the palette. |
| Kind | Properties with their types and defaults, abilities with their settings, and the kind's other declarations, all editable. |
| Inspector | The selection's arguments and options as code fields, with adding an option, moving and removing. |
| Code pane | The module's code (CodeMirror 6, Elixir grammar). Typing changes the buffer; selecting anywhere selects the statement under the cursor; problems show at their lines. |
| Problems | The compiler's errors and warnings; each opens its file at its line. While a module does not compile, the game keeps the last version that did. |
| Play | The game drawn by its own client, in the editor's node: pause, step a tick, restart the scene or the round, go to a scene. The picture is drawn by the browser, by the server, or by the game's terminal client in a terminal in the pane. |
| Trace | Turned on, the game keeps what each tick ran. Paused, a scrubber goes back over the last 20 seconds: each tick's rules with what they bound and the actions they took, and every rule that ran in those ticks. A rule or action opens its line. Back 1 s and 5 s, and play on from the chosen tick. |
| Recordings | Record play from now and save it under `test/recordings` with checks, one a line: `end: game.warmth > 0`, `always: count(Wisp) < 20`, `tick 300: game.phase == :dusk`. Run every recording against the code as it is now; one that differs shows the first tick it differs at and what ran there. `mix cauldron.project.check` runs them too. |
| Players | Everyone in the running world, with robots and seats taken out; how many play in the play pane (each further one on the keys the game's `seat` gives it); adding a robot to a game that takes them; and opening the game to the network, with the addresses others join at in a browser or over ssh. The editor itself stays on this machine. |
| Import | A level from an LDtk project, a Tiled map, a text map, a GameMaker game's data file or a Doom WAD, written as a scene module, with a tile set and sheet of its own when it brings its own pictures. |
| Status bar | Compiled, compiling, or how many problems; how many files are unsaved; whether the game runs unsaved code; the latest change. |

Keys: ⌘S saves, ⌘Z and ⇧⌘Z undo and redo, ⌘K opens the commands, ⌘J shows or hides the
code pane, 1 to 4 (or F5) choose the Scene, Rules, Code and Play workspaces, `?` shows the
keys.

The colors come from `Cauldron.Hearth.Theme`. A game's `.hearth/settings.exs` can name
them, as `[theme: [light: "solarized light", dark: "tokyo night"]]`. The editor follows the
system's light or dark mode.

## Agents

The editor serves the Model Context Protocol at `/mcp` on its own port, so an agent edits
and plays the game through the same operations a person uses, while every open editor
shows each change. With Claude Code:

```bash
claude mcp add --transport http hearth http://localhost:4400/mcp
```

Its tools read the project, a file and its elements; apply the editor's operations, create
and save files, undo and redo the agent's own changes, and wait for the game to compile;
import levels; and play the running game — pause, step, restart, look at the world, seat
players that hold actions, turn the trace on and read it, rewind, record with checks, run
the recordings, and check an expression against the world. The endpoint answers requests
from this machine only.

## Building the script

The browser script is bundled into `priv/static/hearth.js`. After changing `assets/js`:

```bash
cd assets && npm install && cd .. && mix esbuild.install --if-missing && mix assets.build
```

## License

AGPL-3.0-only, with a commercial license for anyone who cannot publish their source: see
`LICENSE` and `COMMERCIAL.md`.
