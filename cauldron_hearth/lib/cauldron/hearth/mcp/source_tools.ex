defmodule Cauldron.Hearth.Mcp.SourceTools do
  @moduledoc """
  The MCP tools that read and change the game's code, as the editor's panels do: through
  the document server's operations (`Cauldron.Hearth.Operation`), under the editor id
  `"mcp"`, so every editor open on the game shows each change and undo is the agent's own.

  `call/3` takes a tool's name, its arguments and `%{doc, game}`, and gives `{:ok, data}`
  or `{:error, message}`. `Cauldron.Hearth.Mcp.Tools` lists them.
  """

  alias Cauldron.Hearth.{Document, Import}
  alias Cauldron.Hearth.Mcp.Operations

  @editor "mcp"
  @wait_ms 30_000

  @doc "Runs source tool `name` with `args` against `context`."
  @spec call(String.t(), map(), %{doc: GenServer.server(), game: Cauldron.Hearth.Game.t()}) ::
          {:ok, term()} | {:error, String.t()}
  def call("summary", _args, %{doc: doc}), do: {:ok, Document.summary(doc)}

  def call("read_file", %{"file" => file}, %{doc: doc}) do
    with {:ok, buffer} <- buffer(doc, file) do
      {:ok,
       %{
         file: file,
         version: buffer.version,
         text: buffer.text,
         unsaved: buffer.text != buffer.disk
       }}
    end
  end

  def call("elements", %{"file" => file}, %{doc: doc}) do
    with {:ok, buffer} <- buffer(doc, file) do
      {:ok,
       %{
         file: file,
         version: buffer.version,
         error: buffer.source.error,
         modules:
           for module <- buffer.source.modules do
             %{
               name: module.name,
               role: module.role,
               line: module.line,
               elements: Enum.map(module.elements, &element/1)
             }
           end
       }}
    end
  end

  def call("edit", %{"file" => file, "operation" => operation} = args, %{doc: doc}) do
    with {:ok, buffer} <- buffer(doc, file),
         {:ok, operation} <- Operations.read(operation) do
      version = Map.get(args, "version", buffer.version)

      Document.apply(
        doc,
        @editor,
        file,
        version,
        operation,
        Map.get(args, "label", "an agent's edit")
      )
    end
  end

  def call("create_file", %{"file" => file, "text" => text}, %{doc: doc}),
    do: done(Document.create(doc, file, text))

  def call("save", %{"file" => file}, %{doc: doc}), do: done(Document.save(doc, file))
  def call("save", _args, %{doc: doc}), do: done(Document.save(doc, :all))
  def call("undo", _args, %{doc: doc}), do: Document.undo(doc, @editor)
  def call("redo", _args, %{doc: doc}), do: Document.redo(doc, @editor)

  def call("wait_compiled", args, %{doc: doc, game: game}),
    do: compiled(doc, game.root, Map.get(args, "timeout_ms", @wait_ms))

  def call("import", %{"path" => path, "module" => module} = args, %{doc: doc, game: game}) do
    full = Path.expand(path, game.root)

    with {:ok, levels} <- Import.levels(full),
         {:ok, plan} <-
           Import.plan(
             game,
             full,
             Map.get(args, "level") || List.first(levels),
             import_options(args, module, doc)
           ),
         :ok <- Import.write(doc, game, plan) do
      {:ok,
       %{
         scene: plan.scene.file,
         tiles: plan.tiles && plan.tiles.file,
         assets: Enum.map(plan.assets, & &1.path),
         report: plan.report
       }}
    end
  end

  def call(name, _args, _context), do: {:error, "#{name} is missing an argument"}

  defp buffer(doc, file) do
    case Document.buffer(doc, file) do
      nil -> {:error, "no file #{file} in the game"}
      buffer -> {:ok, buffer}
    end
  end

  defp element(element) do
    %{
      id: element.id,
      call: element.call,
      line: element.line,
      end_line: element.end_line,
      args: Enum.map(element.args, & &1.text),
      opts: Map.new(element.opts, &{&1.key, &1.text}),
      text: if(element.block == nil, do: element.text),
      block: element.block && Enum.map(element.block, &element/1)
    }
  end

  defp done(:ok), do: {:ok, "done"}
  defp done({:error, message}), do: {:error, message}

  defp compiled(doc, root, timeout) do
    Document.subscribe(root)

    try do
      case Document.summary(doc).status do
        :compiling -> await_status(doc, System.monotonic_time(:millisecond) + timeout)
        _settled -> {:ok, settled(doc)}
      end
    after
      Phoenix.PubSub.unsubscribe(Cauldron.Hearth.PubSub, Document.topic(root))
    end
  end

  defp await_status(doc, deadline) do
    left = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {:hearth, {:status, :compiling}} -> await_status(doc, deadline)
      {:hearth, {:status, _status}} -> {:ok, settled(doc)}
      {:hearth, _other} -> await_status(doc, deadline)
    after
      left -> {:error, "still compiling after #{div(left, 1000)} seconds"}
    end
  end

  defp settled(doc) do
    summary = Document.summary(doc)
    %{status: summary.status, problems: summary.problems}
  end

  defp import_options(args, module, doc) do
    summary = Document.summary(doc)

    kinds =
      for file <- summary.files, module <- file.modules, module.role == :kind, do: module.name

    [
      module: Module.concat([module]),
      kinds: kinds,
      types:
        Map.new(Map.get(args, "types", %{}), fn {type, kind} ->
          {String.to_integer(type), Module.concat([kind])}
        end),
      tiles: args["tiles"] && Module.concat([args["tiles"]]),
      legend:
        Map.new(Map.get(args, "legend", %{}), fn {char, tile} -> {char, String.to_atom(tile)} end)
    ]
  end
end
