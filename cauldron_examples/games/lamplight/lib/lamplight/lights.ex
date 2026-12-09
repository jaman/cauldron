defmodule Lamplight.Lights do
  @moduledoc """
  The square's light, put together as a `Cauldron2D.Projection.Lighting` by a player's
  `Lamplight.Settings`: a night-blue ambient light, darker in the walled yard and violet
  over the moss; warm lamps high on their posts, baked, with a cold one in the yard; and
  the lights that move, a lantern for each player and a torch for each knight.
  """

  alias Cauldron2D.Projection.{Light, Lighting}
  alias Lamplight.{Legend, Settings}

  @doc "The lighting the settings ask for, or `nil` with lighting off."
  @spec lighting(Settings.t(), [Light.t()]) :: Lighting.t() | nil
  def lighting(%Settings{lit: false}, _moving), do: nil

  def lighting(%Settings{} = settings, moving) do
    Lighting.new(
      ambient: ambient(settings.ambient),
      blend: settings.ambient == :regions,
      baked: lamps(),
      live: moving,
      levels: %{lamps: settings.lamps},
      resolution: settings.resolution,
      filter: settings.filter,
      live_on: settings.live_on,
      shadows: settings.shadows,
      shading: settings.shading,
      bands: settings.bands
    )
  end

  @doc "The lamps on their posts."
  @spec lamps() :: [Light.t()]
  def lamps do
    for {x, y} = tile <- Legend.lamps() do
      Light.new(
        at: {x + 0.5, y + 0.5},
        height: 2.4,
        color: lamp_color(Legend.region(tile)),
        reach: 6.5,
        group: :lamps
      )
    end
  end

  defp lamp_color(:yard), do: {150, 196, 255}
  defp lamp_color(_region), do: {255, 184, 108}

  @doc "The lantern a player carries."
  @spec lantern({number(), number()}) :: Light.t()
  def lantern(at), do: Light.new(at: at, height: 0.9, color: {255, 216, 156}, reach: 4.0)

  @doc "The torch a knight carries."
  @spec torch({number(), number()}) :: Light.t()
  def torch(at),
    do: Light.new(at: at, height: 1.2, color: {255, 128, 60}, reach: 3.5, falloff: :sharp)

  defp ambient(:world), do: {44, 52, 96}
  defp ambient(_by_region), do: &region_color/1

  @doc "The ambient light of the part of the square a tile is in."
  @spec region_color({integer(), integer()}) :: {byte(), byte(), byte()}
  def region_color(tile) do
    case Legend.region(tile) do
      :yard -> {14, 18, 26}
      :moss -> {64, 44, 96}
      :open -> {44, 52, 96}
    end
  end
end
