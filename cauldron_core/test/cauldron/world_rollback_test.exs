defmodule Cauldron.WorldRollbackTest do
  use ExUnit.Case, async: true

  alias Cauldron.TestGames.Race
  alias Cauldron.World

  @forward %{held: MapSet.new([:forward]), aim: nil}
  @released %{held: MapSet.new(), aim: nil}

  test "two worlds playing with rollback, input always arriving late, end at the same state with both players' input" do
    {:ok, host} = World.start_link(game: Race, hz: 100)
    {:ok, other} = World.start_link(game: Race, follow: host, rollback: [delay: 0])
    watch([host, other])

    :ok = World.join(host, :on_host, %{})
    :ok = World.join(other, :on_other, %{speed: 2.0})
    seated(other)

    World.input(host, :on_host, @forward)
    World.input(other, :on_other, @forward)
    host_forward = stamped(other, :on_host, @forward)
    other_forward = stamped(host, :on_other, @forward)

    passed(host, other_forward)
    World.input(other, :on_other, @released)
    other_released = stamped(host, :on_other, @released)

    last = max(host_forward, other_released)
    assert checked(host, last) == checked(other, last)

    host_world = :sys.get_state(host)
    assert host_world.state.players.on_other.x > 0.0
    assert host_world.state.players.on_host.x > 0.0
    assert host_world.rollback.rollbacks + :sys.get_state(other).rollback.rollbacks > 0
  end

  test "two worlds playing with rollback over a link end at the same state" do
    {:ok, host} = World.start_link(game: Race, hz: 100)
    {:ok, listener} = Cauldron.Link.listen(host)
    {:ok, link} = Cauldron.Link.connect({127, 0, 0, 1}, Cauldron.Link.port(listener))
    {:ok, other} = World.start_link(game: Race, follow: link, rollback: true)
    watch([host, other])

    :ok = World.join(host, :on_host, %{})
    :ok = World.join(other, :on_other, %{speed: 2.0})
    seated(other)

    World.input(host, :on_host, @forward)
    World.input(other, :on_other, @forward)
    last = max(stamped(other, :on_host, @forward), stamped(host, :on_other, @forward))

    assert checked(host, last) == checked(other, last)
    assert :sys.get_state(host).state.players.on_other.x > 0.0
  end

  defp watch(worlds), do: Enum.each(worlds, &:erlang.trace(&1, true, [:receive, :send]))

  defp seated(world) do
    assert_receive {:trace, ^world, :send, {:cauldron_frame, _frame}, _player}, 5_000
  end

  defp stamped(world, id, input) do
    receive do
      {:trace, ^world, :receive, {:cauldron_rollback, _peer, actions, _through, _frame}} ->
        case for {at, {:input, ^id, ^input}} <- actions, do: at do
          [at | _] -> at
          [] -> stamped(world, id, input)
        end
    after
      5_000 -> flunk("#{inspect(id)}'s input never reached #{inspect(world)}")
    end
  end

  defp passed(world, frame) do
    receive do
      {:trace, ^world, :receive, {:cauldron_rollback, _peer, _actions, _through, at}}
      when at > frame ->
        :ok
    after
      5_000 -> flunk("the peer of #{inspect(world)} never ran past frame #{frame}")
    end
  end

  defp checked(world, frame) do
    receive do
      {:trace, ^world, :send, {:cauldron_rollback_check, ^world, at, sum}, _peer}
      when at > frame ->
        {at, sum}
    after
      5_000 -> flunk("#{inspect(world)} sent no checksum for a frame after #{frame}")
    end
  end
end
