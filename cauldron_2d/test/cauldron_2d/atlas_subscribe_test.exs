defmodule Cauldron2D.AtlasSubscribeTest do
  use ExUnit.Case, async: false

  alias Cauldron2D.Atlas
  alias FrenchCurve.Raster

  @tile 4

  defp atlas(color) do
    Atlas.new(:atlas_subscribe, tile: @tile)
    |> Atlas.put(:floor, Raster.new(@tile, @tile, background: color))
  end

  test "a subscriber hears when the atlas it watches is installed changed" do
    Atlas.install(atlas({1, 1, 1, 255}))
    :ok = Atlas.subscribe(:atlas_subscribe)

    Atlas.install(atlas({1, 1, 1, 255}))
    refute_received {:cauldron_atlas, :atlas_subscribe, :changed}

    Atlas.install(atlas({2, 2, 2, 255}))
    assert_received {:cauldron_atlas, :atlas_subscribe, :changed}

    Atlas.unsubscribe(:atlas_subscribe)
    Atlas.install(atlas({3, 3, 3, 255}))
    refute_received {:cauldron_atlas, :atlas_subscribe, :changed}
  end

  test "a first install is told too, so a watcher started early sees the art arrive" do
    name = :"atlas_subscribe_first_#{System.unique_integer([:positive])}"
    :ok = Atlas.subscribe(name)
    Atlas.install(Atlas.new(name, tile: @tile))
    assert_received {:cauldron_atlas, ^name, :changed}
  end
end
