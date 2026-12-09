defmodule Cauldron2D.Easel.DrafterTest do
  use ExUnit.Case, async: false

  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.Easel
  alias Cauldron2D.Easel.Drafter, as: Editor

  setup do
    id = System.unique_integer([:positive])
    dir = Path.join(System.tmp_dir!(), "easel_drafter_#{id}")
    atlas = :"easel_drafter_#{id}"
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "gem.pic"), "G #00ff00\nB #0000ff\n\n....\n....\n....\n....\n")

    ctx =
      DT.start(%{dir: dir, tile: 4, atlas: atlas}, app: Editor, size: {80, 24})

    on_exit(fn ->
      DT.stop(ctx)
      File.rm_rf!(dir)
    end)

    {:ok, ctx: ctx, dir: dir, atlas: atlas}
  end

  test "the arts are listed and one opens for editing", %{ctx: ctx} do
    assert DT.screen_text(ctx) =~ "gem"
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "frame 1/1"
    assert DT.screen_text(ctx) =~ "brush: press or drag to paint"
    assert DT.get_state(ctx).key == "G"
  end

  test "a click on the canvas paints the pixel under it with the color in hand; keys pick tools, colors, frames; s saves and w installs",
       %{ctx: ctx, dir: dir, atlas: atlas} do
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "frame 1/1"
    state = DT.get_state(ctx)
    assert state.zoom == 4

    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 4, y: 1})
    DT.send_mouse(ctx, %{type: :mouse_up, button: :left, x: 4, y: 1})

    assert Easel.key_at(DT.get_state(ctx).easel, {1, 0}, 0) == "G"

    DT.send_key(ctx, :"2")
    assert DT.get_state(ctx).key == "B"
    DT.send_key(ctx, :f)
    assert DT.get_state(ctx).tool == :fill
    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 0, y: 3})
    DT.send_mouse(ctx, %{type: :mouse_up, button: :left, x: 0, y: 3})

    assert Easel.key_at(DT.get_state(ctx).easel, {3, 3}, 0) == "B"

    assert Easel.key_at(DT.get_state(ctx).easel, {1, 0}, 0) == "G"

    DT.send_key(ctx, :u)
    assert Easel.key_at(DT.get_state(ctx).easel, {3, 3}, 0) == "."
    DT.send_key(ctx, :U)
    assert Easel.key_at(DT.get_state(ctx).easel, {3, 3}, 0) == "B"

    DT.send_key(ctx, :a)
    assert DT.screen_text(ctx) =~ "frame 2/2"
    DT.send_key(ctx, :",")
    assert DT.screen_text(ctx) =~ "frame 1/2"

    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "saved gem.pic"
    assert File.read!(Path.join(dir, "gem.pic")) =~ "---"

    Cauldron2D.Atlas.subscribe(atlas)
    DT.send_key(ctx, :w)

    assert DT.screen_text(ctx) =~ "installed as #{inspect(atlas)}"

    assert_received {:cauldron_atlas, ^atlas, :changed}

    assert length(Cauldron2D.Atlas.entry(Cauldron2D.Atlas.fetch(atlas), :gem).frames) == 2

    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "2 frames"
  end

  test "? shows the keys on any screen; the picker adds a chosen color under the next free key; the eyedropper takes one from the picture",
       %{ctx: ctx} do
    DT.send_key(ctx, :"?")
    assert DT.screen_text(ctx) =~ "Tools       b brush"
    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "gem"

    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "frame 1/1"
    assert DT.screen_text(ctx) =~ "brush: press or drag to paint"

    DT.send_key(ctx, :c)
    assert DT.screen_text(ctx) =~ "New color"
    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 6, y: 2})
    DT.send_mouse(ctx, %{type: :mouse_up, button: :left, x: 6, y: 2})
    assert DT.get_state(ctx).picker.cursor == {3, 0}
    chosen = DT.get_state(ctx).picker.color
    DT.send_key(ctx, :enter)
    assert DT.get_state(ctx).picker == nil
    state = DT.get_state(ctx)
    assert state.key == "A"
    {r, g, b} = chosen
    assert Easel.color(state.easel, "A") == {r, g, b, 255}

    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 0, y: 1})
    DT.send_mouse(ctx, %{type: :mouse_up, button: :left, x: 0, y: 1})

    assert Easel.key_at(DT.get_state(ctx).easel, {0, 0}, 0) == "A"

    DT.send_key(ctx, :"1")
    assert DT.get_state(ctx).key == "G"
    DT.send_click(ctx, :tool_eyedropper)
    assert DT.get_state(ctx).tool == :eyedropper
    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 0, y: 1})
    DT.send_mouse(ctx, %{type: :mouse_up, button: :left, x: 0, y: 1})
    assert DT.get_state(ctx).key == "A"
    assert DT.get_state(ctx).tool == :brush
  end

  test "a new art is named at the prompt and starts at the tile size; a color is added at the prompt",
       %{ctx: ctx} do
    DT.send_key(ctx, :n)
    assert DT.screen_text(ctx) =~ "name:"
    for char <- String.graphemes("orb"), do: DT.send_char(ctx, char)
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "orb  ·  4×4"
    assert DT.screen_text(ctx) =~ "none yet"

    DT.send_key(ctx, :"#")
    assert DT.screen_text(ctx) =~ "key #rrggbb:"
    for char <- String.graphemes("O #ff8800"), do: DT.send_char(ctx, char)
    DT.send_key(ctx, :enter)
    assert DT.get_state(ctx).key == "O"
    assert Easel.color(DT.get_state(ctx).easel, "O") == {255, 136, 0, 255}
  end
