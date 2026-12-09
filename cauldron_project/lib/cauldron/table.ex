defmodule Cauldron.Table do
  @moduledoc """
  A table: content in rows — fuels, items, waves, shop stock — with typed columns.

      defmodule Emberwick.Fuels do
        use Cauldron.Table

        column :warmth, :integer
        column :burns, :number
        column :art, :art

        row :ember, warmth: 1, burns: 3.0, art: :ember
        row :kindling, warmth: 2, burns: 6.0, art: :kindling
        row :oak, warmth: 3, burns: 12.0, art: :oak
      end

      Emberwick.Fuels.warmth(:oak)
      #=> 3

  The module gets a function per column, taking a row name, and `rows/0` (the row names
  in order) and `row/1` (a row as a map). `rows csv: "priv/tables/waves.csv"` reads the
  rows from a CSV under the project at compile time instead: a header naming `name` and
  the columns, one row a line. A column may be a formula: `column :heat, formula: fn row
  -> row.warmth * row.burns end`, computed from the row's other columns.

  Tables do not change while a game runs.
  """

  alias Cauldron.Project.{Declare, Type}

  defmacro __using__(_opts) do
    quote do
      import Cauldron.Table, only: [column: 1, column: 2, row: 2, rows: 1]
      Module.register_attribute(__MODULE__, :cauldron_columns, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_rows, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_formulas, accumulate: true)
      @before_compile Cauldron.Table
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    columns = env.module |> Module.get_attribute(:cauldron_columns) |> Enum.reverse()
    rows = env.module |> Module.get_attribute(:cauldron_rows) |> Enum.reverse()
    formulas = env.module |> Module.get_attribute(:cauldron_formulas) |> Enum.reverse()

    accessors =
      for {name, _type} <- columns do
        quote do
          @doc "The `#{unquote(name)}` of row `row`."
          @spec unquote(name)(atom()) :: term()
          def unquote(name)(row), do: Map.fetch!(row(row), unquote(name))
        end
      end

    formula_defs =
      for {name, function} <- formulas do
        quote do
          @doc "The `#{unquote(name)}` of row `row`, computed from its other columns."
          @spec unquote(name)(atom()) :: term()
          def unquote(name)(row), do: unquote(function).(row(row))
        end
      end

    quote do
      @doc false
      def __cauldron__(:role), do: :table
      def __cauldron__(:columns), do: unquote(Macro.escape(columns))

      @doc "The row names, in order."
      @spec rows() :: [atom()]
      def rows, do: unquote(Enum.map(rows, &elem(&1, 0)))

      @doc "Row `name` as a map of its columns; raises `KeyError` for no such row."
      @spec row(atom()) :: map()
      def row(name), do: Map.fetch!(unquote(Macro.escape(Map.new(rows))), name)

      unquote_splicing(accessors)
      unquote_splicing(formula_defs)
    end
  end

  @doc "A column of a type, or a formula: `column :heat, formula: fn row -> ... end`."
  defmacro column(name, type_or_formula \\ :any)

  defmacro column(name, formula: function) do
    quote do: @cauldron_formulas({unquote(name), unquote(Macro.escape(function))})
  end

  defmacro column(name, type) do
    line = __CALLER__.line

    quote do
      unquote(Declare).check!(
        unquote(Type).type?(unquote(type)),
        {__ENV__.file, unquote(line)},
        "#{inspect(unquote(type))} is not a type"
      )

      @cauldron_columns {unquote(name), unquote(type)}
    end
  end

  @doc "A row."
  defmacro row(name, values) do
    line = __CALLER__.line

    quote do
      Cauldron.Table.__row__(
        __MODULE__,
        unquote(name),
        unquote(values),
        {__ENV__.file, unquote(line)}
      )
    end
  end

  @doc "Rows read from a CSV file under the project, at compile time."
  defmacro rows(csv: path) do
    line = __CALLER__.line

    quote do
      @external_resource Path.join(File.cwd!(), unquote(path))
      Cauldron.Table.__csv__(__MODULE__, unquote(path), {__ENV__.file, unquote(line)})
    end
  end

  @doc false
  def __row__(module, name, values, at) do
    columns = module |> Module.get_attribute(:cauldron_columns) |> Map.new()

    for {column, value} <- values do
      type = Map.get(columns, column) || Declare.fail!(at, "#{inspect(column)} is not a column")

      Declare.check!(
        Type.valid?(type, value),
        at,
        "#{inspect(column)} is #{Type.describe(type)}, got #{inspect(value)}"
      )
    end

    defaults = Map.new(columns, fn {column, _type} -> {column, nil} end)
    Module.put_attribute(module, :cauldron_rows, {name, Map.merge(defaults, Map.new(values))})
  end

  @doc false
  def __csv__(module, path, at) do
    file = Path.join(File.cwd!(), path)
    Declare.check!(File.exists?(file), at, "no table file #{file}")
    columns = module |> Module.get_attribute(:cauldron_columns) |> Map.new()
    [header | lines] = file |> File.read!() |> String.split(~r/\r?\n/, trim: true)
    names = header |> String.split(",") |> Enum.map(&(&1 |> String.trim() |> String.to_atom()))
    Declare.check!(hd(names) == :name, at, "a table file's first column is name")

    for line <- lines do
      [name | values] = line |> String.split(",") |> Enum.map(&String.trim/1)

      values =
        names
        |> tl()
        |> Enum.zip(values)
        |> Enum.map(fn {column, text} ->
          {column, parse(Map.get(columns, column, :text), text)}
        end)

      __row__(module, String.to_atom(name), values, at)
    end
  end

  defp parse(:integer, text), do: String.to_integer(text)
  defp parse(:number, text), do: text |> Float.parse() |> elem(0)
  defp parse(:boolean, text), do: text in ["true", "yes", "1"]
  defp parse(type, text) when type in [:atom, :art, :sound, :mood], do: String.to_atom(text)
  defp parse({:choice, _choices}, text), do: String.to_atom(text)
  defp parse({:row, _table}, text), do: String.to_atom(text)
  defp parse(_type, text), do: text
end
