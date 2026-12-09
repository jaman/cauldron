defmodule Cauldron.Hearth.Theme.Panes do
  @moduledoc """
  Hearth's additions to a theme (`Cauldron.Hearth.Theme`): the surfaces its panes draw
  on, its own roles, colors checked against every surface they are drawn on, and the
  outputs its front ends read.

  The surfaces are `canvas`, `panel`, `selection` (a selected row or thing) and `hover`.
  Text keeps 7 to 1 contrast against each, quiet text 4.5 to 1, the code panes' syntax
  colors 4.5 to 1, and every other role 3 to 1.

  Hearth's roles are `solid` and `sensor` (collision shapes), `selected`, `playing` (the
  frame around a running game), `unsaved`, `lit` (a rule as it runs), and the code panes'
  syntax colors `keyword`, `string`, `number`, `function`, `module`, `atom` and `comment`.

      {:ok, theme, _notes} = Cauldron.Hearth.Theme.resolve("catppuccin mocha")
      Cauldron.Hearth.Theme.Panes.css(theme)
  """

  alias Cauldron.Hearth.Theme
  alias Cauldron.Hearth.Theme.Color

  @surfaces ~w(canvas panel selection hover)
  @syntax ~w(keyword string number function module atom comment)
  @marks ~w(solid sensor selected playing unsaved lit object problem look agree)

  @doc "The surfaces of `theme`: its canvas and panel, and the selection and hover made from them."
  @spec surfaces(Theme.Roles.theme()) :: %{String.t() => String.t()}
  def surfaces(theme) do
    %{
      "canvas" => theme["canvas"],
      "panel" => theme["panel"],
      "selection" => Color.mix(theme["panel"], theme["object"], 0.24),
      "hover" => Color.mix(theme["panel"], theme["text"], 0.07)
    }
  end

  @doc "Hearth's roles of `theme`, and its text and quiet text, each legible on every surface."
  @spec roles(Theme.Roles.theme()) :: %{String.t() => String.t()}
  def roles(theme) do
    accents = theme["accents"]
    surfaces = Map.values(surfaces(theme))
    pick = fn names -> Enum.find_value(names, &accents[&1]) end

    wanted = %{
      "text" => {theme["text"], 7.0},
      "muted" => {theme["muted"], 4.5},
      "object" => {theme["object"], 3.0},
      "problem" => {theme["problem"], 3.0},
      "look" => {theme["look"], 3.0},
      "agree" => {theme["agree"], 3.0},
      "solid" => {pick.(~w(orange peach red)), 3.0},
      "sensor" => {pick.(~w(cyan teal sky blue)), 3.0},
      "selected" => {theme["object"], 3.0},
      "playing" => {theme["agree"], 3.0},
      "unsaved" => {theme["look"], 3.0},
      "lit" => {pick.(~w(yellow orange)), 3.0},
      "keyword" => {pick.(~w(purple mauve magenta pink)), 4.5},
      "string" => {pick.(~w(green)), 4.5},
      "number" => {pick.(~w(orange peach yellow)), 4.5},
      "function" => {pick.(~w(blue)), 4.5},
      "module" => {pick.(~w(yellow orange)), 4.5},
      "atom" => {pick.(~w(cyan teal sky)), 4.5},
      "comment" => {theme["muted"], 4.5}
    }

    Map.new(wanted, fn {role, {color, ratio}} ->
      {role, legible_on(color || theme["text"], surfaces, ratio)}
    end)
  end

  @doc "A stylesheet block of custom properties for `theme`, under `selector`."
  @spec css(Theme.Roles.theme(), String.t()) :: String.t()
  def css(theme, selector \\ ":root") do
    surfaces = for {name, color} <- Enum.sort(surfaces(theme)), do: "  --#{name}: #{color};"
    roles = for {name, color} <- Enum.sort(roles(theme)), do: "  --#{name}: #{color};"

    series =
      for {color, place} <- Enum.with_index(theme["series"], 1),
          do: "  --series-#{place}: #{legible_on(color, Map.values(surfaces(theme)), 3.0)};"

    "#{selector} {\n  color-scheme: #{theme["mode"]};\n" <>
      Enum.join(surfaces ++ roles ++ series, "\n") <> "\n}\n"
  end

  @doc """
  A stylesheet for a light and a dark theme: the light by default, the dark when the
  system asks for it, and either when the page's root sets `data-theme` to `light` or
  `dark`.
  """
  @spec css_pair(Theme.Roles.theme(), Theme.Roles.theme()) :: String.t()
  def css_pair(light, dark) do
    css(light, ":root") <>
      "@media (prefers-color-scheme: dark) {\n" <>
      css(dark, ":root:not([data-theme=\"light\"])") <>
      "}\n" <>
      css(light, ":root[data-theme=\"light\"]") <> css(dark, ":root[data-theme=\"dark\"]")
  end

  @doc "Every role and surface of `theme` as 24-bit colors, for terminals that have them."
  @spec true_color(Theme.Roles.theme()) :: %{String.t() => {0..255, 0..255, 0..255}}
  def true_color(theme) do
    theme
    |> surfaces()
    |> Map.merge(roles(theme))
    |> Map.new(fn {name, color} -> {name, Color.to_rgb(color)} end)
  end

  @doc "The roles drawn as marks over the scene, the syntax roles, and the surfaces."
  @spec names() :: %{marks: [String.t()], syntax: [String.t()], surfaces: [String.t()]}
  def names, do: %{marks: @marks, syntax: @syntax, surfaces: @surfaces}

  defp legible_on(color, surfaces, ratio) do
    Enum.reduce(1..3, color, fn _round, color ->
      Enum.reduce(surfaces, color, &Color.ensure_contrast(&2, &1, ratio))
    end)
  end
end
