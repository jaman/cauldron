defmodule Cauldron.Hearth.Theme.Roles do
  @moduledoc """
  Turns a palette (see `Cauldron.Hearth.Theme.Registry`) into the roles a consumer
  asks for, and makes sure they can be read.

  A theme is a map of strings:

    * `"name"` and `"mode"` (`"dark"` or `"light"`)
    * `"canvas"`, `"panel"`, `"text"`, `"muted"` - the background, a raised
      surface, text and quiet text
    * `"object"` (the thing being operated on), `"problem"`, `"look"` (what
      to look at) and `"agree"`
    * `"series"` - six colors for telling named things apart
    * `"accents"` - the eight named accents, for terminals and the like

  `legible/1` moves colors until text has at least 4.5 to 1 contrast against
  the canvas, quiet text 4.5 to 1 and every accent 3 to 1, and returns notes
  naming each color it moved.
  """

  alias Cauldron.Hearth.Theme.Color

  @series_order ["blue", "yellow", "purple", "green", "red", "cyan"]

  @type theme :: %{String.t() => term()}

  @doc "Builds a theme from a palette map."
  @spec from_palette(map()) :: theme()
  def from_palette(palette) do
    accents = palette["accents"]

    %{
      "name" => palette["name"],
      "mode" => palette["mode"],
      "canvas" => palette["canvas"],
      "panel" => palette["panel"],
      "text" => palette["text"],
      "muted" => palette["muted"],
      "object" => accents["blue"],
      "problem" => accents["red"],
      "look" => accents["yellow"],
      "agree" => accents["green"],
      "series" => Enum.map(@series_order, &accents[&1]),
      "accents" => accents
    }
  end

  @doc "Returns the theme made legible and the notes on what was moved."
  @spec legible(theme()) :: {theme(), [String.t()]}
  def legible(theme) do
    canvas = theme["canvas"]

    {theme, notes} = fix(theme, [], ["text"], canvas, 7.0)
    {theme, notes} = fix(theme, notes, ["muted"], canvas, 4.5)
    {theme, notes} = fix(theme, notes, ["object", "problem", "look", "agree"], canvas, 3.0)
    {series, series_moved} = fix_list(theme["series"], canvas, 3.0)
    {accents, accents_moved} = fix_map(theme["accents"], canvas, 3.0)

    notes =
      notes ++
        if(series_moved,
          do: ["series colors moved to reach 3 to 1 contrast against the background"],
          else: []
        ) ++
        if(accents_moved,
          do: ["accent colors moved to reach 3 to 1 contrast against the background"],
          else: []
        )

    {%{theme | "series" => series, "accents" => accents}, notes}
  end

  defp fix(theme, notes, keys, canvas, ratio) do
    Enum.reduce(keys, {theme, notes}, fn key, {acc, acc_notes} ->
      fixed = Color.ensure_contrast(acc[key], canvas, ratio)

      if fixed == acc[key],
        do: {acc, acc_notes},
        else:
          {Map.put(acc, key, fixed),
           acc_notes ++
             [
               "#{key} moved from #{acc[key]} to #{fixed} to reach #{ratio} to 1 contrast against the background"
             ]}
    end)
  end

  defp fix_list(colors, canvas, ratio) do
    fixed = Enum.map(colors, &Color.ensure_contrast(&1, canvas, ratio))
    {fixed, fixed != colors}
  end

  defp fix_map(colors, canvas, ratio) do
    fixed =
      Map.new(colors, fn {name, color} ->
        {name, Color.ensure_contrast(color, canvas, ratio)}
      end)

    {fixed, fixed != colors}
  end
end
