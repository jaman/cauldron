defmodule Lamplight.Settings do
  @moduledoc """
  One player's choice of how the square is drawn, each setting stepped through its choices
  by one key: what `Cauldron2D.Projection.Lighting` trades between how it looks and what
  it costs, and how `Cauldron2D.Projection.Reveal` keeps the player in sight behind walls.

      l  lighting on or off          5  how much facing away darkens
      1  light map samples a tile    6  steps the lamplight is cut into
      2  smooth or nearest samples   7  ambient by region, sharp, or one color
      3  live lights per pixel/map   8  the lamps' level
      4  shadows on or off           r  how you show behind walls
                                     f  whether figures hide you too
  """

  defstruct lit: true,
            resolution: 4,
            filter: :smooth,
            live_on: :pixels,
            shadows: true,
            shading: 0.5,
            bands: 0,
            ambient: :regions,
            lamps: 1.0,
            reveal: :silhouette,
            figures_hide: false

  @type t :: %__MODULE__{}

  @keys [
    lit: :l,
    resolution: :"1",
    filter: :"2",
    live_on: :"3",
    shadows: :"4",
    shading: :"5",
    bands: :"6",
    ambient: :"7",
    lamps: :"8",
    reveal: :r,
    figures_hide: :f
  ]

  @doc "The actions that step a setting."
  @spec actions() :: [atom()]
  def actions, do: Keyword.keys(@keys)

  @doc "The key for each action."
  @spec keys() :: %{atom() => [atom()]}
  def keys, do: Map.new(@keys, fn {action, key} -> {action, [key]} end)

  @doc "The settings with `action`'s setting stepped to its next choice."
  @spec step(t(), atom()) :: t()
  def step(%__MODULE__{} = settings, action) do
    choices = choices(action)
    now = Map.fetch!(settings, action)
    index = Enum.find_index(choices, &(&1 == now)) || 0
    Map.put(settings, action, Enum.at(choices, rem(index + 1, length(choices))))
  end

  defp choices(:lit), do: [true, false]
  defp choices(:resolution), do: [1, 2, 4, 8, 16, 32]
  defp choices(:filter), do: [:smooth, :nearest]
  defp choices(:live_on), do: [:pixels, :map]
  defp choices(:shadows), do: [true, false]
  defp choices(:shading), do: [0.5, 1.0, 0.0]
  defp choices(:bands), do: [0, 4, 8]
  defp choices(:ambient), do: [:regions, :sharp, :world]
  defp choices(:lamps), do: [1.0, 0.5, 0.0]
  defp choices(:reveal), do: [:silhouette, :ghost, :fade, :cutaway, :off]
  defp choices(:figures_hide), do: [false, true]

  @doc "How the player is kept in sight behind walls, as a scene's `:reveal`, or `nil`."
  @spec reveal(t()) :: keyword() | nil
  def reveal(%__MODULE__{reveal: :off}), do: nil

  def reveal(%__MODULE__{} = settings) do
    [
      style: settings.reveal,
      opacity: if(settings.reveal == :fade, do: 0.3, else: 0.55),
      hidden_by: if(settings.figures_hide, do: [:walls, :sprites], else: [:walls])
    ]
  end

  @doc "Each setting as `{key, what it is, its value}`, for the hud."
  @spec described(t()) :: [{String.t(), String.t(), String.t()}]
  def described(%__MODULE__{} = settings) do
    [
      {"l", "lighting", on_off(settings.lit)},
      {"1", "samples a tile", to_string(settings.resolution)},
      {"2", "read", to_string(settings.filter)},
      {"3", "live lights on", to_string(settings.live_on)},
      {"4", "shadows", on_off(settings.shadows)},
      {"5", "shading", to_string(settings.shading)},
      {"6", "bands", if(settings.bands == 0, do: "none", else: to_string(settings.bands))},
      {"7", "ambient", ambient(settings.ambient)},
      {"8", "lamps", "#{round(settings.lamps * 100)}%"},
      {"r", "behind walls", to_string(settings.reveal)},
      {"f", "figures hide you", on_off(settings.figures_hide)}
    ]
  end

  defp on_off(true), do: "on"
  defp on_off(false), do: "off"

  defp ambient(:regions), do: "by region, blended"
  defp ambient(:sharp), do: "by region, sharp"
  defp ambient(:world), do: "one color"
end
