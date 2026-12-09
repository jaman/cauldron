defmodule Cauldron.Hearth.Mcp.Tools do
  @moduledoc """
  The tools Hearth's MCP endpoint offers: reading and changing the game's code through
  the editor's operations (`Cauldron.Hearth.Mcp.SourceTools`), and playing, tracing,
  rewinding, recording and checking the game running in the editor
  (`Cauldron.Hearth.Mcp.PlayTools`), and building it and making its credits
  (`Cauldron.Hearth.Mcp.BuildTools`).

      Cauldron.Hearth.Mcp.Tools.definitions()
      Cauldron.Hearth.Mcp.Tools.call("look", %{}, %{doc: doc, game: game})
  """

  alias Cauldron.Hearth.Mcp.{BuildTools, PlayTools, SourceTools}

  @string %{"type" => "string"}
  @file_arg %{
    "type" => "string",
    "description" => "A path under the game, such as lib/emberwick/square.ex"
  }
  @player %{"type" => "string", "description" => "The seat's player id, such as agent"}

  @source [
    {"summary",
     "The game's files with their modules and roles, which are unsaved, the compile status, and every compile problem by file.",
     %{}, []},
    {"read_file", "A file's text and its version, which edit takes.", %{"file" => @file_arg},
     ["file"]},
    {"elements",
     "The elements the editor recognizes in a file: each module's calls with their ids, lines, arguments, options and do-block statements. Operations name elements by these ids.",
     %{"file" => @file_arg}, ["file"]},
    {"edit",
     "Applies one editor operation to a file, as the editor's panels do; every open editor shows it. operation is an object with kind: replace {id, code}, replace_arg {id, index, code}, set_opt {id, key, code or null}, remove {id}, insert {anchor: {after|before|first_in|last_in: id} or {end_of: Module}, code}, move {id, direction up|down}, paint {id, cells [[column, row, character]]}, or text {text}, the whole file. The edit is unsaved until save.",
     %{
       "file" => @file_arg,
       "operation" => %{"type" => "object"},
       "version" => %{
         "type" => "integer",
         "description" => "The version read; the latest when left out"
       },
       "label" => @string
     }, ["file", "operation"]},
    {"create_file", "Adds a new module file under lib/, unsaved.",
     %{"file" => @file_arg, "text" => @string}, ["file", "text"]},
    {"save", "Saves a file, or every unsaved file when none is named.", %{"file" => @file_arg},
     []},
    {"undo", "Undoes this agent's latest edit.", %{}, []},
    {"redo", "Redoes this agent's latest undone edit.", %{}, []},
    {"wait_compiled",
     "Waits until the editor has compiled the latest changes into the running game; the status and the problems.",
     %{"timeout_ms" => %{"type" => "integer"}}, []},
    {"import",
     "Imports a level as a scene module: an LDtk project, a Tiled map, a text map (with tiles, a tile set module, and legend, character to tile name), a GameMaker data file or a Doom WAD (with types, thing type to kind module). Writes and saves the files; the report says what was left out.",
     %{
       "path" => %{
         "type" => "string",
         "description" => "The file, relative to the game or absolute"
       },
       "level" => @string,
       "module" => %{
         "type" => "string",
         "description" => "The scene module to write, such as Emberwick.Cave"
       },
       "tiles" => @string,
       "legend" => %{"type" => "object"},
       "types" => %{"type" => "object"}
     }, ["path", "module"]}
  ]

  @play [
    {"play",
     "Controls the running game: pause, resume, step (ticks, while paused), restart_scene, restart_game, or go_to a scene module.",
     %{
       "action" => %{
         "type" => "string",
         "enum" => ~w(pause resume step restart_scene restart_game go_to)
       },
       "ticks" => %{"type" => "integer"},
       "scene" => @string
     }, ["action"]},
    {"look",
     "The running game's world: its scene, tick, globals, players, seats, whether it is paused, the ticks it keeps, and each thing's id, kind, place, state and properties.",
     %{}, []},
    {"seat", "Seats a player with no screen in the running game, starting it if no one plays.",
     %{"player" => @player}, ["player"]},
    {"hold",
     "Makes a seat hold these actions, and nothing else, from the next tick on; an empty list lets go of everything.",
     %{"player" => @player, "actions" => %{"type" => "array", "items" => @string}},
     ["player", "actions"]},
    {"unseat", "Takes a seat out of the game.", %{"player" => @player}, ["player"]},
    {"trace", "Turns the trace on or off.", %{"on" => %{"type" => "boolean"}}, ["on"]},
    {"traced",
     "The rules a tick ran, with what they bound, their actions and lines: the last tick, or a kept tick.",
     %{"tick" => %{"type" => "integer"}}, []},
    {"rewind", "Puts the game back a number of seconds, or to a kept tick, paused.",
     %{"seconds" => %{"type" => "number"}, "tick" => %{"type" => "integer"}}, []},
    {"record", "Starts recording play from now; save_recording writes it.", %{}, []},
    {"save_recording",
     "Writes the play since record as test/recordings/NAME.terms with checks, one a line as end: EXPRESSION, always: EXPRESSION or tick N: EXPRESSION, and runs it.",
     %{"name" => @string, "checks" => %{"type" => "array", "items" => @string}}, ["name"]},
    {"run_recordings",
     "Runs every recording against the code now; for one that differs, the first tick it differs at and what ran there.",
     %{}, []},
    {"check",
     "The value of a rule expression in the game's words in the running world now, such as game.warmth > 2 or count(Wisp).",
     %{"expression" => @string}, ["expression"]}
  ]

  @build [
    {"build",
     "Writes the code that starts the game on each target: terminal, ssh, browser and desktop as Mix tasks (unsaved in the editor), macos (drawn by the graphics card), ios and android as apps mix cauldron_native.build makes; adds the dependencies to mix.exs and the native config. settings by target: browser {port, ip: localhost|any}, ssh {port}, native {id, name}; an app target needs native.id.",
     %{
       "targets" => %{"type" => "array", "items" => @string},
       "settings" => %{"type" => "object"}
     }, ["targets"]},
    {"credits",
     "Makes the game's credits module from what the project uses (Studio models with their licenses, art, songs and bundles, sampled instruments, dependencies), keeps lines of its own groups, and names it in the project; the title then has a Credits page.",
     %{}, []}
  ]

  @source_names Enum.map(@source, &elem(&1, 0))
  @build_names Enum.map(@build, &elem(&1, 0))
  @play_names Enum.map(@play, &elem(&1, 0))

  @doc "Every tool's MCP definition: its name, description and input schema."
  @spec definitions() :: [map()]
  def definitions do
    for {name, description, properties, required} <- @source ++ @play ++ @build do
      %{
        "name" => name,
        "description" => description,
        "inputSchema" => %{"type" => "object", "properties" => properties, "required" => required}
      }
    end
  end

  @doc "Runs tool `name` with `args` against `%{doc, game}`."
  @spec call(String.t(), map(), map()) :: {:ok, term()} | {:error, String.t()}
  def call(name, args, context) when name in @source_names,
    do: SourceTools.call(name, args, context)

  def call(name, args, context) when name in @play_names, do: PlayTools.call(name, args, context)

  def call(name, args, context) when name in @build_names,
    do: BuildTools.call(name, args, context)

  def call(name, _args, _context), do: {:error, "no tool named #{name}"}
end
