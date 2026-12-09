defmodule Cauldron.Project.Fonts do
  @moduledoc """
  The fonts a project's screens draw text in when its art gives none: `:small`,
  `Linocut.Font`'s three-by-five pixel glyphs, and `:large`, the same at twice the size,
  put in the project's atlas as `Cauldron2D.Atlas.put_font/3` takes them.
  """

  @chars Enum.map_join(32..126, &<<&1>>)

  @doc "`atlas` with the `:small` and `:large` fonts."
  @spec put(Cauldron2D.Atlas.t()) :: Cauldron2D.Atlas.t()
  def put(atlas) do
    atlas
    |> Cauldron2D.Atlas.put_font(:small, font(1))
    |> Cauldron2D.Atlas.put_font(:large, font(2))
  end

  defp font(scale) do
    sheet = Linocut.Font.render(@chars <> " ", :white, scale: scale)

    Cauldron2D.Font.from_sheet(sheet, {4 * scale, 5 * scale}, @chars,
      space: 3 * scale,
      spacing: scale,
      upcase: true
    )
  end
end
