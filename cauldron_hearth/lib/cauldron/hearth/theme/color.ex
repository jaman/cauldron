defmodule Cauldron.Hearth.Theme.Color do
  @moduledoc """
  Color arithmetic on `"#rrggbb"` strings: conversion to and from hue,
  saturation and lightness, mixing, WCAG contrast, and moving a color's
  lightness until it reads against a background.

  Hue is in degrees (0 to 360), saturation and lightness from 0.0 to 1.0.
  """

  @type hex :: String.t()
  @type hsl :: {float(), float(), float()}

  @doc "Returns `{red, green, blue}` (0 to 255) of a hex color."
  @spec to_rgb(hex()) :: {0..255, 0..255, 0..255}
  def to_rgb("#" <> hex) do
    <<red::binary-size(2), green::binary-size(2), blue::binary-size(2)>> = hex
    {String.to_integer(red, 16), String.to_integer(green, 16), String.to_integer(blue, 16)}
  end

  @doc "Returns the hex color of `{red, green, blue}`."
  @spec from_rgb({number(), number(), number()}) :: hex()
  def from_rgb({red, green, blue}) do
    "#" <>
      Enum.map_join(
        [red, green, blue],
        &(&1
          |> round()
          |> min(255)
          |> max(0)
          |> Integer.to_string(16)
          |> String.pad_leading(2, "0"))
      )
  end

  @doc "Returns `{hue, saturation, lightness}` of a hex color."
  @spec to_hsl(hex()) :: hsl()
  def to_hsl(hex) do
    {red, green, blue} = hex |> to_rgb() |> then(fn {r, g, b} -> {r / 255, g / 255, b / 255} end)
    high = Enum.max([red, green, blue])
    low = Enum.min([red, green, blue])
    lightness = (high + low) / 2
    delta = high - low

    if delta == 0 do
      {0.0, 0.0, lightness}
    else
      saturation = delta / (1 - abs(2 * lightness - 1))
      {hue(red, green, blue, high, delta), saturation, lightness}
    end
  end

  @doc "Returns the hex color of `{hue, saturation, lightness}`."
  @spec from_hsl(hsl()) :: hex()
  def from_hsl({hue, saturation, lightness}) do
    saturation = clamp(saturation)
    lightness = clamp(lightness)
    chroma = (1 - abs(2 * lightness - 1)) * saturation
    hue = :math.fmod(hue + 360.0, 360.0) / 60
    x = chroma * (1 - abs(:math.fmod(hue, 2) - 1))
    {red, green, blue} = sector(trunc(hue), chroma, x)
    offset = lightness - chroma / 2
    from_rgb({(red + offset) * 255, (green + offset) * 255, (blue + offset) * 255})
  end

  @doc "Returns the color `share` (0.0 to 1.0) of the way from `from` to `to`."
  @spec mix(hex(), hex(), float()) :: hex()
  def mix(from, to, share) do
    {r1, g1, b1} = to_rgb(from)
    {r2, g2, b2} = to_rgb(to)
    from_rgb({r1 + (r2 - r1) * share, g1 + (g2 - g1) * share, b1 + (b2 - b1) * share})
  end

  @doc "Returns the relative luminance (0.0 black to 1.0 white) of a hex color."
  @spec luminance(hex()) :: float()
  def luminance(hex) do
    {red, green, blue} = to_rgb(hex)
    0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  end

  @doc "Returns the WCAG contrast ratio of two colors, from 1.0 to 21.0."
  @spec contrast(hex(), hex()) :: float()
  def contrast(first, second) do
    {high, low} =
      Enum.max_by([luminance(first), luminance(second)], & &1)
      |> then(&{&1, Enum.min([luminance(first), luminance(second)])})

    (high + 0.05) / (low + 0.05)
  end

  @doc """
  Returns `color` with its lightness moved, away from the background's
  lightness, until it has at least `ratio` contrast against `background`
  (or until it cannot move further).
  """
  @spec ensure_contrast(hex(), hex(), number()) :: hex()
  def ensure_contrast(color, background, ratio) do
    if contrast(color, background) >= ratio do
      color
    else
      {hue, saturation, lightness} = to_hsl(color)
      direction = if luminance(background) < 0.4, do: 1.0, else: -1.0
      move(hue, saturation, lightness, direction, background, ratio)
    end
  end

  defp move(hue, saturation, lightness, direction, background, ratio) do
    next = lightness + direction * 0.02
    candidate = from_hsl({hue, saturation, next})

    cond do
      contrast(candidate, background) >= ratio -> candidate
      next <= 0.0 or next >= 1.0 -> candidate
      true -> move(hue, saturation, next, direction, background, ratio)
    end
  end

  defp hue(red, green, blue, high, delta) do
    degrees =
      cond do
        high == red -> :math.fmod((green - blue) / delta, 6)
        high == green -> (blue - red) / delta + 2
        true -> (red - green) / delta + 4
      end

    :math.fmod(degrees * 60 + 360, 360)
  end

  defp sector(0, chroma, x), do: {chroma, x, 0.0}
  defp sector(1, chroma, x), do: {x, chroma, 0.0}
  defp sector(2, chroma, x), do: {0.0, chroma, x}
  defp sector(3, chroma, x), do: {0.0, x, chroma}
  defp sector(4, chroma, x), do: {x, 0.0, chroma}
  defp sector(_five, chroma, x), do: {chroma, 0.0, x}

  defp linear(channel) do
    value = channel / 255
    if value <= 0.03928, do: value / 12.92, else: :math.pow((value + 0.055) / 1.055, 2.4)
  end

  defp clamp(value), do: value |> max(0.0) |> min(1.0)
end
