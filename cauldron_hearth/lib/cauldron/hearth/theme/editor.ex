defmodule Cauldron.Hearth.Theme.Editor do
  @moduledoc """
  Writes a theme for a code editor.

    * `vscode/2` - a VS Code color theme (the JSON file an extension or a
      user theme folder takes): the workbench colors, the integrated
      terminal's sixteen colors and token colors for the usual scopes
      (comments, strings, numbers, keywords, functions, types, operators,
      punctuation, and Elixir's atoms)
    * `neovim/2` - a Neovim color scheme as a Lua script

  Syntax colors come from the theme's accents: keywords purple, strings
  green, numbers orange, functions blue, types yellow, operators and atoms
  cyan, comments the quiet text color, errors red. Every accent has already
  been made readable against the background (see `Cauldron.Hearth.Theme.Roles`).
  """

  alias Cauldron.Hearth.Theme
  alias Cauldron.Hearth.Theme.{Color, Roles}

  @type theme :: Roles.theme()

  @doc "Returns a VS Code theme as a map ready to encode as JSON."
  @spec vscode(theme(), String.t()) :: map()
  def vscode(theme, name) do
    syntax = syntax(theme)
    ansi = Theme.ansi(theme)

    %{
      "name" => name,
      "type" => theme["mode"],
      "colors" => workbench(theme, ansi),
      "tokenColors" => token_colors(syntax, theme)
    }
  end

  @doc "Returns a Neovim color scheme as Lua source."
  @spec neovim(theme(), String.t()) :: String.t()
  def neovim(theme, name) do
    syntax = syntax(theme)

    groups = [
      {"Normal", fg: theme["text"], bg: theme["canvas"]},
      {"NormalFloat", fg: theme["text"], bg: theme["panel"]},
      {"CursorLine", bg: theme["panel"]},
      {"Visual", bg: Color.mix(theme["canvas"], theme["object"], 0.3)},
      {"LineNr", fg: theme["muted"]},
      {"CursorLineNr", fg: theme["look"]},
      {"Comment", fg: syntax.comment, italic: true},
      {"String", fg: syntax.string},
      {"Number", fg: syntax.number},
      {"Boolean", fg: syntax.number},
      {"Constant", fg: syntax.atom},
      {"Keyword", fg: syntax.keyword},
      {"Statement", fg: syntax.keyword},
      {"Function", fg: syntax.function},
      {"Type", fg: syntax.type},
      {"Identifier", fg: theme["text"]},
      {"Operator", fg: syntax.operator},
      {"Special", fg: syntax.atom},
      {"Delimiter", fg: theme["muted"]},
      {"Pmenu", fg: theme["text"], bg: theme["panel"]},
      {"StatusLine", fg: theme["text"], bg: theme["panel"]},
      {"Search", fg: theme["canvas"], bg: theme["look"]},
      {"Error", fg: syntax.error},
      {"DiagnosticError", fg: theme["problem"]},
      {"DiagnosticOk", fg: theme["agree"]}
    ]

    lines =
      for {group, options} <- groups do
        ~s|set(0, "#{group}", { #{lua_options(options)} })|
      end

    Enum.join(
      [
        ~s|vim.cmd("highlight clear")|,
        ~s|vim.g.colors_name = "#{name}"|,
        ~s|vim.o.background = "#{theme["mode"]}"|,
        "local set = vim.api.nvim_set_hl"
        | lines
      ],
      "\n"
    ) <> "\n"
  end

  defp syntax(theme) do
    accents = theme["accents"]

    %{
      comment: theme["muted"],
      string: accents["green"],
      number: accents["orange"],
      keyword: accents["purple"],
      function: accents["blue"],
      type: accents["yellow"],
      operator: accents["cyan"],
      atom: accents["cyan"],
      error: accents["red"]
    }
  end

  defp workbench(theme, ansi) do
    base = %{
      "editor.background" => theme["canvas"],
      "editor.foreground" => theme["text"],
      "editor.lineHighlightBackground" => theme["panel"],
      "editor.selectionBackground" => with_alpha(theme["object"], "55"),
      "editorCursor.foreground" => theme["look"],
      "editorLineNumber.foreground" => theme["muted"],
      "editorLineNumber.activeForeground" => theme["text"],
      "sideBar.background" => theme["panel"],
      "sideBar.foreground" => theme["text"],
      "activityBar.background" => theme["panel"],
      "statusBar.background" => theme["panel"],
      "statusBar.foreground" => theme["text"],
      "tab.activeBackground" => theme["canvas"],
      "tab.inactiveBackground" => theme["panel"],
      "titleBar.activeBackground" => theme["panel"],
      "terminal.background" => ansi["background"],
      "terminal.foreground" => ansi["foreground"],
      "focusBorder" => theme["object"],
      "errorForeground" => theme["problem"]
    }

    terminal =
      for {name, color} <- ansi, name not in ["foreground", "background", "cursor"], into: %{} do
        {"terminal.ansi" <> camel(name), color}
      end

    Map.merge(base, terminal)
  end

  defp token_colors(syntax, theme) do
    [
      rule(["comment", "punctuation.definition.comment"], syntax.comment, "italic"),
      rule(["string", "punctuation.definition.string"], syntax.string),
      rule(["constant.numeric", "constant.language.boolean"], syntax.number),
      rule(["keyword", "storage", "storage.type", "keyword.control"], syntax.keyword),
      rule(["entity.name.function", "support.function", "meta.function-call"], syntax.function),
      rule(
        ["entity.name.type", "entity.name.class", "support.type", "support.class"],
        syntax.type
      ),
      rule(["keyword.operator"], syntax.operator),
      rule(
        ["constant.language.symbol", "constant.other.symbol", "constant.language"],
        syntax.atom
      ),
      rule(["punctuation", "meta.brace"], theme["muted"]),
      rule(["variable", "variable.other"], theme["text"]),
      rule(["invalid", "invalid.illegal"], syntax.error)
    ]
  end

  defp rule(scopes, color, style \\ nil) do
    settings =
      if style,
        do: %{"foreground" => color, "fontStyle" => style},
        else: %{"foreground" => color}

    %{"scope" => scopes, "settings" => settings}
  end

  defp with_alpha("#" <> hex, alpha), do: "#" <> hex <> alpha

  defp camel("bright_" <> name), do: "Bright" <> String.capitalize(name)
  defp camel(name), do: String.capitalize(name)

  defp lua_options(options) do
    Enum.map_join(options, ", ", fn
      {:italic, true} -> "italic = true"
      {key, value} -> ~s|#{key} = "#{value}"|
    end)
  end
end
