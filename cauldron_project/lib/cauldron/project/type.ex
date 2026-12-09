defmodule Cauldron.Project.Type do
  @moduledoc """
  The types a property, a global, a table column, tile data or an ability setting
  declares.

  | Type | Values |
  | --- | --- |
  | `:number` | any number |
  | `{:number, low, high}` | a number from `low` to `high`, which an editor shows as a slider |
  | `:integer` | whole numbers |
  | `:text` | strings |
  | `:boolean` | `true` or `false` |
  | `{:choice, [atom]}` | one of the atoms |
  | `:atom` | any atom |
  | `:point` | `{x, y}`, numbers |
  | `:color` | `"#rrggbb"` or `{r, g, b}` |
  | `:kind` or `{:kind, [module]}` | a kind module, or one of those |
  | `:art`, `:sound`, `:mood`, `:scene` | an art name, a sound name, a mood name, a scene module |
  | `{:row, table}` | a row name of a `Cauldron.Table` |
  | `{:list, type}` | a list of values of `type` |
  | `:any` | anything |

      Cauldron.Project.Type.valid?(:integer, 3)
      #=> true
  """

  @type t ::
          :number
          | :integer
          | :text
          | :boolean
          | :atom
          | :point
          | :color
          | :kind
          | :art
          | :sound
          | :mood
          | :scene
          | :any
          | {:number, number(), number()}
          | {:choice, [atom()]}
          | {:kind, [module()]}
          | {:row, module()}
          | {:list, t()}

  @named [
    :number,
    :integer,
    :text,
    :boolean,
    :atom,
    :point,
    :color,
    :kind,
    :art,
    :sound,
    :mood,
    :scene,
    :any
  ]

  @doc "Whether `type` is a type this module knows."
  @spec type?(term()) :: boolean()
  def type?(type) when type in @named, do: true
  def type?({:number, low, high}) when is_number(low) and is_number(high), do: low < high
  def type?({:choice, choices}) when is_list(choices), do: Enum.all?(choices, &is_atom/1)
  def type?({:kind, kinds}) when is_list(kinds), do: Enum.all?(kinds, &is_atom/1)
  def type?({:row, table}) when is_atom(table), do: true
  def type?({:list, type}), do: type?(type)
  def type?(_other), do: false

  @doc "Whether `value` is of `type`; `nil` is a value of every type but `:boolean`."
  @spec valid?(t(), term()) :: boolean()
  def valid?(:boolean, value), do: is_boolean(value)
  def valid?(_type, nil), do: true
  def valid?(:number, value), do: is_number(value)

  def valid?({:number, low, high}, value),
    do: is_number(value) and value >= low and value <= high

  def valid?(:integer, value), do: is_integer(value)
  def valid?(:text, value), do: is_binary(value)
  def valid?(:atom, value), do: is_atom(value)
  def valid?(:point, {x, y}), do: is_number(x) and is_number(y)
  def valid?(:color, "#" <> hex), do: byte_size(hex) in [3, 6, 8]
  def valid?(:color, {r, g, b}), do: Enum.all?([r, g, b], &(&1 in 0..255))
  def valid?(:kind, value), do: is_atom(value)
  def valid?({:kind, kinds}, value), do: value in kinds
  def valid?({:choice, choices}, value), do: value in choices
  def valid?({:row, _table}, value), do: is_atom(value)
  def valid?({:list, type}, values) when is_list(values), do: Enum.all?(values, &valid?(type, &1))
  def valid?(type, value) when type in [:art, :sound, :mood], do: is_atom(value)
  def valid?(:scene, value), do: is_atom(value)
  def valid?(:any, _value), do: true
  def valid?(_type, _value), do: false

  @doc "How a value of `type` is written in a message: `\"an integer\"`."
  @spec describe(t()) :: String.t()
  def describe(:integer), do: "an integer"
  def describe(:number), do: "a number"
  def describe({:number, low, high}), do: "a number from #{low} to #{high}"
  def describe(:text), do: "text"
  def describe(:boolean), do: "true or false"
  def describe(:point), do: "a point {x, y}"
  def describe(:color), do: "a color"
  def describe({:choice, choices}), do: "one of #{inspect(choices)}"
  def describe({:kind, kinds}), do: "one of the kinds #{inspect(kinds)}"
  def describe({:list, type}), do: "a list of #{describe(type)}"
  def describe(type), do: "a value of type #{inspect(type)}"
end
