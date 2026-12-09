defmodule Cauldron.Hearth.Mcp.Operations do
  @moduledoc """
  A `Cauldron.Hearth.Operation` read from its JSON form, an object naming its `kind`:

    * `{"kind": "replace", "id", "code"}`
    * `{"kind": "replace_arg", "id", "index", "code"}`
    * `{"kind": "set_opt", "id", "key", "code"}`, `code` `null` or left out to remove the option
    * `{"kind": "remove", "id"}`
    * `{"kind": "insert", "anchor", "code"}`, `anchor` one of `{"after": id}`,
      `{"before": id}`, `{"first_in": id}`, `{"last_in": id}` or `{"end_of": "Module"}`
    * `{"kind": "move", "id", "direction"}`, `"up"` or `"down"`
    * `{"kind": "paint", "id", "cells"}`, `cells` `[[column, row, "character"], ...]`
    * `{"kind": "text", "text"}`, the whole file

      {:ok, {:set_opt, "0:16.0", :at, "{25.0, 18.0}"}} =
        Cauldron.Hearth.Mcp.Operations.read(%{"kind" => "set_opt", "id" => "0:16.0", "key" => "at", "code" => "{25.0, 18.0}"})
  """

  @doc "The operation `json` describes, or `{:error, message}`."
  @spec read(map()) :: {:ok, Cauldron.Hearth.Operation.t()} | {:error, String.t()}
  def read(%{"kind" => "replace", "id" => id, "code" => code}), do: {:ok, {:replace, id, code}}

  def read(%{"kind" => "replace_arg", "id" => id, "index" => index, "code" => code})
      when is_integer(index),
      do: {:ok, {:replace_arg, id, index, code}}

  def read(%{"kind" => "set_opt", "id" => id, "key" => key, "code" => code}),
    do: {:ok, {:set_opt, id, String.to_atom(key), code}}

  def read(%{"kind" => "set_opt", "id" => id, "key" => key}),
    do: {:ok, {:set_opt, id, String.to_atom(key), nil}}

  def read(%{"kind" => "remove", "id" => id}), do: {:ok, {:remove, id}}

  def read(%{"kind" => "insert", "anchor" => anchor, "code" => code}) do
    with {:ok, anchor} <- anchor(anchor), do: {:ok, {:insert, anchor, code}}
  end

  def read(%{"kind" => "move", "id" => id, "direction" => direction})
      when direction in ["up", "down"],
      do: {:ok, {:move, id, String.to_existing_atom(direction)}}

  def read(%{"kind" => "paint", "id" => id, "cells" => cells}) when is_list(cells) do
    if Enum.all?(
         cells,
         &match?(
           [column, row, char] when is_integer(column) and is_integer(row) and is_binary(char),
           &1
         )
       ),
       do: {:ok, {:paint, id, Enum.map(cells, &List.to_tuple/1)}},
       else: {:error, "paint takes cells as [column, row, \"character\"]"}
  end

  def read(%{"kind" => "text", "text" => text}) when is_binary(text), do: {:ok, {:text, text}}

  def read(%{"kind" => kind}),
    do: {:error, "operation #{kind} is missing a field or has a wrong one"}

  def read(_other), do: {:error, "an operation names its kind"}

  defp anchor(%{"end_of" => module}) when is_binary(module),
    do: {:ok, {:end_of, Module.concat([module])}}

  defp anchor(anchor) when is_map(anchor) and map_size(anchor) == 1 do
    case Map.to_list(anchor) do
      [{place, id}] when place in ["after", "before", "first_in", "last_in"] and is_binary(id) ->
        {:ok, {String.to_existing_atom(place), id}}

      _other ->
        {:error,
         "an anchor is after, before, first_in or last_in an element id, or end_of a module"}
    end
  end

  defp anchor(_other),
    do: {:error, "an anchor is one key: after, before, first_in, last_in or end_of"}
end
