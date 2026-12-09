defmodule CauldronNative.UI.Markdown do
  @moduledoc """
  Parses GitHub-flavored Markdown into structured blocks and inline runs for
  `CauldronNative.UI.markdown/2`, and tokenizes code snippets into light and dark
  syntax-highlight runs for `CauldronNative.UI.code_block/2`.
  """

  @type run :: %{
          required(:text) => String.t(),
          optional(:bold) => boolean(),
          optional(:italic) => boolean(),
          optional(:code) => boolean(),
          optional(:strike) => boolean(),
          optional(:link) => String.t()
        }

  @type highlight_run :: %{
          required(:text) => String.t(),
          optional(:color) => String.t(),
          optional(:bold) => boolean(),
          optional(:italic) => boolean()
        }

  @type block :: map()

  @keywords %{
    "elixir" => MapSet.new(~w(
        def defp defmodule defstruct defprotocol defimpl defmacro do end fn if else unless
        case cond with for when in and or not true false nil alias import require use raise
        try rescue after catch
      )),
    "swift" => MapSet.new(~w(
        func let var struct class enum protocol extension import return if else guard switch
        case default for while in do try catch throw throws async await true false nil self
        Self private public internal static some any
      )),
    "kotlin" => MapSet.new(~w(
        fun val var class object interface enum data sealed import package return if else
        when for while in do try catch throw true false null this super private public
        internal override suspend
      )),
    "python" => MapSet.new(~w(
        def class import from as return if elif else for while in and or not with try except
        finally raise yield lambda async await True False None pass break continue
      )),
    "javascript" => MapSet.new(~w(
        function const let var class import export from return if else switch case default
        for while in of do try catch finally throw new async await true false null undefined
        this
      )),
    "typescript" => MapSet.new(~w(
        function const let var class interface type enum import export from return if else
        switch case default for while in of do try catch finally throw new async await true
        false null undefined this
      )),
    "rust" => MapSet.new(~w(
        fn let mut const struct enum trait impl mod use pub return if else match for while
        loop in as where async await true false self Self
      )),
    "c" => MapSet.new(~w(
        void int char short long float double unsigned signed struct enum union typedef const
        static extern return if else switch case default for while do break continue sizeof
        NULL true false
      )),
    "bash" => MapSet.new(~w(
        if then else elif fi for while do done case esac function local export return in true
        false
      ))
  }

  @language_aliases %{
    "ex" => "elixir",
    "exs" => "elixir",
    "kt" => "kotlin",
    "py" => "python",
    "js" => "javascript",
    "ts" => "typescript",
    "tsx" => "typescript",
    "jsx" => "javascript",
    "rs" => "rust",
    "cpp" => "c",
    "h" => "c",
    "sh" => "bash",
    "zsh" => "bash",
    "shell" => "bash"
  }

  @light_palette %{
    keyword: "#af00db",
    string: "#a31515",
    comment: "#6a737d",
    number: "#098658",
    atom: "#0070c1"
  }

  @dark_palette %{
    keyword: "#c586c0",
    string: "#ce9178",
    comment: "#6a9955",
    number: "#b5cea8",
    atom: "#4fc1ff"
  }

  @doc "Parse a Markdown string into structured blocks."
  @spec parse(String.t()) :: [block()]
  def parse(text) when is_binary(text) do
    text
    |> String.replace("\r\n", "\n")
    |> String.split("\n")
    |> parse_lines([])
    |> Enum.reverse()
  end

  @doc "Normalize pre-structured blocks so keys and syntax runs match the native wire format."
  @spec normalize_blocks([map()]) :: [block()]
  def normalize_blocks(blocks) when is_list(blocks) do
    Enum.map(blocks, &normalize_block/1)
  end

  @doc "Parse inline Markdown formatting into styled runs."
  @spec parse_inline(String.t()) :: [run()]
  def parse_inline(text) when is_binary(text) do
    text
    |> scan_inline([], [])
    |> Enum.reverse()
  end

  @doc "Return `{light_runs, dark_runs}` for `code` in `language`, or `{[], []}` when unstyled."
  @spec highlight(String.t(), String.t() | atom() | nil) ::
          {[highlight_run()], [highlight_run()]}
  def highlight(_code, nil), do: {[], []}
  def highlight("", _language), do: {[], []}

  def highlight(code, language) when is_binary(code) do
    canonical = canonical_language(language)

    case Map.get(@keywords, canonical) do
      nil ->
        {[], []}

      keywords ->
        tokens = tokenize(code, keywords, []) |> Enum.reverse()
        {colorize(tokens, @light_palette), colorize(tokens, @dark_palette)}
    end
  end

  defp parse_lines([], acc), do: acc

  defp parse_lines([line | rest], acc) do
    trimmed = String.trim(line)

    if trimmed == "" do
      parse_lines(rest, acc)
    else
      {block, remaining} = parse_block(line, trimmed, rest)
      parse_lines(remaining, [block | acc])
    end
  end

  defp parse_block(line, trimmed, rest) do
    cond do
      fence_open?(trimmed) -> parse_fence(trimmed, rest)
      horizontal_rule?(trimmed) -> {%{kind: "rule"}, rest}
      heading?(trimmed) -> {parse_heading(trimmed), rest}
      table_start?(trimmed, rest) -> parse_table(trimmed, rest)
      true -> parse_text_block(line, trimmed, rest)
    end
  end

  defp parse_text_block(line, trimmed, rest) do
    cond do
      quote_line?(trimmed) -> parse_quote(line, rest)
      list_item?(line) -> {parse_list_item(line), rest}
      true -> parse_paragraph(line, rest)
    end
  end

  defp fence_open?("```" <> _), do: true
  defp fence_open?("~~~" <> _), do: true
  defp fence_open?(_), do: false

  defp parse_fence(header, lines) do
    marker = String.slice(header, 0, 3)
    language = header |> String.slice(3..-1//1) |> String.trim()
    {code_lines, remaining} = take_until_fence(lines, marker, [])
    code = Enum.join(code_lines, "\n")
    lang = if language == "", do: nil, else: language
    {light, dark} = highlight(code, lang)

    block = %{
      kind: "code",
      language: lang,
      code: code,
      light: light,
      dark: dark
    }

    {block, remaining}
  end

  defp take_until_fence([], _marker, acc), do: {Enum.reverse(acc), []}

  defp take_until_fence([line | rest], marker, acc) do
    if String.starts_with?(String.trim(line), marker) do
      {Enum.reverse(acc), rest}
    else
      take_until_fence(rest, marker, [line | acc])
    end
  end

  defp horizontal_rule?(trimmed) do
    Regex.match?(~r/^(-{3,}|\*{3,}|_{3,})$/, String.replace(trimmed, " ", ""))
  end

  defp heading?(trimmed), do: Regex.match?(~r/^\#{1,6}\s+/, trimmed)

  defp parse_heading(trimmed) do
    [hashes, body] = String.split(trimmed, ~r/\s+/, parts: 2)
    %{kind: "heading", level: byte_size(hashes), runs: parse_inline(body)}
  end

  defp table_start?(line, [separator | _]) do
    String.contains?(line, "|") and table_separator?(String.trim(separator))
  end

  defp table_start?(_line, _rest), do: false

  defp table_separator?(line) do
    String.contains?(line, "-") and Regex.match?(~r/^\|?(\s*:?-+:?\s*\|)+\s*:?-+:?\s*\|?$/, line)
  end

  defp parse_table(header_line, [sep_line | rest]) do
    headers = header_line |> split_table_cells() |> Enum.map(&parse_inline/1)
    alignments = sep_line |> split_table_cells() |> Enum.map(&table_alignment/1)
    {row_lines, remaining} = take_table_rows(rest, [])

    rows =
      Enum.map(row_lines, fn row -> row |> split_table_cells() |> Enum.map(&parse_inline/1) end)

    {%{kind: "table", headers: headers, rows: rows, alignments: alignments}, remaining}
  end

  defp take_table_rows([], acc), do: {Enum.reverse(acc), []}

  defp take_table_rows([line | rest] = lines, acc) do
    trimmed = String.trim(line)

    if trimmed != "" and String.contains?(trimmed, "|") and not fence_open?(trimmed) do
      take_table_rows(rest, [trimmed | acc])
    else
      {Enum.reverse(acc), lines}
    end
  end

  defp split_table_cells(line) do
    line
    |> String.trim()
    |> String.trim_leading("|")
    |> String.trim_trailing("|")
    |> String.split("|")
    |> Enum.map(&String.trim/1)
  end

  defp table_alignment(cell) do
    alignment_for(String.starts_with?(cell, ":"), String.ends_with?(cell, ":"))
  end

  defp alignment_for(true, true), do: "center"
  defp alignment_for(false, true), do: "right"
  defp alignment_for(_, _), do: "left"

  defp quote_line?(">" <> _), do: true
  defp quote_line?(_), do: false

  defp parse_quote(first, rest) do
    {lines, remaining} = take_quote_lines(rest, [strip_quote(first)])
    body = Enum.join(lines, " ")
    {%{kind: "quote", depth: 0, runs: parse_inline(body)}, remaining}
  end

  defp take_quote_lines([], acc), do: {Enum.reverse(acc), []}

  defp take_quote_lines([line | rest] = lines, acc) do
    if quote_line?(String.trim(line)) do
      take_quote_lines(rest, [strip_quote(line) | acc])
    else
      {Enum.reverse(acc), lines}
    end
  end

  defp strip_quote(line) do
    line |> String.trim_leading() |> String.trim_leading(">") |> String.trim_leading()
  end

  defp list_item?(line), do: Regex.match?(~r/^\s*([-*+]|\d+[.)])\s+/, line)

  defp parse_list_item(line) do
    depth = div(leading_spaces(line), 2)
    {marker, body} = line |> String.trim_leading() |> split_list_marker()
    %{kind: "item", depth: depth, marker: marker, runs: parse_inline(body)}
  end

  defp split_list_marker(trimmed) do
    case Regex.run(~r/^([-*+]|\d+[.)])\s+(.*)$/, trimmed) do
      [_, marker, body] when marker in ["-", "*", "+"] -> {"•", body}
      [_, marker, body] -> {marker, body}
      _ -> {"•", trimmed}
    end
  end

  defp leading_spaces(" " <> rest), do: 1 + leading_spaces(rest)
  defp leading_spaces("\t" <> rest), do: 2 + leading_spaces(rest)
  defp leading_spaces(_), do: 0

  defp parse_paragraph(first, rest) do
    {lines, remaining} = take_paragraph_lines(rest, [String.trim(first)])
    body = Enum.join(lines, " ")
    {%{kind: "paragraph", depth: 0, runs: parse_inline(body)}, remaining}
  end

  defp take_paragraph_lines([], acc), do: {Enum.reverse(acc), []}

  defp take_paragraph_lines([line | rest] = lines, acc) do
    trimmed = String.trim(line)

    if paragraph_break?(line, trimmed, rest) do
      {Enum.reverse(acc), lines}
    else
      take_paragraph_lines(rest, [trimmed | acc])
    end
  end

  defp paragraph_break?(line, trimmed, rest) do
    trimmed == "" or fence_open?(trimmed) or heading?(trimmed) or quote_line?(trimmed) or
      list_item?(line) or horizontal_rule?(trimmed) or table_start?(trimmed, rest)
  end

  defp scan_inline("", buf, acc), do: flush_text(buf, acc)

  defp scan_inline(text, buf, acc) do
    case match_inline_token(text) do
      {:ok, run, rest} ->
        scan_inline(rest, [], [run | flush_text(buf, acc)])

      :nomatch ->
        <<char::utf8, rest::binary>> = text
        scan_inline(rest, [<<char::utf8>> | buf], acc)
    end
  end

  defp match_inline_token("`" <> rest), do: delimited_run(rest, "`", :code)
  defp match_inline_token("**" <> rest), do: delimited_run(rest, "**", :bold)
  defp match_inline_token("~~" <> rest), do: delimited_run(rest, "~~", :strike)
  defp match_inline_token("*" <> rest), do: delimited_run(rest, "*", :italic)
  defp match_inline_token("[" <> rest), do: parse_link(rest)
  defp match_inline_token(_), do: :nomatch

  defp delimited_run(rest, delimiter, flag) do
    case String.split(rest, delimiter, parts: 2) do
      [body, tail] when body != "" -> {:ok, %{:text => body, flag => true}, tail}
      _ -> :nomatch
    end
  end

  defp parse_link(rest) do
    with [label, after_label] <- String.split(rest, "](", parts: 2),
         [url, tail] <- String.split(after_label, ")", parts: 2),
         true <- label != "" and url != "" do
      {:ok, %{text: label, link: url}, tail}
    else
      _ -> :nomatch
    end
  end

  defp flush_text([], acc), do: acc

  defp flush_text(buf, acc) do
    text = buf |> Enum.reverse() |> IO.iodata_to_binary()
    [%{text: text} | acc]
  end

  defp normalize_block(block) when is_map(block) do
    kind = block |> fetch_field(:kind, "paragraph") |> to_string()
    normalize_block_by_kind(kind, block)
  end

  defp normalize_block_by_kind("code", block) do
    code = fetch_field(block, :code, "")
    language = fetch_field(block, :language, nil)
    {default_light, default_dark} = highlight(code, language)
    light = normalize_highlight_runs(fetch_field(block, :light, nil), default_light)
    dark = normalize_highlight_runs(fetch_field(block, :dark, nil), default_dark)

    %{
      kind: "code",
      language: if(language, do: to_string(language)),
      code: code,
      light: light,
      dark: dark
    }
  end

  defp normalize_block_by_kind(_kind, block), do: block

  defp normalize_highlight_runs(nil, default), do: default
  defp normalize_highlight_runs([], default), do: default

  defp normalize_highlight_runs(runs, _default) do
    Enum.map(runs, fn run ->
      color = fetch_field(run, :color, nil) || fetch_field(run, :colour, nil)

      %{text: fetch_field(run, :text, "")}
      |> put_present(:color, color)
      |> put_present(:bold, fetch_field(run, :bold, nil))
      |> put_present(:italic, fetch_field(run, :italic, nil))
    end)
  end

  defp fetch_field(map, atom_key, default) do
    case Map.fetch(map, atom_key) do
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(atom_key), default)
    end
  end

  defp put_present(map, _key, nil), do: map
  defp put_present(map, _key, false), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)

  defp canonical_language(lang) do
    lower = lang |> to_string() |> String.downcase() |> String.trim()
    Map.get(@language_aliases, lower, lower)
  end

  defp tokenize("", _keywords, acc), do: acc

  defp tokenize(text, keywords, acc) do
    {token, rest} = next_token(text, keywords)
    tokenize(rest, keywords, append_token(token, acc))
  end

  defp next_token("#" <> _ = text, _keywords), do: take_comment(text)
  defp next_token("//" <> _ = text, _keywords), do: take_comment(text)
  defp next_token(<<q, _::binary>> = text, _keywords) when q in [?", ?'], do: take_quoted(text, q)
  defp next_token(<<d, _::binary>> = text, _keywords) when d in ?0..?9, do: take_number(text)

  defp next_token(text, keywords) do
    case match_word_token(text, keywords) do
      {:ok, token, rest} ->
        {token, rest}

      :nomatch ->
        <<ch::utf8, rest::binary>> = text
        {{:plain, <<ch::utf8>>}, rest}
    end
  end

  defp match_word_token(<<":", next, _::binary>> = text, _keywords)
       when next in ?a..?z or next in ?A..?Z or next == ?_ do
    {atom, rest} = take_ident(text)
    {:ok, {:atom, atom}, rest}
  end

  defp match_word_token(<<ch, _::binary>> = text, keywords)
       when ch in ?a..?z or ch in ?A..?Z or ch == ?_ do
    {word, rest} = take_ident(text)
    kind = if MapSet.member?(keywords, word), do: :keyword, else: :plain
    {:ok, {kind, word}, rest}
  end

  defp match_word_token(_text, _keywords), do: :nomatch

  defp append_token({:plain, chunk}, [{:plain, prev} | tail]),
    do: [{:plain, [prev, chunk]} | tail]

  defp append_token(token, acc), do: [token | acc]

  defp take_comment(text) do
    case String.split(text, "\n", parts: 2) do
      [comment, rest] -> {{:comment, comment}, "\n" <> rest}
      [comment] -> {{:comment, comment}, ""}
    end
  end

  defp take_quoted(<<q, rest::binary>>, q) do
    {body, remaining} = scan_quoted(rest, q, [<<q>>])
    {{:string, body |> Enum.reverse() |> IO.iodata_to_binary()}, remaining}
  end

  defp scan_quoted("", _q, acc), do: {acc, ""}

  defp scan_quoted(<<"\\", ch::utf8, rest::binary>>, q, acc) do
    scan_quoted(rest, q, [<<ch::utf8>>, "\\" | acc])
  end

  defp scan_quoted(<<q, rest::binary>>, q, acc), do: {[<<q>> | acc], rest}
  defp scan_quoted("\n" <> _ = rest, _q, acc), do: {acc, rest}

  defp scan_quoted(<<ch::utf8, rest::binary>>, q, acc) do
    scan_quoted(rest, q, [<<ch::utf8>> | acc])
  end

  defp take_number(text) do
    case Regex.run(~r/^\d+(?:[._]\d+)*/, text) do
      [match] -> {{:number, match}, drop_prefix(text, match)}
      _ -> {{:plain, ""}, text}
    end
  end

  defp take_ident(text) do
    case Regex.run(~r/^:?[A-Za-z_][A-Za-z0-9_?!]*/, text) do
      [match] -> {match, drop_prefix(text, match)}
      _ -> {"", text}
    end
  end

  defp drop_prefix(text, prefix) do
    size = byte_size(prefix)
    binary_part(text, size, byte_size(text) - size)
  end

  defp colorize(tokens, palette) do
    Enum.map(tokens, fn
      {:plain, iodata} ->
        %{text: IO.iodata_to_binary(iodata)}

      {:keyword, text} ->
        %{text: text, color: palette.keyword, bold: true}

      {:comment, text} ->
        %{text: text, color: palette.comment, italic: true}

      {kind, text} ->
        %{text: text, color: Map.fetch!(palette, kind)}
    end)
  end
end
