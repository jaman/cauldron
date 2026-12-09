defmodule Cauldron.Hearth.Web.Edits do
  @moduledoc """
  The operations (`Cauldron.Hearth.Operation`) the editor's gestures make, with the label
  each takes in the undo history: moving and placing things, moving points, painting
  tiles, editing a rule's statements and a kind's declarations, and changing any
  element's arguments and options from the inspector.

      Cauldron.Hearth.Web.Edits.move_thing("0:16.0", 25.5, 18.0)
      #=> {{:set_opt, "0:16.0", :at, "{25.5, 18.0}"}, "move a thing"}
  """

  alias Cauldron.Hearth.{Element, Source}
  alias Cauldron.Hearth.Source.Definition

  @type edit :: {Cauldron.Hearth.Operation.t(), String.t()}

  @doc "Moves the thing `id` to `{x, y}` tiles."
  @spec move_thing(String.t(), number(), number()) :: edit()
  def move_thing(id, x, y), do: {{:set_opt, id, :at, point(x, y)}, "move a thing"}

  @doc "Moves the point `id` to `{x, y}` tiles."
  @spec move_point(String.t(), number(), number()) :: edit()
  def move_point(id, x, y), do: {{:replace_arg, id, 1, point(x, y)}, "move a point"}

  @doc "Places a thing of `kind` at `{x, y}` in the scene `definition`: in the layer that holds its things, or a new `:play` layer."
  @spec place(Definition.t(), module(), number(), number()) :: edit()
  def place(%Definition{} = definition, kind, x, y) do
    statement = "thing #{Source.alias_name(definition, kind)}, at: #{point(x, y)}"

    case things_layer(definition) do
      nil ->
        {{:insert, {:end_of, definition.name}, "layer :play do\n#{statement}\nend"},
         "place #{short(kind)}"}

      layer ->
        {{:insert, {:last_in, layer.id}, statement}, "place #{short(kind)}"}
    end
  end

  @doc "Paints `cells` (`[column, row, character]`) of the tile layer `id`."
  @spec paint(String.t(), [[term()]]) :: edit()
  def paint(id, cells),
    do:
      {{:paint, id, Enum.map(cells, fn [column, row, character] -> {column, row, character} end)},
       "paint tiles"}

  @doc "Removes the element `id`."
  @spec remove(String.t()) :: edit()
  def remove(id), do: {{:remove, id}, "remove a statement"}

  @doc "Moves the element `id` up or down among its neighbors."
  @spec move(String.t(), String.t()) :: edit()
  def move(id, "up"), do: {{:move, id, :up}, "move up"}
  def move(id, "down"), do: {{:move, id, :down}, "move down"}

  @doc "Renames the rule `id`."
  @spec rename_rule(String.t(), String.t()) :: edit()
  def rename_rule(id, name),
    do: {{:replace_arg, id, 0, inspect(String.trim(name))}, "rename a rule"}

  @doc "Adds a rule to the end of `module`."
  @spec add_rule(module()) :: edit()
  def add_rule(module),
    do: {{:insert, {:end_of, module}, "rule \"a new rule\" do\non every(1.0)\nend"}, "add a rule"}

  @doc "Replaces the element `id` with `code`."
  @spec replace(String.t(), String.t()) :: edit()
  def replace(id, code), do: {{:replace, id, code}, "edit a statement"}

  @doc "Adds `code` as the last statement of the block of `id`."
  @spec add_statement(String.t(), String.t()) :: edit()
  def add_statement(id, code), do: {{:insert, {:last_in, id}, code}, "add a statement"}

  @doc "Sets argument `index` of `id` to `code`."
  @spec set_arg(String.t(), non_neg_integer(), String.t()) :: edit()
  def set_arg(id, index, code), do: {{:replace_arg, id, index, code}, "change an argument"}

  @doc "Sets option `key` of `id` to `code`; an empty `code` removes it."
  @spec set_opt(String.t(), atom(), String.t()) :: edit()
  def set_opt(id, key, code) do
    case String.trim(code) do
      "" -> {{:set_opt, id, key, nil}, "remove #{key}"}
      code -> {{:set_opt, id, key, code}, "set #{key}"}
    end
  end

  @doc "Adds a statement `code` to the end of `module`, after the statements of the same call when there are some."
  @spec add_declaration(Definition.t(), atom(), String.t()) :: edit()
  def add_declaration(%Definition{} = definition, call, code) do
    case definition.elements |> Enum.filter(&(&1.call == call)) |> List.last() do
      nil -> {{:insert, {:end_of, definition.name}, code}, "add #{call}"}
      last -> {{:insert, {:after, last.id}, code}, "add #{call}"}
    end
  end

  @doc "Code for the point `{x, y}`, rounded to hundredths of a tile."
  @spec point(number(), number()) :: String.t()
  def point(x, y), do: "{#{number(x)}, #{number(y)}}"

  defp number(value), do: value |> Kernel./(1) |> Float.round(2) |> Float.to_string()

  defp things_layer(definition) do
    layers =
      for %Element{call: :layer, block: block} = layer <- definition.elements,
          block != nil,
          do: layer

    Enum.find(layers, fn layer -> Enum.any?(layer.block, &(&1.call == :thing)) end) ||
      Enum.find(layers, &(Element.arg_value(&1, 0) == :play)) ||
      Enum.find(layers, fn layer -> not Enum.any?(layer.block, &(&1.call == :tiles)) end)
  end

  defp short(kind), do: kind |> Module.split() |> List.last()
end
