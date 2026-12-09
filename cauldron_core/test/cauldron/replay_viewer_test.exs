defmodule Cauldron.Replay.ViewerTest do
  use ExUnit.Case, async: true

  alias Cauldron.{Player, Replay, World}
  alias Cauldron.TestGames.Race

  test "stepping a replay sends the recorded player's frames and ends in the recorded state" do
    {:ok, world} =
      World.start_link(
        game: Race,
        hz: 100,
        record: true,
        game_opts: [seed: 4],
        sources: [:input, :decisions]
      )

    :ok = Player.join(world, :alice, %{speed: 3.0})
    Player.input(world, :alice, %{held: MapSet.new([:forward]), aim: nil})
    :ok = World.step(world, 12)
    replay = World.replay(world)
    final = World.snapshot(world)
    GenServer.stop(world)
    received_frames()

    {:ok, viewer} =
      Replay.Viewer.start_link(
        replay: replay,
        game: Race,
        game_opts: [seed: 4],
        hz: 100,
        as: :alice,
        paused?: true
      )

    for _step <- 0..replay.steps, do: :ok = Replay.Viewer.step(viewer)

    frames = received_frames()
    assert Enum.map(frames, & &1.tick) == Enum.to_list(1..replay.steps)
    assert Enum.all?(frames, &match?(%{view: %{me: _}}, &1))
    assert_received {:cauldron_replay, ^viewer, :done, state}
    assert state.players.alice.x == final.players.alice.x
    assert state.ticks == final.ticks
  end

  test "a paused viewer ignores its clock, moves one tick per step, and plays on when resumed" do
    replay = Replay.new() |> Replay.record(0, {:join, :alice, %{}}) |> Replay.stepped(5)

    {:ok, viewer} =
      Replay.Viewer.start_link(
        replay: replay,
        game: Race,
        hz: 100,
        speed: 10,
        as: :alice,
        paused?: true
      )

    send(viewer, :tick)
    :ok = Replay.Viewer.step(viewer)
    assert [%{tick: 1}] = received_frames()

    :ok = Replay.Viewer.resume(viewer)
    assert_receive {:cauldron_replay, ^viewer, :done, _state}, 1_000
    assert Enum.map(received_frames(), & &1.tick) == [2, 3, 4, 5]
  end

  defp received_frames do
    receive do
      {:cauldron_frame, frame} -> [frame | received_frames()]
    after
      0 -> []
    end
  end
end
