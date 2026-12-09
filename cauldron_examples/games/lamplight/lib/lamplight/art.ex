defmodule Lamplight.Art do
  @moduledoc """
  The square's pictures, loaded from `priv/art` into the atlas `:lamplight`: floor and wall
  textures of 32 pixels, and knights 32 by 48 in five liveries, the same art as the parade
  example.
  """

  alias Cauldron2D.Atlas

  @name :lamplight
  @tile 32

  @doc "The atlas name."
  @spec name() :: Atlas.name()
  def name, do: @name

  @doc "The liveries a knight's cloak and hair come in; the player wears the first."
  @spec colors() :: [atom()]
  def colors, do: [:crimson, :forest, :royal, :amber, :plum]

  @doc "Load the art and install the atlas, once; returns its name."
  @spec install() :: Atlas.name()
  def install do
    if Atlas.installed?(@name) do
      @name
    else
      dir = Path.join(:code.priv_dir(:lamplight), "art")
      {:ok, atlas} = Atlas.load(@name, dir, tile: @tile, void: {8, 9, 14})
      Atlas.install(atlas)
    end
  end

  @doc "The mover art for a knight in `color`, walking or standing."
  @spec walker(atom(), boolean()) :: atom()
  def walker(color, true), do: :"walker_#{color}_walk"
  def walker(color, false), do: :"walker_#{color}"
end