end

defmodule Cauldron2D.Easel.DrafterActualSizeTest do
  use ExUnit.Case, async: false

  alias Cauldron2D.Atlas
  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.Easel.Drafter, as: Editor

  setup do
    dir = Path.join(System.tmp_dir!(), "easel_actual_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "gem.pic"), "G #00ff00\n\nGG..\n....\n....\n....\n")
    File.write!(Path.join(dir, "atlas.txt"), "gem\t<>\t#00ff00\t8\n")
    ctx = DT.start(%{dir: dir, tile: 4, art: :gem}, app: Editor, size: {80, 24})

    on_exit(fn ->
      DT.stop(ctx)
      File.rm_rf!(dir)
    end)

    {:ok, ctx: ctx}
  end

  test "the picture is installed as an atlas of its own and drawn at actual size beside the canvas; m tiles it",
       %{ctx: ctx} do
    assert DT.screen_text(ctx) =~ "actual size"
    state = DT.get_state(ctx)
    assert Atlas.installed?(state.actual.name)
    assert Atlas.entry(Atlas.fetch(state.actual.name), :art).glyph == "<>"
    assert DT.screen_text(ctx) =~ "<>"
    refute state.tiled
    DT.send_key(ctx, :m)
    assert DT.get_state(ctx).tiled
  end

  test "a change to the picture reaches the atlas", %{ctx: ctx} do
    assert DT.screen_text(ctx) =~ "actual size"
    before = DT.get_state(ctx).actual.fingerprint
    DT.send_key(ctx, :h)
    actual_synced(ctx)
    assert DT.get_state(ctx).actual.fingerprint != before
    raster = hd(Atlas.entry(Atlas.fetch(DT.get_state(ctx).actual.name), :art).frames).raster
    assert FrenchCurve.Raster.get_pixel(raster, 3, 0) == {0, 255, 0, 255}
  end

  defp actual_synced(%{app_pid: app} = ctx) do
    :erlang.trace(app, true, [:receive])
    assert_receive {:trace, ^app, :receive, {:timer, :actual}}, 1_000
    :erlang.trace(app, false, [:receive])
    DT.sync(ctx)
  end
end

defmodule Cauldron2D.Easel.DrafterDeriveTest do
  use ExUnit.Case, async: false

  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.Easel.Drafter, as: Editor

  setup do
    dir = Path.join(System.tmp_dir!(), "easel_derive_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "gem.pic"), "G #00ff00\n\nG...\n....\n....\n....\n")
    ctx = DT.start(%{dir: dir, tile: 4}, app: Editor, size: {100, 24})

    on_exit(fn ->
      DT.stop(ctx)
      File.rm_rf!(dir)
    end)

    {:ok, ctx: ctx, dir: dir}
  end

  defp type(ctx, text),
    do: Enum.each(String.graphemes(text), &DT.send_key(ctx, String.to_atom(&1)))

  test "D derives an art from the one chosen, listed with its line; y clones one as a picture", %{
    ctx: ctx,
    dir: dir
  } do
    DT.send_key(ctx, :D)
    assert DT.screen_text(ctx) =~ "name = from gem"
    type(ctx, "ruby = from gem; color G #ff0000; flip h")
    DT.send_key(ctx, :enter)

    assert DT.screen_text(ctx) =~ "ruby  ·  1 frame  ·  from gem; color G #ff0000; flip h"

    assert File.read!(Path.join(dir, "atlas.txt")) =~
             "ruby\t\t\t\tfrom gem; color G #ff0000; flip h"

    DT.send_key(ctx, :down)
    DT.send_key(ctx, :y)
    assert DT.screen_text(ctx) =~ "clone ruby as"
    type(ctx, "garnet")
    DT.send_key(ctx, :enter)

    assert DT.screen_text(ctx) =~ "garnet  ·  1 frame  ·  garnet.pic"

    assert File.read!(Path.join(dir, "garnet.pic")) =~ "...G"
  end

  test "a derived art opens for looking and refuses a save", %{ctx: ctx} do
    DT.send_key(ctx, :D)
    assert DT.screen_text(ctx) =~ "name = from gem"
    type(ctx, "twin")
    DT.send_key(ctx, :enter)

    assert DT.screen_text(ctx) =~ "twin  ·  1 frame  ·  from gem"

    DT.send_key(ctx, :down)
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "twin  ·  4×4"
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "twin is derived"
  end
end
