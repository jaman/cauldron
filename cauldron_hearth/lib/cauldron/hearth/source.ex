defmodule Cauldron.Hearth.Source do
  @moduledoc """
  A file read for editing: its text, and each module defined in it
  (`Cauldron.Hearth.Source.Definition`) with what its `use` line makes it and its
  statements as elements (`Cauldron.Hearth.Element`), each with its place in the text.

      source = Cauldron.Hearth.Source.read(File.read!("lib/emberwick/square.ex"))
      [square] = source.modules
      square.role
      #=> :scene

  A file that does not parse has `error` set to `{line, message}` and no modules. A
  module nested in another is a definition of its own, and a statement of the outer one.
  """

  alias Cauldron.Hearth.{Element, Literal, Text}
  alias Cauldron.Hearth.Element.Arg

  @enforce_keys [:text, :index]
  defstruct [:text, :index, modules: [], error: nil]

  @type t :: %__MODULE__{
          text: String.t(),
          index: Text.t(),
          modules: [__MODULE__.Definition.t()],
          error: {pos_integer(), String.t()} | nil
        }

  @roles %{
    Cauldron.Project => :project,
    Cauldron.Project.Client => :client,
    Cauldron.Kind => :kind,
    Cauldron.Family => :family,
    Cauldron.Scene => :scene,
    Cauldron.Scene3D => :scene_3d,
    Cauldron.Rules => :rules,
    Cauldron.Rules.Palette => :palette,
    Cauldron.Ability => :ability,
    Cauldron.Art => :art,
    Cauldron.Tiles => :tiles,
    Cauldron.Table => :table,
    Cauldron.Sequence => :sequence,
    Cauldron.Motion => :motion,
    Cauldron.Screen => :screen,
    Cauldron.Talk => :talk,
    Cauldron.Sounds => :sounds,
    Cauldron.Song => :song,
    Cauldron.Soundtrack => :soundtrack
  }

  @structure [:__block__, :__aliases__, :{}, :%{}, :%, :., :fn, :&, :^, :"::", :<<>>, :__cursor__]

  defmodule Definition do
    @moduledoc """
    A module defined in a file: its name, its role from its `use` line (`:kind`,
    `:scene`, `:rules` and the rest, or `:code` for any other module), the options of
    that `use` line, the aliases it declares, its first line of `@moduledoc`, its bytes,
    where a statement added at its end goes (`body_end`, the start of the line of its
    `end`), the column its statements start at, and its statements.
    """

    @enforce_keys [:index, :name, :role, :range, :line, :body_end, :indent]
    defstruct [
      :index,
      :name,
      :role,
      :range,
      :line,
      :body_end,
      :indent,
      use_opts: [],
      aliases: %{},
      doc: nil,
      elements: []
    ]

    @type t :: %__MODULE__{
            index: non_neg_integer(),
            name: module(),
            role: atom(),
            range: Element.range(),
            line: pos_integer(),
            body_end: non_neg_integer(),
            indent: non_neg_integer(),
            use_opts: keyword(),
            aliases: Literal.aliases(),
            doc: String.t() | nil,
            elements: [Element.t()]
          }
  end

  @doc "`text` read."
  @spec read(String.t()) :: t()
  def read(text) do
    index = Text.index(text)
    source = %__MODULE__{text: text, index: index}

    case Sourceror.parse_string(text) do
      {:ok, ast} -> %{source | modules: definitions(ast, index, [], [])}
      {:error, error} -> %{source | error: error(error)}
    end
  rescue
    error -> %{source_of(text) | error: {1, Exception.message(error)}}
  end

  @doc "The module of `source` named `name`, or `nil`."
  @spec module(t(), module()) :: Definition.t() | nil
  def module(%__MODULE__{modules: modules}, name), do: Enum.find(modules, &(&1.name == name))

  @doc "The element `id`, or `nil`."
  @spec element(t(), String.t()) :: Element.t() | nil
  def element(%__MODULE__{modules: modules}, id) do
    with [module_index, _path] <- String.split(id, ":", parts: 2),
         {index, ""} <- Integer.parse(module_index),
         %Definition{} = module <- Enum.find(modules, &(&1.index == index)) do
      module.elements |> Element.flatten() |> Enum.find(&(&1.id == id))
    else
      _other -> nil
    end
  end

  @doc "The innermost element whose bytes hold `offset`, or `nil`."
  @spec element_at(t(), non_neg_integer()) :: Element.t() | nil
  def element_at(%__MODULE__{modules: modules}, offset) do
    modules
    |> Enum.flat_map(&Element.flatten(&1.elements))
    |> Enum.filter(fn %{range: {from, to}} -> from <= offset and offset < to end)
    |> Enum.min_by(fn %{range: {from, to}} -> to - from end, fn -> nil end)
  end

  @doc "The outermost element starting between `from` and `to`, or `nil`."
  @spec element_starting(t(), non_neg_integer(), non_neg_integer()) :: Element.t() | nil
  def element_starting(%__MODULE__{modules: modules}, from, to) do
    modules
    |> Enum.flat_map(&Element.flatten(&1.elements))
    |> Enum.filter(fn %{range: {start, _end}} -> start >= from and start <= to end)
    |> Enum.min_by(fn %{range: {start, finish}} -> {start, -finish} end, fn -> nil end)
  end

  @doc "The module holding element `id`, or `nil`."
  @spec module_of(t(), String.t()) :: Definition.t() | nil
  def module_of(%__MODULE__{modules: modules}, id) do
    case Integer.parse(id) do
      {index, ":" <> _path} -> Enum.find(modules, &(&1.index == index))
      _other -> nil
    end
  end

  @doc "How `module` is best written in `definition`: through its alias when it has one."
  @spec alias_name(Definition.t(), module()) :: String.t()
  def alias_name(%Definition{aliases: aliases}, module) do
    case Enum.find(aliases, fn {_short, full} -> full == module end) do
      {short, _full} -> Atom.to_string(short)
      nil -> Literal.code(module)
    end
  end

  @doc "The statements of the block around element `id`, and the element's place in them."
  @spec siblings(t(), String.t()) :: {[Element.t()], non_neg_integer()} | nil
  def siblings(%__MODULE__{} = source, id) do
    with %Definition{} = module <- module_of(source, id) do
      parent = String.replace(id, ~r/\.?\d+$/, "")

      list =
        if String.ends_with?(parent, ":"),
          do: module.elements,
          else: (element(source, parent) || %{block: nil}).block

      case list && Enum.find_index(list, &(&1.id == id)) do
        nil -> nil
        place -> {list, place}
      end
    end
  end

  defp source_of(text), do: %__MODULE__{text: text, index: Text.index(text)}

  defp error({location, message, token}) when is_list(location),
    do: {Keyword.get(location, :line, 1), flat(message) <> flat(token)}

  defp error(other), do: {1, inspect(other)}

  defp flat({prefix, suffix}), do: flat(prefix) <> flat(suffix)
  defp flat(text) when is_binary(text), do: text
  defp flat(other), do: inspect(other)

  defp definitions(ast, index, prefix, found) do
    ast
    |> statements()
    |> Enum.reduce(found, fn
      {:defmodule, _meta, [name_ast, [{_do, body}]]} = definition, found ->
        name = module_name(name_ast, prefix)
        found = found ++ [definition(definition, name, body, index, length(found))]
        definitions(body, index, Module.split(name), found)

      _statement, found ->
        found
    end)
  end

  defp definition(ast, name, body, index, position) do
    {from, to, line, _end_line, column} = place(ast, index)
    end_line = Text.line_of(index, max(to - 1, from))
    statements = statements(body)
    aliases = aliases(statements)
    context = %{index: index, aliases: aliases}
    {role, use_opts} = role(statements, aliases)

    %Definition{
      index: position,
      name: name,
      role: role,
      use_opts: use_opts,
      range: {from, to},
      line: line,
      body_end: Text.line_start(index, end_line),
      indent: column - 1 + 2,
      aliases: aliases,
      doc: doc(statements),
      elements:
        statements
        |> Enum.with_index()
        |> Enum.map(fn {statement, place} ->
          element(statement, "#{position}:#{place}", context)
        end)
    }
  end

  defp module_name({:__aliases__, _meta, parts}, prefix), do: Module.concat(prefix ++ parts)
  defp module_name(other, _prefix), do: Module.concat([inspect(other)])

  defp statements({:__block__, _meta, [single]} = block)
       when not is_tuple(single) or tuple_size(single) != 3,
       do: [block]

  defp statements({:__block__, _meta, statements}), do: statements
  defp statements(nil), do: []
  defp statements(statement), do: [statement]

  defp aliases(statements) do
    Enum.reduce(statements, %{}, fn
      {:alias, _meta, [target | opts]}, aliases ->
        Map.merge(aliases, aliased(target, opts, aliases))

      _statement, aliases ->
        aliases
    end)
  end

  defp aliased({:__aliases__, _meta, parts}, opts, aliases) do
    full = expand(parts, aliases)

    short =
      case Literal.value(opts, %{}) do
        {:ok, [[as: as]]} -> as |> Module.split() |> List.last()
        _other -> full |> Module.split() |> List.last()
      end

    %{String.to_atom(short) => full}
  end

  defp aliased({{:., _meta, [{:__aliases__, _, base}, :{}]}, _call, children}, _opts, aliases) do
    base = expand(base, aliases)

    for {:__aliases__, _meta, parts} <- children, into: %{} do
      full = Module.concat([base | parts])
      {full |> Module.split() |> List.last() |> String.to_atom(), full}
    end
  end

  defp aliased(_target, _opts, _aliases), do: %{}

  defp expand([first | rest], aliases), do: Module.concat([Map.get(aliases, first, first) | rest])

  defp role(statements, aliases) do
    Enum.find_value(statements, {:code, []}, fn
      {:use, _meta, [{:__aliases__, _, parts} | opts]} ->
        used = expand(parts, aliases)
        {Map.get(@roles, used, :code), use_opts(opts, aliases)}

      _statement ->
        nil
    end)
  end

  defp use_opts([list], aliases) do
    case Literal.value(list, aliases) do
      {:ok, opts} when is_list(opts) -> opts
      _other -> []
    end
  end

  defp use_opts(_opts, _aliases), do: []

  defp doc(statements) do
    Enum.find_value(statements, fn
      {:@, _meta, [{:moduledoc, _, [text]}]} ->
        case Literal.value(text, %{}) do
          {:ok, text} when is_binary(text) ->
            text |> String.split("\n\n") |> hd() |> String.replace("\n", " ")

          _other ->
            nil
        end

      _statement ->
        nil
    end)
  end

  defp element(ast, id, context) do
    {from, to, line, end_line, column} = place(ast, context.index)

    element = %Element{
      id: id,
      range: {from, to},
      line: line,
      end_line: end_line,
      column: column,
      text: binary_part(context.index.text, from, to - from),
      ast: ast
    }

    case call(ast) do
      {name, args} -> called(element, name, args, context)
      nil -> element
    end
  end

  defp called(element, name, args, context) do
    {args, block} = split_block(args)
    {positional, opts} = split_opts(args)

    %{
      element
      | call: name,
        args: positional |> Enum.map(&arg(&1, nil, context)) |> Enum.reject(&is_nil/1),
        opts:
          opts
          |> Enum.map(fn {key, value} -> arg(value, key, context) end)
          |> Enum.reject(&is_nil/1),
        block:
          block &&
            block
            |> statements()
            |> Enum.with_index()
            |> Enum.map(fn {statement, place} ->
              element(statement, "#{element.id}.#{place}", context)
            end)
    }
  end

  defp call({name, _meta, args}) when is_atom(name) and is_list(args) and name not in @structure,
    do: {name, args}

  defp call(_ast), do: nil

  defp split_block(args) do
    case List.last(args) do
      [{{:__block__, _meta, [:do]}, body} | _rest] -> {Enum.drop(args, -1), body}
      _other -> {args, nil}
    end
  end

  defp split_opts(args) do
    case List.last(args) do
      [_ | _] = list ->
        if Enum.all?(list, &keyword?/1), do: {Enum.drop(args, -1), list}, else: {args, []}

      _other ->
        {args, []}
    end
  end

  defp keyword?({{:__block__, meta, [key]}, _value}) when is_atom(key),
    do: meta[:format] == :keyword

  defp keyword?(_pair), do: false

  defp arg(ast, key_ast, context) do
    case Sourceror.get_range(ast) do
      nil -> nil
      _range -> placed_arg(ast, key_ast, context)
    end
  end

  defp placed_arg(ast, key_ast, context) do
    {from, to, line, _end_line, column} = place(ast, context.index)

    {key, key_range} =
      case key_ast do
        nil ->
          {nil, nil}

        {:__block__, _meta, [key]} ->
          {key_from, _key_to, _, _, _} = place(key_ast, context.index)
          {key, {key_from, to}}
      end

    %Arg{
      key: key,
      key_range: key_range,
      text: binary_part(context.index.text, from, to - from),
      range: {from, to},
      value: Literal.value(ast, context.aliases),
      ast: ast,
      line: line,
      column: column
    }
  end

  defp place(ast, index) do
    %{start: start, end: finish} = Sourceror.get_range(ast)
    from = Text.offset(index, start[:line], start[:column])
    to = Text.offset(index, finish[:line], finish[:column])
    {from, max(to, from), start[:line], finish[:line], start[:column]}
  end
end
