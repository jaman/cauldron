defmodule Cauldron.Hearth.Theme.Registry do
  @moduledoc """
  Published color palettes by name, and the names that point at them.

  A palette is a map of strings: `"name"`, `"mode"` (`"dark"` or `"light"`),
  `"canvas"` (the background), `"panel"` (a raised surface), `"text"`,
  `"muted"` (quiet text) and `"accents"`, a map from `"red"`, `"orange"`,
  `"yellow"`, `"green"`, `"cyan"`, `"blue"`, `"purple"` and `"pink"` to
  colors.

  Palettes: Catppuccin (Latte, Frappé, Macchiato, Mocha), Dracula, Nord,
  Gruvbox (dark), Solarized (dark and light), Tokyo Night, Rosé Pine and One
  Dark. `lookup/1` also takes the short names people use (`"catppuccin"` is
  Mocha, `"solarized"` is dark) and a mode word (`"catppuccin light"` is
  Latte).
  """

  @type palette :: %{String.t() => term()}

  @palettes %{
    "catppuccin-mocha" => %{
      "mode" => "dark",
      "canvas" => "#1e1e2e",
      "panel" => "#313244",
      "text" => "#cdd6f4",
      "muted" => "#a6adc8",
      "accents" => %{
        "red" => "#f38ba8",
        "orange" => "#fab387",
        "yellow" => "#f9e2af",
        "green" => "#a6e3a1",
        "cyan" => "#94e2d5",
        "blue" => "#89b4fa",
        "purple" => "#cba6f7",
        "pink" => "#f5c2e7"
      }
    },
    "catppuccin-macchiato" => %{
      "mode" => "dark",
      "canvas" => "#24273a",
      "panel" => "#363a4f",
      "text" => "#cad3f5",
      "muted" => "#a5adcb",
      "accents" => %{
        "red" => "#ed8796",
        "orange" => "#f5a97f",
        "yellow" => "#eed49f",
        "green" => "#a6da95",
        "cyan" => "#8bd5ca",
        "blue" => "#8aadf4",
        "purple" => "#c6a0f6",
        "pink" => "#f5bde6"
      }
    },
    "catppuccin-frappe" => %{
      "mode" => "dark",
      "canvas" => "#303446",
      "panel" => "#414559",
      "text" => "#c6d0f5",
      "muted" => "#a5adce",
      "accents" => %{
        "red" => "#e78284",
        "orange" => "#ef9f76",
        "yellow" => "#e5c890",
        "green" => "#a6d189",
        "cyan" => "#81c8be",
        "blue" => "#8caaee",
        "purple" => "#ca9ee6",
        "pink" => "#f4b8e4"
      }
    },
    "catppuccin-latte" => %{
      "mode" => "light",
      "canvas" => "#eff1f5",
      "panel" => "#ccd0da",
      "text" => "#4c4f69",
      "muted" => "#6c6f85",
      "accents" => %{
        "red" => "#d20f39",
        "orange" => "#fe640b",
        "yellow" => "#df8e1d",
        "green" => "#40a02b",
        "cyan" => "#179299",
        "blue" => "#1e66f5",
        "purple" => "#8839ef",
        "pink" => "#ea76cb"
      }
    },
    "dracula" => %{
      "mode" => "dark",
      "canvas" => "#282a36",
      "panel" => "#44475a",
      "text" => "#f8f8f2",
      "muted" => "#a4abd0",
      "accents" => %{
        "red" => "#ff5555",
        "orange" => "#ffb86c",
        "yellow" => "#f1fa8c",
        "green" => "#50fa7b",
        "cyan" => "#8be9fd",
        "blue" => "#6272a4",
        "purple" => "#bd93f9",
        "pink" => "#ff79c6"
      }
    },
    "nord" => %{
      "mode" => "dark",
      "canvas" => "#2e3440",
      "panel" => "#3b4252",
      "text" => "#eceff4",
      "muted" => "#d8dee9",
      "accents" => %{
        "red" => "#bf616a",
        "orange" => "#d08770",
        "yellow" => "#ebcb8b",
        "green" => "#a3be8c",
        "cyan" => "#88c0d0",
        "blue" => "#81a1c1",
        "purple" => "#b48ead",
        "pink" => "#b48ead"
      }
    },
    "gruvbox-dark" => %{
      "mode" => "dark",
      "canvas" => "#282828",
      "panel" => "#3c3836",
      "text" => "#ebdbb2",
      "muted" => "#a89984",
      "accents" => %{
        "red" => "#fb4934",
        "orange" => "#fe8019",
        "yellow" => "#fabd2f",
        "green" => "#b8bb26",
        "cyan" => "#8ec07c",
        "blue" => "#83a598",
        "purple" => "#d3869b",
        "pink" => "#d3869b"
      }
    },
    "solarized-dark" => %{
      "mode" => "dark",
      "canvas" => "#002b36",
      "panel" => "#073642",
      "text" => "#eee8d5",
      "muted" => "#93a1a1",
      "accents" => %{
        "red" => "#dc322f",
        "orange" => "#cb4b16",
        "yellow" => "#b58900",
        "green" => "#859900",
        "cyan" => "#2aa198",
        "blue" => "#268bd2",
        "purple" => "#6c71c4",
        "pink" => "#d33682"
      }
    },
    "solarized-light" => %{
      "mode" => "light",
      "canvas" => "#fdf6e3",
      "panel" => "#eee8d5",
      "text" => "#073642",
      "muted" => "#586e75",
      "accents" => %{
        "red" => "#dc322f",
        "orange" => "#cb4b16",
        "yellow" => "#b58900",
        "green" => "#859900",
        "cyan" => "#2aa198",
        "blue" => "#268bd2",
        "purple" => "#6c71c4",
        "pink" => "#d33682"
      }
    },
    "tokyo-night" => %{
      "mode" => "dark",
      "canvas" => "#1a1b26",
      "panel" => "#24283b",
      "text" => "#c0caf5",
      "muted" => "#9aa5ce",
      "accents" => %{
        "red" => "#f7768e",
        "orange" => "#ff9e64",
        "yellow" => "#e0af68",
        "green" => "#9ece6a",
        "cyan" => "#7dcfff",
        "blue" => "#7aa2f7",
        "purple" => "#bb9af7",
        "pink" => "#bb9af7"
      }
    },
    "rose-pine" => %{
      "mode" => "dark",
      "canvas" => "#191724",
      "panel" => "#26233a",
      "text" => "#e0def4",
      "muted" => "#908caa",
      "accents" => %{
        "red" => "#eb6f92",
        "orange" => "#ebbcba",
        "yellow" => "#f6c177",
        "green" => "#31748f",
        "cyan" => "#9ccfd8",
        "blue" => "#9ccfd8",
        "purple" => "#c4a7e7",
        "pink" => "#ebbcba"
      }
    },
    "one-dark" => %{
      "mode" => "dark",
      "canvas" => "#282c34",
      "panel" => "#3e4451",
      "text" => "#abb2bf",
      "muted" => "#7f848e",
      "accents" => %{
        "red" => "#e06c75",
        "orange" => "#d19a66",
        "yellow" => "#e5c07b",
        "green" => "#98c379",
        "cyan" => "#56b6c2",
        "blue" => "#61afef",
        "purple" => "#c678dd",
        "pink" => "#c678dd"
      }
    }
  }

  @aliases %{
    "catppuccin" => "catppuccin-mocha",
    "mocha" => "catppuccin-mocha",
    "macchiato" => "catppuccin-macchiato",
    "frappe" => "catppuccin-frappe",
    "frappé" => "catppuccin-frappe",
    "latte" => "catppuccin-latte",
    "gruvbox" => "gruvbox-dark",
    "solarized" => "solarized-dark",
    "tokyo night" => "tokyo-night",
    "tokyonight" => "tokyo-night",
    "rose pine" => "rose-pine",
    "rosé pine" => "rose-pine",
    "rosepine" => "rose-pine",
    "one dark" => "one-dark",
    "onedark" => "one-dark"
  }

  @light_variants %{
    "catppuccin-mocha" => "catppuccin-latte",
    "solarized-dark" => "solarized-light"
  }

  @doc "Returns the names of the palettes."
  @spec names() :: [String.t()]
  def names, do: @palettes |> Map.keys() |> Enum.sort()

  @doc "Returns every name `lookup/1` understands (palettes and short names), sorted."
  @spec known() :: [String.t()]
  def known, do: (names() ++ Map.keys(@aliases)) |> Enum.sort()

  @doc """
  Finds the palette a phrase names, returning it with the name matched, or
  `:error`. Spaces, dashes and underscores are alike; a `light` or `dark` in
  the phrase picks that mode when the palette has both.
  """
  @spec lookup(String.t()) :: {:ok, palette(), String.t()} | :error
  def lookup(phrase) do
    text = phrase |> String.downcase() |> String.replace(~r/[-_]+/, " ")

    candidates =
      (Map.keys(@aliases) ++ Enum.map(names(), &String.replace(&1, "-", " ")))
      |> Enum.sort_by(&(-String.length(&1)))

    case Enum.find(candidates, &mentions?(text, &1)) do
      nil -> :error
      found -> {:ok, resolve(found, text), found}
    end
  end

  defp mentions?(text, name),
    do: Regex.match?(~r/(^|[^a-zé])#{Regex.escape(name)}($|[^a-zé])/u, text)

  defp resolve(found, text) do
    id = Map.get(@aliases, found) || String.replace(found, " ", "-")
    id = if Regex.match?(~r/\blight\b/, text), do: Map.get(@light_variants, id, id), else: id
    Map.put(Map.fetch!(@palettes, id), "name", id)
  end
end
