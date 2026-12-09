defmodule Cauldron.Project.Tints do
  @moduledoc """
  The named tints a thing may be drawn in (`Cauldron.Rules.Actions.tint/3`), put in every
  project's atlas:

    * `:dim` and `:dark` — half and a quarter as bright
    * `:bright` — half again as bright
    * `:cold` and `:warm` — shifted toward blue and toward orange
    * `:pale` — washed toward white
    * `:red` — reddened, as a thing hurt
  """

  @tints %{
    dim: {0.5, 0.5, 0.5, 0.0},
    dark: {0.25, 0.25, 0.3, 0.0},
    bright: {1.5, 1.5, 1.5, 0.0},
    cold: {0.7, 0.85, 1.25, 0.0},
    warm: {1.25, 1.0, 0.7, 0.0},
    pale: {0.6, 0.6, 0.6, 0.4},
    red: {1.4, 0.55, 0.5, 0.0}
  }

  @doc "The names of the tints."
  @spec names() :: [atom()]
  def names, do: @tints |> Map.keys() |> Enum.sort()

  @doc "`atlas` with every tint registered."
  @spec put(Cauldron2D.Atlas.t()) :: Cauldron2D.Atlas.t()
  def put(atlas) do
    Enum.reduce(@tints, atlas, fn {name, {r, g, b, white}}, atlas ->
      Cauldron2D.Atlas.tint(atlas, name, fn {red, green, blue, alpha} ->
        {channel(red, r, white), channel(green, g, white), channel(blue, b, white), alpha}
      end)
    end)
  end

  defp channel(value, scale, white),
    do: min(255, round(value * scale * (1 - white) + 255 * white))
end
