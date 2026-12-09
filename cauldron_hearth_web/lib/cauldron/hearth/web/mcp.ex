defmodule Cauldron.Hearth.Web.Mcp do
  @moduledoc """
  Hearth's MCP endpoint over HTTP, at `/mcp` on the editor's port: the protocol's
  Streamable HTTP transport, every reply plain JSON. `POST` carries one JSON-RPC message,
  answered by `Cauldron.Hearth.Mcp` for the game the editor has open; a notification is
  answered `202` with no body. `GET` and `DELETE` are `405`, since the endpoint sends
  nothing unasked and keeps no sessions. A request whose `Origin` is not on this machine
  is refused with `403`.

      claude mcp add --transport http hearth http://localhost:4400/mcp
  """

  @behaviour Plug

  import Plug.Conn

  alias Cauldron.Hearth.{Document, Mcp}
  alias Cauldron.Hearth.Web

  @local ["localhost", "127.0.0.1", "[::1]", "::1"]

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: "POST"} = conn, _opts) do
    if local_origin?(conn), do: answer(conn), else: send_resp(conn, 403, "")
  end

  def call(conn, _opts), do: conn |> put_resp_header("allow", "POST") |> send_resp(405, "")

  defp answer(conn) do
    {:ok, body, conn} = read_body(conn, length: 64_000_000)

    case JSON.decode(body) do
      {:ok, %{} = message} ->
        {:ok, doc} = Document.open(Web.root())
        reply(conn, Mcp.handle(message, %{doc: doc, game: Document.game(doc)}))

      _not_a_message ->
        json(conn, 400, %{
          "jsonrpc" => "2.0",
          "id" => nil,
          "error" => %{"code" => -32_700, "message" => "the body is not one JSON-RPC message"}
        })
    end
  end

  defp reply(conn, nil), do: send_resp(conn, 202, "")
  defp reply(conn, message), do: json(conn, 200, message)

  defp json(conn, status, message) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, JSON.encode!(message))
  end

  defp local_origin?(conn) do
    case get_req_header(conn, "origin") do
      [] -> true
      [origin | _rest] -> URI.parse(origin).host in @local
    end
  end
end
