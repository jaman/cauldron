defmodule Cauldron2D.Projection.Light do
  @moduledoc """
  A light: a point above the ground that lights the surfaces around it, as
  `Cauldron2D.Projection.Lighting` draws it.

      Cauldron2D.Projection.Light.new(
        at: {8.5, 6.5},
        height: 1.2,
        color: {255, 190, 110},
        reach: 5.0
      )

  `:at` is where it stands on the ground, in tiles, and is required. `:height` is how far
  above the ground it is, in stories. A surface whose distance from the light, counted in
  all three directions, is `d` gets `color / 255 * intensity * falloff(d / reach)` of
  light, and nothing at `reach` or beyond.

  `:falloff` is the shape of that fade, `q` running `0.0` at the light to `1.0` at its
  reach:

    * `:smooth` — `(1 - q²)²`, bright across most of its reach and soft at the edge
    * `:linear` — `1 - q`
    * `:sharp` — `(1 - q)²`, bright close by and dim soon after
    * `{:curve, values}` — up to 32 numbers spaced evenly from the light to its reach,
      read between by straight lines

  With `:shadow` true, cells whose standing arts rise above the line from a surface to the
  light keep the light off that surface. A light inside a standing cell is not blocked by
  that cell.

  `:group` names a set of baked lights that `Cauldron2D.Projection.Lighting`'s `:levels`
  turns up or down together without baking them again.

  Every field but `:at` takes its default from `config :cauldron_2d,
  Cauldron2D.Projection.Light` where that sets it, and else from `fields/0`.
  """

  @enforce_keys [:at]
  defstruct [
    :at,
    height: 0.5,
    color: {255, 255, 255},
    intensity: 1.0,
    reach: 4.0,
    falloff: :smooth,
    shadow: true,
    group: nil
  ]

  @type falloff :: :smooth | :linear | :sharp | {:curve, [number()]}
  @type t :: %__MODULE__{
          at: {number(), number()},
          height: number(),
          color: {byte(), byte(), byte()},
          intensity: number(),
          reach: number(),
          falloff: falloff(),
          shadow: boolean(),
          group: term()
        }

  @fields [
    height: [default: 0.5, doc: "stories above the ground"],
    color: [default: {255, 255, 255}, doc: "`{red, green, blue}`"],
    intensity: [default: 1.0, doc: "how strongly the color is given, `0.0` and up"],
    reach: [default: 4.0, doc: "tiles to where the light ends, above `0.0`"],
    falloff: [default: :smooth, doc: "`:smooth`, `:linear`, `:sharp` or `{:curve, values}`"],
    shadow: [default: true, doc: "whether standing arts block it"],
    group: [default: nil, doc: "the set of baked lights it is turned up and down with"]
  ]

  @kinds %{linear: 0, smooth: 1, sharp: 2}
  @curve_points 32

  @doc "The fields a light has besides `:at`, each with its default and what it means."
  @spec fields() :: keyword(keyword())
  def fields, do: @fields

  @doc """
  A light from its fields, a map or a keyword list. Passing a light back in returns it as
  it is. Raises `ArgumentError` for a field out of its range.
  """
  @spec new(t() | keyword() | map()) :: t()
  def new(%__MODULE__{} = light), do: light

  def new(fields) do
    given = Map.new(fields)
    configured = Map.new(Application.get_env(:cauldron_2d, __MODULE__, []))

    defaults =
      Map.new(@fields, fn {key, spec} ->
        {key, Map.get(configured, key, Keyword.fetch!(spec, :default))}
      end)

    defaults
    |> Map.merge(Map.take(given, [:at | Keyword.keys(@fields)]))
    |> then(&struct!(__MODULE__, &1))
    |> checked()
  end

  @doc "Every light of a list, as `new/1` builds one."
  @spec list([t() | keyword() | map()]) :: [t()]
  def list(lights), do: Enum.map(lights, &new/1)

  @doc """
  The light as `Cauldron2D.Projection.Lighting.Native` takes it, its color multiplied by
  `level` as well as by its intensity.
  """
  @spec encode(t(), number()) :: tuple()
  def encode(%__MODULE__{at: {x, y}} = light, level) do
    {red, green, blue} = light.color
    strength = light.intensity * level

    {x / 1, y / 1, light.height / 1, red / 255 * strength, green / 255 * strength,
     blue / 255 * strength, light.reach / 1, kind(light.falloff), shadow(light.shadow),
     curve(light.falloff)}
  end

  defp kind({:curve, _values}), do: 3
  defp kind(name), do: Map.fetch!(@kinds, name)

  defp shadow(true), do: 1
  defp shadow(false), do: 0

  defp curve({:curve, values}),
    do: for(value <- values, into: <<>>, do: <<value / 1::float-native-64>>)

  defp curve(_name), do: <<>>

  defp checked(%__MODULE__{} = light) do
    with {:ok, _} <- placed(light.at),
         {:ok, _} <- positive(light.reach, :reach),
         {:ok, _} <- at_least_zero(light.intensity, :intensity),
         {:ok, _} <- at_least_zero(light.height, :height),
         {:ok, _} <- color(light.color),
         {:ok, _} <- falloff(light.falloff) do
      light
    else
      {:error, message} -> raise ArgumentError, message
    end
  end

  defp placed({x, y}) when is_number(x) and is_number(y), do: {:ok, {x, y}}
  defp placed(at), do: {:error, ":at must be {x, y} in tiles, got #{inspect(at)}"}

  defp positive(value, _key) when is_number(value) and value > 0, do: {:ok, value}

  defp positive(value, key),
    do: {:error, "#{inspect(key)} must be above 0, got #{inspect(value)}"}

  defp at_least_zero(value, _key) when is_number(value) and value >= 0, do: {:ok, value}

  defp at_least_zero(value, key),
    do: {:error, "#{inspect(key)} must be 0 or more, got #{inspect(value)}"}

  defp color({red, green, blue} = color)
       when red in 0..255 and green in 0..255 and blue in 0..255,
       do: {:ok, color}

  defp color(color), do: {:error, ":color must be {red, green, blue}, got #{inspect(color)}"}

  defp falloff(name) when is_map_key(@kinds, name), do: {:ok, name}

  defp falloff({:curve, [_ | _] = values} = curve)
       when length(values) <= @curve_points,
       do: if(Enum.all?(values, &is_number/1), do: {:ok, curve}, else: bad_falloff(curve))

  defp falloff(other), do: bad_falloff(other)

  defp bad_falloff(other),
    do:
      {:error,
       ":falloff must be :smooth, :linear, :sharp or {:curve, values} of up to " <>
         "#{@curve_points} numbers, got #{inspect(other)}"}
end
