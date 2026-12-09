defmodule Cauldron2D.Projection.Lighting do
  @moduledoc """
  The light a picture is drawn in: an ambient light every surface gets, lights that stay
  where they are and are baked into the world, lights that move and are worked out every
  picture, and the settings that trade how it looks against what it costs. Every
  projection takes one as its `:lighting` option and lights the same world the same way.

      alias Cauldron2D.Projection.{Light, Lighting}

      Lighting.new(
        ambient: &MyGame.ambient/1,
        baked: [Light.new(at: {6.5, 4.5}, height: 1.5, color: {255, 196, 120}, reach: 5.0, group: :lanes)],
        live: [Light.new(at: player, height: 0.6, color: {255, 210, 150}, reach: 3.5)],
        levels: %{lanes: dusk}
      )

  ## What a light does

  Light is added up per channel at each surface: the ambient light, then every light that
  reaches it, each by its `Cauldron2D.Projection.Light` falloff, by how squarely the
  surface faces it and not at all where a standing art is in the way. A pixel is then
  multiplied by that light, the lamps add a little of their own color, and the result is
  clamped, as `Cauldron2D.Projection.Lighting.Shade` writes it out. A light of `1.0` in
  every channel and no lamps leaves a picture as it was.

  A surface is the top of a tile, a face of its standing arts, or an upright figure. The
  top of a tile with stories is at its full height, so a lamp below a roof does not light
  the roof. Every projection shows the same surfaces with the same light on them: the flat
  views (top-down, mode 7) light a tile's top where it stands, at its height.

  ## Baked and live

  `:baked` lights are worked out once per tile, top and faces, and kept in the atlas's
  cache beside its tints; a picture reads them back, a few lookups a pixel whatever the
  number of lights. A tile is baked again when the lights, the settings it was baked with
  or the stories standing around it change. `:levels` maps a light's `:group` to a number
  every light of the group is multiplied by when read back, so a set of lamps fades up and
  down without baking anything again; a group missing from it is at `1.0`, and a group at
  `0` costs nothing.

  `:live` lights are worked out for each picture, in C where the library built. With
  `live_on: :pixels` every pixel works out every live light that reaches it, exactly;
  with `live_on: :map` the live lights are baked into a fresh map for each picture, at
  `:resolution`, and read back like baked ones, which costs the same whatever the size of
  the picture.

  ## Ambient

  `:ambient` is one `{red, green, blue}` for the whole world, or a function from a tile to
  its color, so a game marks out regions its own way. With `blend: true` the color is
  read between tile centers and regions fade into each other; `false` gives each tile its
  own, sharp at the edges. One color costs nothing per tile.

  ## Settings

  Every setting below takes its default from `config :cauldron_2d,
  Cauldron2D.Projection.Lighting` where that sets it, and else from `settings/0`:

    * `:resolution` — samples along an edge of a tile and a story in a light map, `1` to
      `32`. More is smoother and closer to the exact light, and costs more to bake and to
      keep; the atlas's tile size samples every texel
    * `:filter` — `:smooth` reads a light map between samples, `:nearest` at the nearest
      one, which draws light in steps of `1 / resolution` of a tile, as pixel art often is
    * `:live_on` — `:pixels` or `:map`, as above
    * `:shadows` — `false` turns off every light's shadow, the costliest part of a light
    * `:shading` — `0.0` to `1.0`, how much darker a surface is for facing away from a
      light. `0.0` lights every surface in reach alike
    * `:glow` — `0.0` to `1.0`, how much of the lamps' own color is added on top
    * `:bands` — `0` for smooth light, or how many steps the lamps' light is cut into
  """

  alias Cauldron2D.Projection.Light

  @settings [
    ambient: [
      default: {255, 255, 255},
      doc: "one color, or a function from a tile to its color"
    ],
    blend: [default: true, doc: "whether the ambient light fades between tiles"],
    baked: [default: [], doc: "lights that stay where they are"],
    live: [default: [], doc: "lights that move"],
    levels: [default: %{}, doc: "a number per light group, multiplying the group's light"],
    resolution: [default: 4, limits: {1, 32}, doc: "light map samples along a tile's edge"],
    filter: [default: :smooth, doc: "`:smooth` or `:nearest`"],
    live_on: [default: :pixels, doc: "`:pixels` or `:map`"],
    shadows: [default: true, doc: "whether lights cast shadows at all"],
    shading: [default: 0.5, limits: {0.0, 1.0}, doc: "how much facing away from a light darkens"],
    glow: [default: 0.1, limits: {0.0, 1.0}, doc: "how much of the lamps' color is added"],
    bands: [default: 0, limits: {0, 64}, doc: "steps the lamps' light is cut into, 0 for none"]
  ]

  @enforce_keys Keyword.keys(@settings)
  defstruct Keyword.keys(@settings)

  @type ambient :: {byte(), byte(), byte()} | ({integer(), integer()} -> {byte(), byte(), byte()})
  @type t :: %__MODULE__{
          ambient: ambient(),
          blend: boolean(),
          baked: [Light.t()],
          live: [Light.t()],
          levels: %{term() => number()},
          resolution: pos_integer(),
          filter: :smooth | :nearest,
          live_on: :pixels | :map,
          shadows: boolean(),
          shading: float(),
          glow: float(),
          bands: non_neg_integer()
        }

  @doc "Every field a lighting has, each with its default, its limits where it has them and what it means."
  @spec settings() :: keyword(keyword())
  def settings, do: @settings

  @doc """
  A lighting from its fields, a map or a keyword list; lights may be given as anything
  `Cauldron2D.Projection.Light.new/1` takes. Passing a lighting back in returns it as it
  is. Raises `ArgumentError` for a setting out of its range.
  """
  @spec new(t() | keyword() | map()) :: t()
  def new(%__MODULE__{} = lighting), do: lighting

  def new(fields) do
    given = Map.new(fields)
    configured = Map.new(Application.get_env(:cauldron_2d, __MODULE__, []))

    @settings
    |> Map.new(fn {key, spec} ->
      {key, Map.get(given, key, Map.get(configured, key, Keyword.fetch!(spec, :default)))}
    end)
    |> Map.update!(:baked, &Light.list/1)
    |> Map.update!(:live, &Light.list/1)
    |> then(&struct!(__MODULE__, &1))
    |> checked()
  end

  @doc "The level a light's group is read back at."
  @spec level(t(), Light.t()) :: float()
  def level(%__MODULE__{levels: levels}, %Light{group: group}),
    do: Map.get(levels, group, 1.0) / 1

  defp checked(lighting) do
    Enum.each(@settings, fn {key, spec} ->
      within(key, Map.fetch!(lighting, key), spec[:limits])
    end)

    whole(:resolution, lighting.resolution)
    whole(:bands, lighting.bands)
    one_of(:filter, lighting.filter, [:smooth, :nearest])
    one_of(:live_on, lighting.live_on, [:pixels, :map])
    ambient(lighting.ambient)
    lighting
  end

  defp within(_key, _value, nil), do: :ok

  defp within(_key, value, {low, high}) when is_number(value) and value >= low and value <= high,
    do: :ok

  defp within(key, value, {low, high}),
    do: raise(ArgumentError, "#{inspect(key)} must be #{low} to #{high}, got #{inspect(value)}")

  defp whole(_key, value) when is_integer(value), do: :ok

  defp whole(key, value),
    do: raise(ArgumentError, "#{inspect(key)} must be a whole number, got #{inspect(value)}")

  defp one_of(key, value, allowed) do
    if value not in allowed,
      do:
        raise(
          ArgumentError,
          "#{inspect(key)} must be one of #{inspect(allowed)}, got #{inspect(value)}"
        )
  end

  defp ambient({red, green, blue}) when red in 0..255 and green in 0..255 and blue in 0..255,
    do: :ok

  defp ambient(color_at) when is_function(color_at, 1), do: :ok

  defp ambient(other),
    do:
      raise(
        ArgumentError,
        ":ambient must be {red, green, blue} or a function of a tile, got #{inspect(other)}"
      )
end
