defmodule Linocut.Ramps do
  @moduledoc """
  A palette's colors as ramps: the shades of one hue, dark to light, keyed in a run of
  their own, so a `.pic`'s keys show which colors belong together and a whole ramp is
  recolored at once (`recolor KEYS COLOR` in `Linocut.Derive`).

  Colors with little saturation, and the very darkest, make the gray ramp. The rest fall
  into twelve ramps by hue, 30° each, named red, orange, yellow, lime, green, spring,
  cyan, azure, blue, violet, magenta and rose. `keys/1` keys the gray ramp first, then the
  ramps in that order, each dark to light, from `0`–`9`, `a`–`z` and `A`–`Z`. A ramp
  holds every color of its hue, so two parts of a picture in one hue (skin and leather
  are both orange) share a ramp.

      iex> Linocut.Ramps.keys([{200, 40, 40}, {20, 20, 20}, {120, 20, 20}])
      [{"0", {20, 20, 20}}, {"1", {120, 20, 20}}, {"2", {200, 40, 40}}]
      iex> Linocut.Ramps.ramps([{"0", {20, 20, 20}}, {"1", {120, 20, 20}}, {"2", {200, 40, 40}}])
      [{"gray", "0"}, {"red", "12"}]
  """

  @type color :: {byte(), byte(), byte()}

  @keys ~c"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
  @hues ~w(red orange yellow lime green spring cyan azure blue violet magenta rose)
  @gray_saturation 0.12
  @gray_lightness 0.06

  @doc "Every color given a key, in ramps (see the module documentation). Takes at most 62 colors."
  @spec keys([color()]) :: [{String.t(), color()}]
  def keys(colors) do
    distinct = Enum.uniq(colors)

    if length(distinct) > length(@keys),
      do: raise(ArgumentError, "#{length(distinct)} colors; a .pic keys at most #{length(@keys)}")

    distinct
    |> Enum.sort_by(&order/1)
    |> Enum.zip(@keys)
    |> Enum.map(fn {color, key} -> {<<key>>, color} end)
  end

  @doc "The ramps of a palette keyed by `keys/1`, as `{name, keys}`, in key order."
  @spec ramps([{String.t(), color()}]) :: [{String.t(), String.t()}]
  def ramps(keyed) do
    keyed
    |> Enum.chunk_by(fn {_key, color} -> ramp(color) end)
    |> Enum.map(fn [{_key, color} | _] = run ->
      {ramp(color), Enum.map_join(run, &elem(&1, 0))}
    end)
  end

  @doc "The name of the ramp `color` falls in."
  @spec ramp(color()) :: String.t()
  def ramp(color), do: color |> family() |> family_name()

  @doc """
  `color` with the hue and saturation of `towards` and its own lightness, so the shades
  of a ramp stay as light and dark as they were.

      iex> Linocut.Ramps.recolor({120, 20, 20}, {0, 0, 255})
      {0, 0, 140}
  """
  @spec recolor(color(), color()) :: color()
  def recolor(color, towards) do
    {_hue, _saturation, lightness} = hsl(color)
    {hue, saturation, _lightness} = hsl(towards)
    rgb({hue, saturation, lightness})
  end

  defp order(color) do
    {_hue, _saturation, lightness} = hsl(color)
    {family(color), lightness}
  end

  defp family(color) do
    case hsl(color) do
      {_hue, saturation, lightness}
      when saturation < @gray_saturation or lightness < @gray_lightness ->
        0

      {hue, _saturation, _lightness} ->
        1 + rem(round(hue / 30), 12)
    end
  end

  defp family_name(0), do: "gray"
  defp family_name(family), do: Enum.at(@hues, family - 1)

  defp hsl({r, g, b}) do
    {r, g, b} = {r / 255, g / 255, b / 255}
    high = Enum.max([r, g, b])
    low = Enum.min([r, g, b])
    lightness = (high + low) / 2
    delta = high - low

    if delta == 0,
      do: {0.0, 0.0, lightness},
      else: {hue({r, g, b}, high, delta), delta / (1 - abs(2 * lightness - 1)), lightness}
  end

  defp hue({r, g, b}, r, delta), do: positive(60 * :math.fmod((g - b) / delta, 6))
  defp hue({r, g, b}, g, delta), do: positive(60 * ((b - r) / delta + 2))
  defp hue({r, g, _b}, _blue, delta), do: positive(60 * ((r - g) / delta + 4))

  defp positive(degrees) when degrees < 0, do: degrees + 360
  defp positive(degrees), do: degrees

  defp rgb({hue, saturation, lightness}) do
    chroma = (1 - abs(2 * lightness - 1)) * saturation
    second = chroma * (1 - abs(:math.fmod(hue / 60, 2) - 1))
    {r, g, b} = sector(hue, chroma, second)
    base = lightness - chroma / 2
    {channel(r + base), channel(g + base), channel(b + base)}
  end

  defp sector(hue, chroma, second) when hue < 60, do: {chroma, second, 0.0}
  defp sector(hue, chroma, second) when hue < 120, do: {second, chroma, 0.0}
  defp sector(hue, chroma, second) when hue < 180, do: {0.0, chroma, second}
  defp sector(hue, chroma, second) when hue < 240, do: {0.0, second, chroma}
  defp sector(hue, chroma, second) when hue < 300, do: {second, 0.0, chroma}
  defp sector(_hue, chroma, second), do: {chroma, 0.0, second}

  defp channel(value), do: value |> Kernel.*(255) |> round() |> max(0) |> min(255)
end
