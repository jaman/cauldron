defmodule Cauldron.Hearth.Operation do
  @moduledoc """
  An edit to a file, aimed at the elements the editor recognized
  (`Cauldron.Hearth.Element`), made into one patch (`Cauldron.Hearth.Patch`) of the
  file's text. Code the operation writes is formatted with the project's formatter
  settings, and an element that changes is formatted again as a whole.

    * `{:replace, id, code}` — the element becomes `code`
    * `{:replace_arg, id, index, code}` — its positional argument `index` becomes `code`
    * `{:set_opt, id, key, code}` — its option `key` becomes `code`, added when missing;
      `nil` removes it
    * `{:remove, id}` — the element goes, with its lines when it has them to itself
    * `{:insert, anchor, code}` — `code` goes in as a statement: `{:after, id}`,
      `{:before, id}`, `{:first_in, id}` or `{:last_in, id}` (the element's `do` block),
      or `{:end_of, module}`
    * `{:move, id, :up | :down}` — the element changes places with its neighbor
    * `{:paint, id, cells}` — characters of the heredoc `map:` option of the element
      (a `tiles` call) change: `cells` is `[{column, row, character}]`, from 0; a row
      painted past its end is filled out with spaces, and rows painted below the map
      are added to it
    * `{:text, text}` — the whole file becomes `text`

      {:ok, patch} = Cauldron.Hearth.Operation.patch(source, {:set_opt, "0:16.0", :at, "{25.0, 18.0}"}, formatter)

  An operation on a file that does not parse is refused, apart from `{:text, text}`.
  """

  alias Cauldron.Hearth.{Element, Format, Patch, Source, Text}

  @type id :: String.t()
  @type anchor :: {:after | :before | :first_in | :last_in, id()} | {:end_of, module()}
  @type t ::
          {:replace, id(), String.t()}
          | {:replace_arg, id(), non_neg_integer(), String.t()}
          | {:set_opt, id(), atom(), String.t() | nil}
          | {:remove, id()}
          | {:insert, anchor(), String.t()}
          | {:move, id(), :up | :down}
          | {:paint, id(), [{non_neg_integer(), non_neg_integer(), String.t()}]}
          | {:text, String.t()}

  @doc "The patch `operation` makes to `source`, with the project's formatter settings `formatter`."
  @spec patch(Source.t(), t(), keyword()) :: {:ok, Patch.t()} | {:error, String.t()}
  def patch(%Source{text: old}, {:text, new}, _formatter) do
    case Patch.diff(old, new) do
      nil -> {:error, "nothing changed"}
      patch -> {:ok, patch}
    end
  end

  def patch(%Source{error: {line, message}}, _operation, _formatter),
    do:
      {:error, "line #{line} does not parse (#{String.trim(message)}); fix it in the code first"}

  def patch(source, {:replace, id, code}, formatter) do
    with {:ok, element} <- fetch(source, id),
         {:ok, text} <- Format.code(code, formatter, element.column - 1) do
      {from, to} = element.range
      {:ok, %Patch{from: from, to: to, text: text}}
    end
  end

  def patch(source, {:replace_arg, id, index, code}, formatter) do
    with {:ok, element} <- fetch(source, id),
         {:ok, arg} <- fetch_arg(element, index) do
      reformat(element, [{arg.range, code}], formatter)
    end
  end

  def patch(source, {:set_opt, id, key, code}, formatter) do
    with {:ok, element} <- fetch(source, id) do
      case {Element.opt(element, key), code} do
        {nil, nil} -> {:error, "#{element.call} has no #{key}"}
        {nil, code} -> reformat(element, [added(source, element, key, code)], formatter)
        {opt, nil} -> reformat(element, [{removed(element, opt), ""}], formatter)
        {opt, code} -> reformat(element, [{opt.range, code}], formatter)
      end
    end
  end

  def patch(source, {:remove, id}, _formatter) do
    with {:ok, element} <- fetch(source, id) do
      {:ok,
       %Patch{
         from: elem(lines(source, element), 0),
         to: elem(lines(source, element), 1),
         text: ""
       }}
    end
  end

  def patch(source, {:insert, anchor, code}, formatter) do
    with {:ok, {at, indent, before, after_text}} <- place(source, anchor),
         {:ok, text} <- Format.code(code, formatter, indent) do
      spaced = if String.contains?(text, "\n"), do: "\n", else: ""
      pad = String.duplicate(" ", indent)

      {:ok,
       %Patch{
         from: at,
         to: at,
         text: before.(spaced) <> pad <> text <> "\n" <> after_text.(spaced)
       }}
    end
  end

  def patch(source, {:move, id, direction}, _formatter) do
    with {:ok, element} <- fetch(source, id),
         {:ok, other} <- neighbor(source, id, direction) do
      {first, second} = if direction == :up, do: {other, element}, else: {element, other}
      swap(source, first, second)
    end
  end

  def patch(source, {:paint, id, cells}, _formatter) do
    with {:ok, element} <- fetch(source, id),
         {:ok, map} <- heredoc(element),
         {:ok, places} <- painted(source, map, cells) do
      from = places |> Enum.map(&elem(&1, 0)) |> Enum.min()
      to = places |> Enum.map(&elem(&1, 1)) |> Enum.max()
      original = binary_part(source.text, from, to - from)

      text =
        places
        |> Enum.sort_by(&elem(&1, 0), :desc)
        |> Enum.reduce(original, fn {start, finish, character}, text ->
          Patch.apply(text, %Patch{from: start - from, to: finish - from, text: character})
        end)

      {:ok, %Patch{from: from, to: to, text: text}}
    end
  end

  defp fetch(source, id) do
    case Source.element(source, id) do
      nil -> {:error, "the code this edit was aimed at has changed"}
      element -> {:ok, element}
    end
  end

  defp fetch_arg(element, index) do
    case Enum.at(element.args, index) do
      nil -> {:error, "#{element.call} has no argument #{index + 1}"}
      arg -> {:ok, arg}
    end
  end

  defp reformat(element, changes, formatter) do
    {base, _to} = element.range

    spliced =
      changes
      |> Enum.sort_by(fn {{from, _to}, _code} -> from end, :desc)
      |> Enum.reduce(element.text, fn {{from, to}, code}, text ->
        Patch.apply(text, %Patch{from: from - base, to: to - base, text: code})
      end)

    with {:ok, text} <- Format.code(spliced, formatter, element.column - 1) do
      {from, to} = element.range
      {:ok, %Patch{from: from, to: to, text: text}}
    end
  end

  defp added(source, element, key, code) do
    case List.last(element.args ++ element.opts) do
      nil ->
        name_end = elem(element.range, 0) + byte_size(Atom.to_string(element.call))

        if binary_part(source.text, name_end, 1) == "(",
          do: {{name_end + 1, name_end + 1}, "#{key}: #{code}"},
          else: {{name_end, name_end}, " #{key}: #{code}"}

      last ->
        {_from, to} = last.range
        {{to, to}, ", #{key}: #{code}"}
    end
  end

  defp removed(element, opt) do
    items = element.args ++ element.opts
    place = Enum.find_index(items, &(&1 == opt))
    {key_from, to} = opt.key_range

    case {place, Enum.at(items, place + 1)} do
      {0, nil} -> {key_from, to}
      {0, next} -> {key_from, elem(next.key_range || next.range, 0)}
      {place, _next} -> {elem(Enum.at(items, place - 1).range, 1), to}
    end
  end

  defp lines(source, element) do
    index = source.index
    {from, to} = element.range
    first = Text.line_start(index, element.line)
    last = Text.line_end(index, element.end_line)

    if Text.blank?(index, first, from) and Text.blank?(index, to, last) do
      before_blank? = element.line == 1 or blank_line?(index, element.line - 1)
      after_line = element.end_line + 1

      if before_blank? and after_line <= Text.lines(index) and blank_line?(index, after_line),
        do: {first, Text.line_start(index, after_line + 1)},
        else: {first, Text.line_start(index, after_line)}
    else
      {from, to}
    end
  end

  defp blank_line?(index, line), do: String.trim(Text.line(index, line)) == ""

  defp place(source, {:end_of, module}) do
    case Source.module(source, module) do
      nil ->
        {:error, "#{inspect(module)} is not in this file"}

      definition ->
        previous = Text.line_of(source.index, max(definition.body_end - 1, 0))
        gap = if blank_line?(source.index, previous), do: "", else: "\n"

        {:ok,
         {definition.body_end, definition.indent, fn _spaced -> gap end, fn _spaced -> "" end}}
    end
  end

  defp place(source, {where, id}) do
    with {:ok, element} <- fetch(source, id), do: placed(source, where, element)
  end

  defp placed(source, :after, element) do
    at = Text.line_start(source.index, element.end_line + 1)
    gap = if element.block, do: fn _spaced -> "\n" end, else: & &1
    {:ok, {at, element.column - 1, gap, fn _spaced -> "" end}}
  end

  defp placed(source, :before, element) do
    at = Text.line_start(source.index, element.line)
    gap = if element.block, do: fn _spaced -> "\n" end, else: & &1
    {:ok, {at, element.column - 1, fn _spaced -> "" end, gap}}
  end

  defp placed(_source, where, %Element{block: nil} = element) when where in [:first_in, :last_in],
    do: {:error, "#{element.call} has no do block to put statements in"}

  defp placed(source, :first_in, %Element{block: [first | _rest]}),
    do:
      {:ok,
       {Text.line_start(source.index, first.line), first.column - 1, fn _spaced -> "" end, & &1}}

  defp placed(source, _where, element) do
    at = Text.line_start(source.index, element.end_line)
    gap = if element.block == [], do: fn _spaced -> "" end, else: & &1
    {:ok, {at, element.column - 1 + 2, gap, fn _spaced -> "" end}}
  end

  defp neighbor(source, id, direction) do
    case Source.siblings(source, id) do
      nil ->
        {:error, "the code this edit was aimed at has changed"}

      {list, place} ->
        other = if direction == :up, do: place - 1, else: place + 1

        if other < 0 or other >= length(list),
          do: {:error, "nothing to move past"},
          else: {:ok, Enum.at(list, other)}
    end
  end

  defp swap(source, first, second) do
    index = source.index

    if first.end_line >= second.line do
      {:error, "these share a line; move them in the code"}
    else
      start = Text.line_start(index, first.line)
      first_end = Text.line_start(index, first.end_line + 1)
      second_start = Text.line_start(index, second.line)
      finish = Text.line_start(index, second.end_line + 1)
      slice = fn from, to -> binary_part(source.text, from, to - from) end

      text =
        ensure_newline(slice.(second_start, finish)) <>
          slice.(first_end, second_start) <> ensure_newline(slice.(start, first_end))

      text =
        if String.ends_with?(slice.(start, finish), "\n"),
          do: text,
          else: String.replace_suffix(text, "\n", "")

      {:ok, %Patch{from: start, to: finish, text: text}}
    end
  end

  defp ensure_newline(text), do: if(String.ends_with?(text, "\n"), do: text, else: text <> "\n")

  defp heredoc(element) do
    case Element.opt(element, :map) do
      %{ast: {:__block__, meta, [text]}} = map when is_binary(text) ->
        if meta[:delimiter] == ~s("""),
          do: {:ok, %{map | value: {:ok, meta[:indentation] || 0}}},
          else: {:error, "the map is not a heredoc"}

      _other ->
        {:error, "#{element.call} has no map to paint"}
    end
  end

  defp painted(source, map, cells) do
    {:ok, indentation} = map.value
    {_from, to} = map.range
    closing = Text.line_of(source.index, to)

    rows =
      Enum.group_by(cells, &elem(&1, 1), fn {column, _row, character} -> {column, character} end)

    if Enum.all?(cells, &paintable?/1) do
      {kept, added} =
        Enum.split_with(rows, fn {row, _painted} -> map.line + 1 + row < closing end)

      {:ok,
       Enum.map(kept, &repainted_line(source.index, map.line, indentation, &1)) ++
         added_lines(source.index, map.line, closing, indentation, added)}
    else
      {:error, "a cell is outside the map, or not one character"}
    end
  end

  defp paintable?({column, row, character}),
    do:
      column >= 0 and row >= 0 and String.length(character) == 1 and character not in ["\n", "\""]

  defp repainted_line(index, map_line, indentation, {row, painted}) do
    line = map_line + 1 + row

    {Text.line_start(index, line), Text.line_end(index, line),
     repainted(Text.line(index, line), indentation, painted)}
  end

  defp added_lines(_index, _map_line, _closing, _indentation, []), do: []

  defp added_lines(index, map_line, closing, indentation, added) do
    first = closing - map_line - 1
    painted = Map.new(added)
    last = painted |> Map.keys() |> Enum.max()

    text =
      Enum.map_join(first..last//1, fn row ->
        case Map.fetch(painted, row) do
          {:ok, cells} -> repainted("", indentation, cells) <> "\n"
          :error -> "\n"
        end
      end)

    at = Text.line_start(index, closing)
    [{at, at, text}]
  end

  defp repainted(text, indentation, painted) do
    painted
    |> Enum.reduce(String.graphemes(text), fn {column, character}, chars ->
      at = indentation + column
      padded = chars ++ List.duplicate(" ", max(at + 1 - length(chars), 0))
      List.replace_at(padded, at, character)
    end)
    |> Enum.join()
  end
end
