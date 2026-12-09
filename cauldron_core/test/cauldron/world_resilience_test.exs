defmodule Cauldron.WorldResilienceTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Cauldron.{Player, World}

  defmodule CrashingDecisionGame do
    @behaviour Cauldron.Game

    @impl Cauldron.Game
    def init(_opts), do: %{count: 0}

    @impl Cauldron.Game
    def join(state, _id, _props), do: {:ok, state}

    @impl Cauldron.Game
    def leave(state, _id), do: state

    @impl Cauldron.Game
    def handle_event(_state, {:decide, _id, :explode}), do: raise("bad player input")

    def handle_event(state, {:decide, _id, :inc}), do: {%{state | count: state.count + 1}, []}
    def handle_event(_state, {:input, _id, :explode}), do: raise("bad input payload")
    def handle_event(state, {:input, _id, :inc}), do: {%{state | count: state.count + 1}, []}
    def handle_event(state, _event), do: state

    @impl Cauldron.Game
    def view(state, _id), do: state
  end

  test "a crashing decision or player input never terminates the authoritative World server" do
    {:ok, world} =
      World.start_link(
        game: CrashingDecisionGame,
        sources: [:input, :decisions],
        tick: :on_input
      )

    :ok = Player.join(world, :p1, %{}, initial_frame: true)
    assert_receive {:cauldron_frame, %{view: %{count: 0}}}

    log =
      capture_log(fn ->
        Player.decide(world, :p1, :explode)
        assert_receive {:cauldron_frame, %{view: %{count: 0}}}

        Player.input(world, :p1, :explode)
        assert_receive {:cauldron_frame, %{view: %{count: 0}}}
      end)

    assert log =~ "Rejected crashing event"
    assert Process.alive?(world)

    Player.decide(world, :p1, :inc)
    assert_receive {:cauldron_frame, %{view: %{count: 1}}}

    Player.input(world, :p1, :inc)
    assert_receive {:cauldron_frame, %{view: %{count: 2}}}
  end
end
