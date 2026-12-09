defmodule Cauldron.RuntimeModesTest do
  use ExUnit.Case, async: true

  alias Cauldron.{Decisions, Game, Player, Queue, Test, Turns, World}
  alias Cauldron.World.Events

  defmodule SecretCardGame do
    @behaviour Cauldron.Game

    @impl true
    def init(_opts) do
      %{
        players: %{},
        hands: %{},
        table: [],
        decisions: Decisions.new(),
        turns: Turns.new([]),
        seq: 0
      }
    end

    @impl true
    def join(state, id, props) do
      players = Map.put(state.players, id, props)
      seats = state.turns.seats ++ [id]
      {:ok, %{state | players: players, turns: Turns.new(seats)}}
    end

    @impl true
    def leave(state, id) do
      %{
        state
        | players: Map.delete(state.players, id),
          turns: Turns.remove_seat(state.turns, id)
      }
    end

    @impl true
    def handle_event(state, {:external, {:deal, deals}}) do
      seq = state.seq + 1
      hands = Map.merge(state.hands, deals)
      active = Turns.current(state.turns)

      decisions =
        Decisions.ask(state.decisions, active, :play_card,
          options: Map.get(hands, active, []),
          since: seq
        )

      events =
        [{:public, :dealt}] ++
          Enum.map(deals, fn {id, cards} -> {:private, id, {:dealt_hand, cards}} end)

      {%{state | hands: hands, decisions: decisions, seq: seq}, events}
    end

    def handle_event(state, {:decide, id, answer}) do
      case Decisions.answer(state.decisions, id, answer) do
        {:ok, card, decisions} ->
          hand = List.delete(Map.get(state.hands, id, []), card)
          hands = Map.put(state.hands, id, hand)
          turns = Turns.advance(state.turns)
          next = Turns.current(turns)
          seq = state.seq + 1

          decisions =
            Decisions.ask(decisions, next, :play_card,
              options: Map.get(hands, next, []),
              since: seq
            )

          next_state = %{
            state
            | hands: hands,
              table: state.table ++ [{id, card}],
              decisions: decisions,
              turns: turns,
              seq: seq
          }

          {next_state, [{:public, {:played, id, card}}, {:private, id, {:remaining, hand}}]}

        {:error, reason} ->
          {state, [{:private, id, {:rejected, reason}}]}
      end
    end

    def handle_event(state, _event), do: state

    @impl true
    def view(state, :table) do
      %{
        role: :table,
        table: state.table,
        turn: Turns.current(state.turns),
        hand_counts: Map.new(state.hands, fn {id, cards} -> {id, length(cards)} end)
      }
    end

    def view(state, id) do
      %{
        role: :seat,
        hand: Map.get(state.hands, id, []),
        table: state.table,
        decision: Decisions.for_player(state.decisions, id)
      }
    end
  end

  defmodule InvalidGame do
    def init(_opts), do: %{}
  end

  describe "Cauldron.Decisions" do
    test "asks, validates options, rejects stale and invalid answers" do
      decisions =
        Decisions.new()
        |> Decisions.ask(:alice, :play, options: [:a, :b], since: 5)

      assert Decisions.open?(decisions, :alice)
      assert Decisions.any_open?(decisions)
      assert Decisions.open_players(decisions) == [:alice]

      assert {:error, :no_decision} = Decisions.answer(decisions, :bob, :a)
      assert {:error, :stale} = Decisions.answer(decisions, :alice, %{since: 4, value: :a})
      assert {:error, :invalid} = Decisions.answer(decisions, :alice, :c)
      assert {:ok, :b, decisions} = Decisions.answer(decisions, :alice, %{since: 5, value: :b})
      refute Decisions.open?(decisions, :alice)
      refute Decisions.any_open?(decisions)
    end
  end

  describe "Cauldron.Queue" do
    test "supports fifo, lifo, and priority resolution with tie-breaking" do
      fifo = Queue.new(:fifo) |> Queue.push(:first) |> Queue.push(:second)
      assert {[:first, :second], empty} = Queue.drain(fifo)
      assert Queue.empty?(empty)

      lifo = Queue.new(:lifo) |> Queue.push(:first) |> Queue.push(:second)
      assert {:ok, :second, lifo} = Queue.pop(lifo)
      assert {:ok, :first, lifo} = Queue.pop(lifo)
      assert :empty = Queue.pop(lifo)

      priority =
        Queue.new(:priority)
        |> Queue.push({:chi, :south}, 10)
        |> Queue.push({:pon, :west}, 20)
        |> Queue.push({:ron, :north}, 30)
        |> Queue.push({:ron, :east}, 30)

      assert {[{:ron, :north}, {:ron, :east}, {:pon, :west}, {:chi, :south}], _} =
               Queue.drain(priority)
    end
  end

  describe "Cauldron.Turns" do
    test "advances phases, seats, rounds, reversals, and driven mode" do
      turns = Turns.new([:east, :south, :west], phases: [:draw, :discard])
      assert Turns.current(turns) == :east
      assert Turns.phase(turns) == :draw

      turns = Turns.advance_phase(turns)
      assert Turns.current(turns) == :east
      assert Turns.phase(turns) == :discard

      turns = Turns.advance_phase(turns)
      assert Turns.current(turns) == :south
      assert Turns.phase(turns) == :draw

      turns = turns |> Turns.reverse() |> Turns.advance()
      assert Turns.current(turns) == :east
      assert turns.round == 1

      turns = Turns.advance(turns)
      assert Turns.current(turns) == :west
      assert turns.round == 2

      driven = Turns.new([:a, :b], mode: :driven) |> Turns.focus(:b) |> Turns.set_round(4)
      assert Turns.current(driven) == :b
      assert driven.round == 4
      assert Turns.advance(driven) == driven
    end
  end

  describe "clockless World, handle_event/2, and per-recipient events" do
    test "validates game callbacks" do
      assert_raise ArgumentError, fn -> Game.validate!(InvalidGame) end
    end

    test "filters private events per player while trusted subscribers see everything" do
      {:ok, world} = World.start_link(game: SecretCardGame, sources: [:input, :decisions])
      assert World.paused?(world)

      Events.subscribe(world)

      alice_task =
        Task.async(fn ->
          :ok = Player.join(world, :alice, %{role: :seat})
          collect_frames(2)
        end)

      bob_task =
        Task.async(fn ->
          :ok = Player.join(world, :bob, %{role: :seat})
          collect_frames(2)
        end)

      wait_until(fn -> length(World.players(world)) == 2 end)

      :ok = World.external(world, {:deal, %{alice: [:as, :kh], bob: [:qd, :jc]}})
      :ok = Player.decide(world, :alice, :as)

      alice_frames = Task.await(alice_task)
      bob_frames = Task.await(bob_task)

      alice_events = Enum.flat_map(alice_frames, & &1.events)
      bob_events = Enum.flat_map(bob_frames, & &1.events)

      assert {:dealt_hand, [:as, :kh]} in alice_events
      refute Enum.any?(alice_events, &match?({:dealt_hand, [:qd, :jc]}, &1))
      assert {:played, :alice, :as} in alice_events

      assert {:dealt_hand, [:qd, :jc]} in bob_events
      refute Enum.any?(bob_events, &match?({:dealt_hand, [:as, :kh]}, &1))
      assert {:played, :alice, :as} in bob_events

      assert_receive {:cauldron_events, ^world, _seq, trusted_events}
      assert {:private, :alice, {:dealt_hand, [:as, :kh]}} in trusted_events
      assert {:private, :bob, {:dealt_hand, [:qd, :jc]}} in trusted_events
    end

    test "Cauldron.Test drives handle_event/2 games and filters events_for/2" do
      driver = Test.new(SecretCardGame)
      {:ok, driver} = Test.join(driver, :alice, %{role: :seat})
      {:ok, driver} = Test.join(driver, :bob, %{role: :seat})

      driver =
        driver
        |> Test.external({:deal, %{alice: [:as, :kh], bob: [:qd, :jc]}})
        |> Test.decide(:alice, :as)

      assert Test.view(driver, :alice).hand == [:kh]
      assert Test.view(driver, :bob).hand == [:qd, :jc]
      assert {:dealt_hand, [:as, :kh]} in Test.events_for(driver, :alice)
      refute {:dealt_hand, [:qd, :jc]} in Test.events_for(driver, :alice)
      assert {:dealt_hand, [:qd, :jc]} in Test.events_for(driver, :bob)
    end
  end

  defp collect_frames(0), do: []

  defp collect_frames(n) do
    receive do
      {:cauldron_frame, frame} -> [frame | collect_frames(n - 1)]
    after
      1_000 -> []
    end
  end

  defp wait_until(fun, tries \\ 50)
  defp wait_until(_fun, 0), do: :ok

  defp wait_until(fun, tries) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, tries - 1)
    end
  end
end
