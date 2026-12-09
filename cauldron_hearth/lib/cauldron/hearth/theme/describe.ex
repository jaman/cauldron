defmodule Cauldron.Hearth.Theme.Describe do
  @moduledoc """
  Reads a description of a look in words and builds a theme from it (see
  `Cauldron.Hearth.Theme.Roles` for the shape).

  What it understands:

    * a palette by name: `"follow Catppuccin"`, `"Dracula"`, `"solarized
      light"`, `"Tokyo Night"` (see `Cauldron.Hearth.Theme.Registry`); the palette's
      own colors are used
    * color words and what they point at: `purple`, `teal`, `coral`, `navy`,
      hex codes such as `#4b275f`, and names that stand for a family of
      colors (`elixir` is a purple, `rust` an orange, `ruby` a red); the
      first is the main hue, the second, if any, is mixed into the series
    * the overall brightness: `black`, `dark`, `night` or `white`, `light`;
      `light pastels` is a light background
    * the character of the accents: `pastel`/`pale`/`soft`, `vivid`/`bright`/
      `neon`, `muted`/`dusty`, `deep`/`rich`
    * a ramp: `light to dark purple` makes the series a run of that color
      from light to dark

  The result is made legible (text 7 to 1 contrast, accents 3 to 1) and the
  notes say what was understood and what was moved. A description with no
  color or palette word is an error that lists what is known.

      {:ok, theme, notes} = Describe.resolve("light to dark purple and black")
  """

  alias Cauldron.Hearth.Theme.Color
  alias Cauldron.Hearth.Theme.Registry
  alias Cauldron.Hearth.Theme.Roles

  @hues %{
    "red" => 355.0,
    "crimson" => 348.0,
    "maroon" => 350.0,
    "rose" => 345.0,
    "coral" => 10.0,
    "orange" => 28.0,
    "peach" => 25.0,
    "brown" => 25.0,
    "amber" => 42.0,
    "gold" => 45.0,
    "yellow" => 52.0,
    "lime" => 90.0,
    "green" => 135.0,
    "mint" => 150.0,
    "emerald" => 145.0,
    "teal" => 175.0,
    "turquoise" => 178.0,
    "cyan" => 188.0,
    "sky" => 200.0,
    "blue" => 215.0,
    "navy" => 225.0,
    "indigo" => 245.0,
    "lavender" => 260.0,
    "purple" => 272.0,
    "violet" => 270.0,
    "magenta" => 305.0,
    "pink" => 330.0,
    "grey" => 0.0,
    "gray" => 0.0
  }

  @anchors %{
    "elixir" => 272.0,
    "phoenix" => 14.0,
    "ruby" => 355.0,
    "rust" => 24.0,
    "python" => 212.0,
    "typescript" => 211.0,
    "javascript" => 52.0,
    "go" => 190.0,
    "erlang" => 350.0
  }

  @accent_hues %{
    "red" => 355.0,
    "orange" => 28.0,
    "yellow" => 48.0,
    "green" => 135.0,
    "cyan" => 188.0,
    "blue" => 215.0,
    "purple" => 272.0,
    "pink" => 330.0
  }
  @levels [
    {~w(pastel pastels pale soft), {0.55, 0.8}},
    {~w(vivid bright neon saturated), {0.9, 0.6}},
    {~w(muted dusty dull), {0.3, 0.6}},
    {~w(deep rich), {0.7, 0.4}}
  ]
  @ramp_words ~w(light pale pastel bright dark deep)
  @ramp_levels %{
    "light" => 0.82,
    "pale" => 0.86,
    "pastel" => 0.8,
    "bright" => 0.65,
    "dark" => 0.3,
    "deep" => 0.28
  }

  @doc "Builds a theme from a description. Returns the theme and the notes."
  @spec resolve(String.t()) :: {:ok, Roles.theme(), [String.t()]} | {:error, String.t()}
  def resolve(description) do
    text = description |> String.downcase() |> String.trim()

    case Registry.lookup(text) do
      {:ok, palette, matched} ->
        {theme, notes} = palette |> Roles.from_palette() |> Roles.legible()
        {:ok, theme, ["followed the #{matched} palette" | notes]}

      :error ->
        generate(text)
    end
  end

  defp generate(text) do
    words = String.split(text, ~r/[^a-z#0-9é]+/, trim: true)
    hues = hues(words, text)

    if hues == [] and not Enum.any?(words, &(&1 in ["black", "white", "dark", "light"])) do
      {:error,
       "No color or palette word understood in #{inspect(text)}. Palettes: #{Enum.join(Registry.known(), ", ")}. Colors: #{@hues |> Map.keys() |> Enum.sort() |> Enum.join(", ")}."}
    else
      build(words, text, hues)
    end
  end

  defp build(words, text, hues) do
    ramp = ramp(text)
    mode = mode(words, ramp)
    {saturation, lightness} = level(words, mode)
    primary = List.first(hues, 215.0)
    secondary = Enum.at(hues, 1, primary + 150)
    canvas_tint = if "black" in words or "white" in words, do: 0.12, else: 0.25

    palette =
      Map.merge(base(mode, primary, canvas_tint), %{
        "name" => "described",
        "mode" => Atom.to_string(mode),
        "accents" =>
          Map.new(@accent_hues, fn {name, hue} ->
            {name, Color.from_hsl({hue, saturation, lightness})}
          end)
      })

    roles = Roles.from_palette(palette)
    series = series(ramp, {primary, secondary}, saturation, lightness, palette["canvas"])

    roles =
      roles
      |> Map.put("series", series)
      |> Map.put("object", object(series, ramp))
      |> then(fn theme ->
        if ramp, do: Map.put(theme, "look", ramp_end(series, mode)), else: theme
      end)

    {theme, notes} = Roles.legible(roles)
    {:ok, theme, understood(mode, hues, ramp, saturation, lightness) ++ notes}
  end

  defp hues(words, text) do
    from_words =
      for word <- words,
          hue = Map.get(@hues, word) || Map.get(@anchors, word),
          word not in ["grey", "gray"],
          do: hue

    from_hex =
      for [hex] <- Regex.scan(~r/#[0-9a-f]{6}/, text),
          {hue, saturation, _lightness} = Color.to_hsl(hex),
          saturation > 0.05,
          do: hue

    from_words ++ from_hex
  end

  defp ramp(text) do
    case Regex.run(
           ~r/\b(#{Enum.join(@ramp_words, "|")}) to (#{Enum.join(@ramp_words, "|")})\b/,
           text
         ) do
      [_whole, from, to] -> {Map.fetch!(@ramp_levels, from), Map.fetch!(@ramp_levels, to)}
      nil -> nil
    end
  end

  defp mode(words, ramp) do
    cond do
      "black" in words or "night" in words -> :dark
      "white" in words -> :light
      ramp != nil -> :dark
      "light" in words and "dark" not in words -> :light
      true -> :dark
    end
  end

  defp level(words, mode) do
    found =
      Enum.find_value(@levels, fn {names, level} ->
        if Enum.any?(names, &(&1 in words)), do: level
      end)

    found || if(mode == :dark, do: {0.65, 0.68}, else: {0.6, 0.42})
  end

  defp base(:dark, hue, tint) do
    %{
      "canvas" => Color.from_hsl({hue, tint, 0.06}),
      "panel" => Color.from_hsl({hue, tint, 0.12}),
      "text" => Color.from_hsl({hue, 0.15, 0.93}),
      "muted" => Color.from_hsl({hue, 0.1, 0.68})
    }
  end

  defp base(:light, hue, tint) do
    %{
      "canvas" => Color.from_hsl({hue, tint + 0.1, 0.97}),
      "panel" => Color.from_hsl({hue, tint + 0.05, 0.92}),
      "text" => Color.from_hsl({hue, 0.3, 0.16}),
      "muted" => Color.from_hsl({hue, 0.15, 0.38})
    }
  end

  defp series({from, to}, {hue, _second}, saturation, _lightness, canvas) do
    {_hue, _saturation, reachable} =
      {hue, saturation, to}
      |> Color.from_hsl()
      |> Color.ensure_contrast(canvas, 3.0)
      |> Color.to_hsl()

    end_lightness = if from > to, do: max(to, reachable), else: min(to, reachable)

    for(
      step <- 0..5,
      do: Color.from_hsl({hue, saturation, from + (end_lightness - from) * step / 5})
    )
  end

  defp series(nil, {primary, secondary}, saturation, lightness, _canvas) do
    for offset <- [primary, secondary, primary + 60, primary + 210, primary + 300, primary + 100],
        do: Color.from_hsl({offset, saturation, lightness})
  end

  defp object(series, nil), do: hd(series)
  defp object(series, _ramp), do: Enum.at(series, div(length(series), 2))

  defp ramp_end(series, :dark), do: hd(series)
  defp ramp_end(series, :light), do: List.last(series)

  defp understood(mode, hues, ramp, saturation, lightness) do
    [
      "#{mode} background",
      if(hues == [], do: "no hue named; blue used", else: "main hue #{round(hd(hues))} degrees"),
      if(ramp,
        do: "series is a run of the main hue from light to dark",
        else: "series spread around the main hue"
      ),
      "accents at saturation #{Float.round(saturation, 2)} and lightness #{Float.round(lightness, 2)}"
    ]
  end
end
