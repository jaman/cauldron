defmodule Cauldron.Hearth.Literal do
  @moduledoc """
  The value of code that is a literal, as Sourceror reads it: numbers, atoms, strings,
  lists, keyword lists, tuples, maps, negative numbers and module names, the names
  expanded through the module's aliases.

      {:ok, ast} = Sourceror.parse_string("{Hearth, at: {1.0, -2}}")
      Cauldron.Hearth.Literal.value(ast, %{Hearth: Emberwick.Hearth})
      #=> {:ok, {Emberwick.Hearth, [at: {1.0, -2}]}}
  """

  @type aliases :: %{atom() => module()}

  @doc "`{:ok, value}` for a literal, `:error` for any other code."
  @spec value(Macro.t(), aliases()) :: {:ok, term()} | :error
  def value({:__block__, _meta, [literal]}, aliases), do: value(literal, aliases)

  def value(literal, _aliases) when is_number(literal) or is_atom(literal) or is_binary(literal),
    do: {:ok, literal}

  def value(list, aliases) when is_list(list), do: all(list, aliases)
  def value({:-, _meta, [operand]}, aliases), do: negated(value(operand, aliases))

  def value({:__aliases__, _meta, [first | rest]}, aliases) when is_atom(first),
    do: {:ok, Module.concat([Map.get(aliases, first, first) | rest])}

  def value({:{}, _meta, items}, aliases) do
    with {:ok, values} <- all(items, aliases), do: {:ok, List.to_tuple(values)}
  end

  def value({:%{}, _meta, pairs}, aliases) do
    with {:ok, values} <- all(pairs, aliases), do: {:ok, Map.new(values)}
  end

  def value({left, right}, aliases) do
    with {:ok, left} <- value(left, aliases),
         {:ok, right} <- value(right, aliases),
         do: {:ok, {left, right}}
  end

  def value(_code, _aliases), do: :error

  @doc "Elixir code for `value`, as the formatter writes it."
  @spec code(term()) :: String.t()
  def code(value) when is_float(value), do: value |> Float.round(4) |> Float.to_string()

  def code(value),
    do: value |> inspect(limit: :infinity, printable_limit: :infinity) |> unprefixed()

  defp unprefixed("Elixir." <> name), do: name
  defp unprefixed(text), do: text

  defp negated({:ok, number}) when is_number(number), do: {:ok, -number}
  defp negated(_other), do: :error

  defp all(items, aliases) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, values} ->
      case value(item, aliases) do
        {:ok, value} -> {:cont, {:ok, [value | values]}}
        :error -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      :error -> :error
    end
  end
end
