defmodule Cauldron2D.PaperDollTest do
  use ExUnit.Case, async: true

  alias Cauldron.Wardrobe
  alias Cauldron.Wardrobe.Loadout
  alias Cauldron2D.{Atlas, Draw, PaperDoll, Picture, Raster}

  defp solid_pixel(w, h, x, y, color) do
    Raster.new(w, h, background: {0, 0, 0, 0})
    |> Raster.put_pixel(x, y, color)
    |> Raster.finalize()
  end

  defp knight_doll do
    body_f1 =
      Picture.sprite(
        """
        ..SS..
        ..BB..
        ..BB..
        ..BB..
        """,
        S: "#e0b080",
        B: "#556677"
      )

    body_f2 =
      Picture.sprite(
        """
        ..SS..
        ..BB..
        ..BB..
        .B..B.
        """,
        S: "#e0b080",
        B: "#556677"
      )

    body_back =
      Picture.sprite(
        """
        ..HH..
        ..BB..
        ..BB..
        ..BB..
        """,
        H: "#403020",
        B: "#556677"
      )

    cape =
      Picture.sprite(
        """
        ......
        .CCCC.
        .CCCC.
        .CCCC.
        """,
        C: "#c02020"
      )

    sword =
      Picture.sprite(
        """
        W
        W
        H
        """,
        W: "#e0e8ff",
        H: "#b08030"
      )

    PaperDoll.new(:knight,
      size: {6, 4},
      fps: 6,
      poses: [:front, :back, :side, :side_left],
      order: %{
        front: [:back, :body, :main_hand],
        back: [:main_hand, :body, :back],
        side: [:back, :body, :main_hand],
        side_left: [:back, :body, :main_hand]
      },
      sockets: %{
        main_hand: %{
          front: [{4, 2}, {5, 2}],
          back: {1, 2},
          side: {4, 2}
        }
      }
    )
    |> PaperDoll.put_layer(:body, :human_a, %{
      front: [body_f1, body_f2],
      back: body_back,
      side: body_f1
    })
    |> PaperDoll.put_layer(:back, :cloak, %{front: cape, back: cape, side: cape},
      color_zone: :primary,
      tint_amount: 1.0
    )
    |> PaperDoll.put_decoration(:main_hand, :longsword,
      socket: :main_hand,
      anchor: {0, 2},
      poses: %{front: sword, back: sword, side: sword}
    )
  end

  test "respects per-facing z-order, per-frame socket positions, mirroring, and color dyeing" do
    doll = knight_doll()

    wardrobe =
      Wardrobe.new()
      |> Wardrobe.put_body(:human_a)
      |> Wardrobe.put_item(:cloak, slot: :back, kind: :layer, asset: :cloak)
      |> Wardrobe.put_item(:longsword,
        slot: :main_hand,
        kind: :socket,
        socket: :main_hand,
        asset: :longsword
      )

    loadout =
      Loadout.new(:human_a)
      |> Wardrobe.set_color(:primary, {40, 120, 220})

    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :cloak)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :longsword)

    composed = PaperDoll.compose(doll, wardrobe, loadout)
    assert length(composed.frames) == 2

    [front0, front1] = composed.poses.front
    assert Raster.get_pixel(front0, 2, 1) == {85, 102, 119, 255}
    assert Raster.get_pixel(front0, 1, 1) == {40, 120, 220, 255}

    assert Raster.get_pixel(front0, 4, 0) == {224, 232, 255, 255}
    assert Raster.get_pixel(front1, 5, 0) == {224, 232, 255, 255}

    [back0] = composed.poses.back
    assert Raster.get_pixel(back0, 2, 1) == {40, 120, 220, 255}

    [left0] = composed.poses.side_left
    assert Raster.get_pixel(left0, 1, 0) == {224, 232, 255, 255}
  end

  test "installs into Cauldron2D.Atlas with memoization and renders across projections" do
    doll = knight_doll()
    floor = Picture.sprite(String.duplicate("GGGGGGGG\n", 8), G: "#2e6b34")

    atlas =
      Atlas.new(:paper_doll_test, tile: 8)
      |> Atlas.put(:grass, floor, glyph: ". ")

    worn = %{body: :human_a, back: :cloak, main_hand: :longsword}

    {atlas, art_key} =
      PaperDoll.install_worn(atlas, doll, worn, colors: %{primary: {200, 50, 50}})

    {same_atlas, same_key} =
      PaperDoll.install_worn(atlas, doll, worn, colors: %{primary: {200, 50, 50}})

    assert art_key == same_key
    assert same_atlas == atlas

    installed = Atlas.install(atlas)

    for projection <- [:top, :iso, :oblique] do
      view =
        Draw.new(
          atlas: installed,
          focus: {2.0, 2.0},
          cell: fn _pt -> {:grass, [], nil} end,
          movers: [{art_key, {2.0, 2.0}, :south}],
          projection: projection
        )

      picture = Draw.picture(view, {5, 5})
      assert %FrenchCurve.Raster{} = picture
    end
  end

  test "blit alpha-blends semi-transparent pixels over opaque destinations" do
    dst = solid_pixel(2, 2, 0, 0, {100, 0, 0, 255})
    src = solid_pixel(2, 2, 0, 0, {0, 0, 200, 128})
    blended = PaperDoll.blit(dst, src, 0, 0)
    {r, g, b, a} = Raster.get_pixel(blended, 0, 0)

    assert r in 48..52
    assert g == 0
    assert b in 98..102
    assert a == 255
  end
end
