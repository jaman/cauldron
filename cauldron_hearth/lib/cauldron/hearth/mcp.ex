defmodule Cauldron.Hearth.Mcp do
  @moduledoc """
  The Model Context Protocol answers of Hearth's MCP endpoint, whatever carries them:
  `handle/2` answers one decoded JSON-RPC 2.0 message for the game open in `%{doc,
  game}` — `initialize`, `ping`, `tools/list` and `tools/call` — and gives the reply, or
  `nil` for a notification. The tools are `Cauldron.Hearth.Mcp.Tools`'; a tool's result
  is its data as JSON text and as structured content, and a tool that fails answers with
  `isError` and the reason.

      Cauldron.Hearth.Mcp.handle(%{"jsonrpc" => "2.0", "id" => 1, "method" => "tools/list"}, context)
  """

  alias Cauldron.Hearth.Mcp.{Json, Tools}

  @protocol_version "2025-06-18"
  @method_not_found -32_601
  @invalid_params -32_602

  @doc "The reply to `message`, or `nil` when it needs none."
  @spec handle(map(), %{doc: GenServer.server(), game: Cauldron.Hearth.Game.t()}) :: map() | nil
  def handle(%{"method" => "initialize", "id" => id} = message, context) do
    result(id, %{
      "protocolVersion" => get_in(message, ["params", "protocolVersion"]) || @protocol_version,
      "capabilities" => %{"tools" => %{}},
      "serverInfo" => %{"name" => "hearth", "version" => version()},
      "instructions" =>
        "Hearth edits and plays the Cauldron game #{inspect(context.game.project)} at #{context.game.root}. Read files and elements, change them with edit, save, then wait_compiled; seat a player and hold actions to play; look, check and traced to see what happened."
    })
  end

  def handle(%{"method" => "ping", "id" => id}, _context), do: result(id, %{})

  def handle(%{"method" => "tools/list", "id" => id}, _context),
    do: result(id, %{"tools" => Tools.definitions()})

  def handle(
        %{"method" => "tools/call", "id" => id, "params" => %{"name" => name} = params},
        context
      ) do
    arguments = Map.get(params, "arguments") || %{}
    result(id, tool_result(Tools.call(name, arguments, context)))
  end

  def handle(%{"method" => "tools/call", "id" => id}, _context),
    do: failure(id, @invalid_params, "tools/call needs a tool name")

  def handle(%{"method" => method, "id" => id}, _context),
    do: failure(id, @method_not_found, "unknown method #{method}")

  def handle(_notification, _context), do: nil

  defp tool_result({:ok, data}) do
    plain = Json.plain(data)

    %{
      "content" => [%{"type" => "text", "text" => JSON.encode!(plain)}],
      "structuredContent" => if(is_map(plain), do: plain, else: %{"result" => plain}),
      "isError" => false
    }
  end

  defp tool_result({:error, message}),
    do: %{"content" => [%{"type" => "text", "text" => message}], "isError" => true}

  defp result(id, result), do: %{"jsonrpc" => "2.0", "id" => id, "result" => result}

  defp failure(id, code, message),
    do: %{"jsonrpc" => "2.0", "id" => id, "error" => %{"code" => code, "message" => message}}

  defp version, do: :cauldron_hearth |> Application.spec(:vsn) |> to_string()
end
