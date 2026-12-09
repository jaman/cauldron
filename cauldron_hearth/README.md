# Cauldron Hearth

Hearth is Cauldron's game editor. This package is the part every front end shares. It
reads a game's Elixir source as scenes, kinds, rules and the rest. It changes the source
through operations that patch it, and compiles each change into the running game. The
browser editor is [`cauldron_hearth_web`](../cauldron_hearth_web).

A game written with [`cauldron_project`](../cauldron_project) is plain Elixir. Hearth
edits those files and nothing else. A game never depends on Hearth.

## Installation

```elixir
def deps do
  [
    {:cauldron_hearth, "~> 0.4.0"}
  ]
end
```

## Usage

Open a game. Its document server compiles it with `mix compile` in its own directory and
loads it into this node:

```elixir
{:ok, doc} = Cauldron.Hearth.Document.open("../cauldron_examples/games/emberwick")
Cauldron.Hearth.Document.subscribe("../cauldron_examples/games/emberwick")
```

Read a module. Each module in a file has a role from its `use` line, and each statement
is an element with its place in the text:

```elixir
buffer = Cauldron.Hearth.Document.buffer(doc, "lib/emberwick/square.ex")
[square] = buffer.source.modules
square.role
#=> :scene

Cauldron.Hearth.Read.scene(square, Emberwick)
#=> %{size: [48, 36], things: [%{id: "0:16.0", name: "Hearth", at: [24.0, 18.0], ...}, ...], ...}
```

Change it with an operation. The element is named by its id, and the buffer version says
which text the edit was aimed at:

```elixir
{:ok, %{version: version}} =
  Cauldron.Hearth.Document.apply(doc, "me", "lib/emberwick/square.ex", buffer.version,
    {:set_opt, "0:16.0", :at, "{25.5, 18.0}"}, "move the hearth")
```

The change goes into the file's buffer, compiles into the node, and is broadcast to every
subscriber as `{:hearth, {:buffer, file, version}}` and `{:hearth, {:status, status}}`.
Nothing is written until `save/2`:

```elixir
Cauldron.Hearth.Document.undo(doc, "me")
Cauldron.Hearth.Document.save(doc, :all)
```

## What it holds

| Module | What it does |
| --- | --- |
| `Cauldron.Hearth.Source` | Reads a file with Sourceror: modules, roles, aliases, elements with byte ranges |
| `Cauldron.Hearth.Element` | A statement: its call, arguments, options, block, range and literal values |
| `Cauldron.Hearth.Read` | What panels show: a scene's tiles, things, points and zones; rules as rows; a kind's properties and abilities; the palette with each entry's documentation |
| `Cauldron.Hearth.Operation` | Edits made into one patch each: replace, set an argument or option, remove, insert, move, paint a tile map, replace the whole text |
| `Cauldron.Hearth.Format` | The game's formatter settings, and code formatted to sit at a column |
| `Cauldron.Hearth.Patch` | A change to a text, its inverse, and the smallest patch between two texts |
| `Cauldron.Hearth.History` | One editor's undo and redo; an entry whose text was changed by someone else is refused |
| `Cauldron.Hearth.Buffer` | An open file: disk text, edited text, version, conflict |
| `Cauldron.Hearth.Document` | The document server: buffers, histories, compiling, file watching, PubSub |
| `Cauldron.Hearth.Game` | Opening a game: compiling it, putting it on the code path, finding its project and client |
| `Cauldron.Hearth.Compiler` | Compiling a buffer into the node, and bringing the running game's assets and things up to date |
| `Cauldron.Hearth.Theme` | Hearth's colors from words, legible on every surface it draws on, for the browser, terminals, VS Code and Neovim |

## License

AGPL-3.0-only, with a commercial license for anyone who cannot publish their source: see
`LICENSE` and `COMMERCIAL.md`. The theme modules come from ImachineTheme (Apache-2.0); see
`NOTICE`.
