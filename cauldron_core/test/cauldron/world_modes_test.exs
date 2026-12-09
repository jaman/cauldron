defmodule Cauldron.WorldModesTest do
  use ExUnit.Case, async: true

  alias Cauldron.{Player, World}
  alias Cauldron.TestGames.Race

  defp received_frames do
    receive do
      {:cauldron_frame, frame} -> [frame | received_frames()]
    after
      0 -> []
    end
  end

  test "a player asking for fewer frames gets every nth step's view, with every step's events" do
    {:ok, world} = World.start_link(game: Race, hz: 60, tick: :on_input)
    :ok = Player.join(world, :alice, %{}, frames: 20)

    for _step <- 1..13, do: Player.input(world, :alice, %{held: MapSet.new(), aim: nil})
    assert World.stats(world).steps == 13

    frames = received_frames()
    assert Enum.map(frames, & &1.tick) == [1, 4, 7, 10, 13]
    assert Enum.map(frames, & &1.events) == [[{:beep, 0}], [], [], [], [{:beep, 10}]]
  end

  test "a world stepping on input runs one step for each input" do
    {:ok, world} = World.start_link(game: Race, hz: 10, tick: :on_input)
    :ok = Player.join(world, :alice, %{speed: 10.0})
    assert World.stats(world).steps == 0
    assert received_frames() == []

    Player.input(world, :alice, %{held: MapSet.new([:forward]), aim: nil})
    assert World.stats(world).steps == 1
    assert [%{tick: 1, view: %{me: me}}] = received_frames()
    assert_in_delta me, 1.0, 0.001

    Player.input(world, :alice, %{held: MapSet.new(), aim: nil})
    assert World.stats(world).steps == 2
    assert [%{tick: 2}] = received_frames()
  end

  test "a paused world sends no frames when its clock ticks, and moves again when resumed" do
    {:ok, world} = World.start_link(game: Race, hz: 100)
    :ok = Player.join(world, :alice, %{})

    :ok = World.pause(world)
    assert World.paused?(world)
    received_frames()
    steps = World.stats(world).steps

    send(world, :tick)
    assert World.stats(world).steps == steps
    assert received_frames() == []

    :ok = World.resume(world)
    refute World.paused?(world)
    assert_receive {:cauldron_frame, %{tick: tick}}, 1_000
    assert tick > steps
  end

  test "input sent while paused is applied on resume" do
    {:ok, world} = World.start_link(game: Race, hz: 100)
    :ok = Player.join(world, :alice, %{speed: 5.0})
    :ok = World.pause(world)

    Player.input(world, :alice, %{held: MapSet.new([:forward]), aim: nil})
    send(world, :tick)
    assert World.snapshot(world).players.alice.x == 0.0
    received_frames()

    :ok = World.resume(world)
    assert_receive {:cauldron_frame, %{view: %{me: x}}}, 1_000
    assert x > 0.0
  end

  test "a world can start from a state instead of the game's init" do
    {:ok, world} =
      World.start_link(
        game: Race,
        hz: 100,
        state: %{players: %{}, events: [], seed: 99, ticks: 40}
      )

    assert World.snapshot(world).seed == 99
    assert World.snapshot(world).ticks >= 40
  end
end
