defmodule Town.ClientTest do
  use ExUnit.Case, async: false

  alias Cauldron.Audio.Sink
  alias Cauldron.World
  alias Cauldron2D.Drafter.Test, as: DT
  alias Drafter.Test.HeadlessDriver

  test "the town comes up in the world and can be walked and looked at from every projection" do
    dir = Path.join(System.tmp_dir!(), "town_client_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    previous = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", Path.join(dir, "config"))

    ctx =
      DT.start(
        %{
          game: Town.Client,
          username: "alice",
          sink: Sink.silent(),
          settings: %{display: :octant, pointer: true}
        },
        size: {120, 40}
      )

    on_exit(fn ->
      DT.stop(ctx)
      File.rm_rf!(dir)

      if previous,
        do: System.put_env("XDG_CONFIG_HOME", previous),
        else: System.delete_env("XDG_CONFIG_HOME")
    end)

    assert DT.get_state(ctx).screen == :play
    world = DT.get_state(ctx).local_world
    :ok = World.pause(world)
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "alice"
    assert DT.get_state(ctx).look.projection == :iso
    assert DT.screen_text(ctx) =~ "isometric"

    HeadlessDriver.inject_event({:key_release_support, true})
    HeadlessDriver.inject_event({:key_down, :w, []})
    DT.sync(ctx)
    DT.step(ctx, world, 10)
    assert DT.get_state(ctx).view.me.mover.y < 21.5
    HeadlessDriver.inject_event({:key_up, :w, []})
    DT.sync(ctx)

    DT.send_key(ctx, :e)
    DT.sync(ctx)
    assert DT.get_state(ctx).look.facing == 1

    for projection <- [:first_person, :iso] do
      DT.send_key(ctx, :tab)
      assert DT.get_state(ctx).look.projection == projection
    end

    DT.send_key(ctx, :t)
    DT.sync(ctx)
    assert DT.get_state(ctx).settings.display == :auto

    DT.send_key(ctx, :escape)
    DT.sync(ctx)
    assert DT.get_state(ctx).screen == :play
  end
end
