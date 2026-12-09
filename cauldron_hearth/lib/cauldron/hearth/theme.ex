defmodule Cauldron.Hearth.Theme do
  @moduledoc """
  A theme you can ask for in words, for video, terminal and web alike.

  `resolve/1` takes a description (`"follow Catppuccin"`, `"Elixir"`,
  `"light pastels"`, `"light to dark purple and black"`) or an explicit theme
  map, and returns a legible theme (see `Cauldron.Hearth.Theme.Roles`) with notes on
  what was understood and what was adjusted. `ansi/1` and `css/1` write a
  theme for a terminal and for a stylesheet, `vscode/2` and `neovim/2` for a
  code editor (see `Cauldron.Hearth.Theme.Editor`).

      {:ok, theme, notes} = Cauldron.Hearth.Theme.resolve("light to dark purple and black")
      Cauldron.Hearth.Theme.css(theme)
  """

  alias Cauldron.Hearth.Theme.Color
  alias Cauldron.Hearth.Theme.Describe
  alias Cauldron.Hearth.Theme.Roles

  @required ~w(canvas panel text muted object problem look agree series)

  @doc """
  Resolves a description or a theme map. A map must have every role
  (`canvas`, `panel`, `text`, `muted`, `object`, `problem`, `look`, `agree`
  and a `series` of colors); it is made legible and returned.
  """
  @spec resolve(String.t() | map()) :: {:ok, Roles.theme(), [String.t()]} | {:error, String.t()}
  def resolve(description) when is_binary(description), do: Describe.resolve(description)

  def resolve(%{} = theme) do
    case Enum.reject(@required, &Map.has_key?(theme, &1)) do
      [] ->
        {legible, notes} = theme |> Map.put_new("accents", %{}) |> Roles.legible()
        {:ok, legible, notes}

      missing ->
        {:error, "The theme lacks #{Enum.join(missing, ", ")}."}
    end
  end

  @doc """
  Returns the sixteen terminal colors and the foreground, background and
  cursor of a theme, as a map of strings to hex colors.
  """
  @spec ansi(Roles.theme()) :: %{String.t() => String.t()}
  def ansi(theme) do
    accents = theme["accents"]

    normal = %{
      "black" => theme["panel"],
      "red" => accents["red"],
      "green" => accents["green"],
      "yellow" => accents["yellow"],
      "blue" => accents["blue"],
      "magenta" => accents["pink"] || accents["purple"],
      "cyan" => accents["cyan"],
      "white" => theme["muted"]
    }

    bright =
      Map.new(normal, fn {name, color} ->
        {"bright_" <> name, Color.mix(color, theme["text"], 0.25)}
      end)

    normal
    |> Map.merge(bright)
    |> Map.merge(%{
      "foreground" => theme["text"],
      "background" => theme["canvas"],
      "cursor" => theme["look"]
    })
  end

  @doc "Returns a VS Code theme (a map to encode as JSON) named `name`."
  @spec vscode(Roles.theme(), String.t()) :: map()
  defdelegate vscode(theme, name), to: Cauldron.Hearth.Theme.Editor

  @doc "Returns a Neovim color scheme as Lua source, named `name`."
  @spec neovim(Roles.theme(), String.t()) :: String.t()
  defdelegate neovim(theme, name), to: Cauldron.Hearth.Theme.Editor

  @doc "Returns a stylesheet rule with the theme's colors as custom properties."
  @spec css(Roles.theme()) :: String.t()
  def css(theme) do
    roles =
      for key <- ~w(canvas panel text muted object problem look agree),
          do: "  --#{key}: #{theme[key]};"

    series =
      for {color, index} <- Enum.with_index(theme["series"], 1),
          do: "  --series-#{index}: #{color};"

    ":root {\n" <> Enum.join(roles ++ series, "\n") <> "\n}\n"
  end
end
