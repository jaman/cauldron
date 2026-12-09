defmodule Cauldron.Hearth.Mcp.Json do
  @moduledoc """
  Values made plain for JSON: modules as their names (`"Emberwick.Keeper"`), other atoms
  as strings, tuples and sets as lists, structs as maps without `__struct__`, map keys as
  strings, and anything else JSON has no form for (functions, pids, references) as its
  inspected text.

      Cauldron.Hearth.Mcp.Json.plain(%{at: {1.0, 2.0}, kind: Emberwick.Keeper})
      #=> %{"at" => [1.0, 2.0], "kind" => "Emberwick.Keeper"}
  """

  @doc "`value` in a form `JSON.encode!/1` takes."
  @spec plain(term()) :: term()
  def plain(value) when is_boolean(value) or is_nil(value), do: value
  def plain(value) when is_atom(value), do: atom(value)
  def plain(value) when is_number(value) or is_binary(value), do: value
  def plain(%MapSet{} = set), do: set |> MapSet.to_list() |> Enum.map(&plain/1)
  def plain(%_{} = struct), do: struct |> Map.from_struct() |> plain()

  def plain(value) when is_map(value),
    do: Map.new(value, fn {key, item} -> {key(key), plain(item)} end)

  def plain(value) when is_list(value), do: Enum.map(value, &plain/1)
  def plain(value) when is_tuple(value), do: value |> Tuple.to_list() |> Enum.map(&plain/1)
  def plain(value), do: inspect(value)

  defp atom(atom) do
    case Atom.to_string(atom) do
      "Elixir." <> name -> name
      name -> name
    end
  end

  defp key(key) when is_binary(key), do: key
  defp key(key) when is_atom(key), do: atom(key)
  defp key(key), do: inspect(key)
end
