defmodule Cauldron.Parlor.CoreTest do
  use ExUnit.Case, async: true

  alias Cauldron.Parlor.{Lobby, QR, Seats}
  alias Cauldron.Parlor.Tabletop.{Deck, Tricks, Zones}
  alias Cauldron.Rng

  defmodule FakeGameA do
    @behaviour Cauldron.Parlor.Game

    @impl true
    def meta, do: %{id: :game_a, name: "Game A", seats: 2..4}

    @impl true
    def world_spec(_opts), do: {FakeWorld, []}

    @impl true
    def drawer_for(_role, _opts), do: :json
  end

  defmodule FakeGameB do
    @behaviour Cauldron.Parlor.Game

    @impl true
    def meta, do: %{id: :game_b, name: "Game B", seats: 4}

    @impl true
    def world_spec(_opts), do: {FakeWorld, []}

    @impl true
    def drawer_for(_role, _opts), do: :json
  end

  describe "Seats" do
    test "claims, resumes by token, disconnects, fills bots, and rejects when full" do
      seats = Seats.new(min_seats: 2, max_seats: 2, pin: "WXYZ")
      assert Seats.valid_pin?(seats, "wxyz")
      refute Seats.valid_pin?(seats, "NOPE")

      {:ok, {:seat, 1}, seats} = Seats.claim_seat(seats, "tok-1", "Alice")
      {:ok, {:seat, 2}, seats} = Seats.claim_seat(seats, "tok-2", "Bob")
      assert {:error, :full} = Seats.claim_seat(seats, "tok-3", "Cara")
      assert Seats.ready?(seats)

      seats = Seats.disconnect(seats, "tok-1")
      assert Enum.at(Seats.roster(seats), 0).status == :away

      {:ok, {:seat, 1}, seats} = Seats.claim_seat(seats, "tok-1", "Alice Returned")
      assert Enum.at(Seats.roster(seats), 0).status == :connected
      assert Enum.at(Seats.roster(seats), 0).name == "Alice Returned"

      solo = Seats.new(min_seats: 3, max_seats: 4) |> Seats.fill_bots()
      assert Seats.ready?(solo)
      assert length(Seats.free_seats(solo)) == 1
      cleared = Seats.clear_bots(solo)
      refute Seats.ready?(cleared)
    end

    test "moves to open seats, tracks contested seat requests, and resolves them at start" do
      seats = Seats.new(min_seats: 2, max_seats: 4, pin: "SEAT")
      {:ok, {:seat, 1}, seats} = Seats.claim_seat(seats, "tok-a", "Alice")
      {:ok, {:seat, 2}, seats} = Seats.claim_seat(seats, "tok-b", "Bob")
      {:ok, :spectator, seats} = Seats.join_spectator(seats, "tok-c", "Cara")

      {:ok, {:seat, 3}, seats} = Seats.move_seat(seats, "tok-b", 3)
      assert Seats.role_for_token(seats, "tok-b") == {:seat, 3}
      assert Enum.at(Seats.roster(seats), 1).status == :open

      assert {:error, :invalid_seat} = Seats.move_seat(seats, "tok-b", 5)

      {:ok, {:seat, 3}, seats} = Seats.move_seat(seats, "tok-b", 1)
      assert Enum.at(Seats.roster(seats), 0).challengers == ["Bob"]

      resolved = Seats.resolve_requests(seats, 42) |> Seats.fill_bots(4)
      assert resolved.requests == %{}

      assert Seats.role_for_token(resolved, "tok-a") in [
               {:seat, 1},
               {:seat, 2},
               {:seat, 3},
               {:seat, 4}
             ]

      assert Seats.role_for_token(resolved, "tok-b") in [
               {:seat, 1},
               {:seat, 2},
               {:seat, 3},
               {:seat, 4}
             ]

      assert Seats.role_for_token(resolved, "tok-a") != Seats.role_for_token(resolved, "tok-b")
      assert Seats.role_for_token(resolved, "tok-c") != nil
      assert Enum.count(Seats.roster(resolved), &(&1.kind == :bot)) == 1
    end
  end

  describe "Lobby" do
    test "skips picker in standalone mode and navigates hub with abstract actions" do
      standalone = Lobby.new([FakeGameA], fill_bots?: true)
      assert standalone.screen == :join_table

      {playing, [{:start_game, FakeGameA, seats}]} = Lobby.handle_action(standalone, :confirm)
      assert playing.screen == :playing
      assert Seats.ready?(seats)

      hub = Lobby.new([FakeGameA, FakeGameB])
      assert hub.screen == :pick_game
      {hub, []} = Lobby.handle_action(hub, :down)
      assert Lobby.selected_game(hub) == FakeGameB

      {hub, [{:game_selected, FakeGameB}]} = Lobby.handle_action(hub, :confirm)
      assert hub.screen == :join_table
      assert hub.seats.min_seats == 4

      {hub, []} = Lobby.handle_action(hub, :right)
      assert hub.fill_bots?
      {hub, [{:start_game, FakeGameB, _}]} = Lobby.handle_action(hub, :confirm)
      {hub, []} = Lobby.handle_action(hub, :menu)
      assert hub.screen == :pause_overlay
      {hub, []} = Lobby.handle_action(hub, :down)
      {hub, []} = Lobby.handle_action(hub, :down)
      {hub, [:stop_game]} = Lobby.handle_action(hub, :confirm)
      assert hub.screen == :pick_game
    end

    test "re-seats connected human players across game switches and clears old bots" do
      hub = Lobby.new([FakeGameA, FakeGameB], fill_bots?: true)
      {hub, [{:game_selected, FakeGameB}]} = Lobby.select_game(hub, 1)

      {:ok, {:seat, 1}, seats} = Seats.claim_seat(hub.seats, "tok-alice", "Alice")
      {:ok, {:seat, 2}, seats} = Seats.claim_seat(seats, "tok-bob", "Bob")
      {:ok, {:seat, 3}, seats} = Seats.claim_seat(seats, "tok-cara", "Cara")
      hub = Lobby.put_seats(hub, seats)

      {playing, [{:start_game, FakeGameB, started_seats}]} = Lobby.handle_action(hub, :confirm)
      assert Enum.count(Seats.roster(started_seats), &(&1.kind == :bot)) == 1

      {picker, [:stop_game]} = Lobby.handle_action(playing, :quit_game)
      assert picker.screen == :pick_game
      assert Enum.all?(Seats.roster(picker.seats), &(&1.kind != :bot))

      {switched, [{:game_selected, FakeGameA}]} = Lobby.select_game(picker, 0)
      assert switched.screen == :join_table
      assert Seats.role_for_token(switched.seats, "tok-alice") == {:seat, 1}
      assert Seats.role_for_token(switched.seats, "tok-bob") == {:seat, 2}
      assert Seats.role_for_token(switched.seats, "tok-cara") == {:seat, 3}

      shrunk = Seats.reseat(switched.seats, 2, 2)
      assert Seats.role_for_token(shrunk, "tok-alice") == {:seat, 1}
      assert Seats.role_for_token(shrunk, "tok-bob") == {:seat, 2}
      assert Seats.role_for_token(shrunk, "tok-cara") == :spectator

      expanded = Seats.reseat(shrunk, 4, 4)
      assert Seats.role_for_token(expanded, "tok-cara") == {:seat, 3}
    end
  end

  describe "QR" do
    test "encodes LAN URLs across versions into valid matrices, SVGs, and Pictures" do
      {:ok, v1} = QR.encode("http://10.0.0.2")
      assert v1.version == 1
      assert v1.size == 21
      assert Enum.at(Enum.at(v1.modules, 0), 0) == true
      assert Enum.at(Enum.at(v1.modules, 13), 8) == true

      {:ok, v2} = QR.encode("http://192.168.1.42:4320/j/WXYZ")
      assert v2.version == 2
      assert v2.size == 25

      svg = QR.to_svg(v2)
      assert String.starts_with?(svg, "<svg ")
      assert String.contains?(svg, "<rect ")

      picture = QR.to_picture(v2)
      assert picture.width == 29
      assert picture.height == 29

      assert {:error, :empty} = QR.encode("")
      assert {:error, :too_long} = QR.encode(String.duplicate("x", 100))
    end
  end

  describe "Tabletop helpers" do
    test "constructs accurate decks and deterministic shuffles" do
      assert length(Deck.standard()) == 52
      assert length(Deck.standard(jokers: 2)) == 54
      assert length(Deck.french_tarot()) == 78
      assert length(Deck.hanafuda()) == 48
      assert length(Deck.mahjong()) == 136
      assert length(Deck.letter_tiles()) == 100

      {a, _} = Deck.shuffle(Deck.hanafuda(), Rng.new(42))
      {b, _} = Deck.shuffle(Deck.hanafuda(), Rng.new(42))
      assert a == b
      refute a == Deck.hanafuda()
    end

    test "Zones redacts hidden and other-player hands automatically" do
      zones =
        Zones.new()
        |> Zones.put(:deck, :hidden, [:c1, :c2, :c3])
        |> Zones.put(:table, :public, [:t1])
        |> Zones.put({:hand, 1}, {:owner, {:seat, 1}}, [:a1, :a2])
        |> Zones.put({:hand, 2}, {:owner, {:seat, 2}}, [:b1])

      table_proj = Zones.project(zones, :table, :table)
      assert table_proj[:table].visible == true
      assert table_proj[:deck] == %{visible: false, count: 3}
      assert table_proj[{:hand, 1}] == %{visible: false, count: 2}

      seat1_proj = Zones.project(zones, :seat, {:seat, 1})
      assert seat1_proj[{:hand, 1}].items == [:a1, :a2]
      assert seat1_proj[{:hand, 2}] == %{visible: false, count: 1}
    end

    test "Tricks enforces follow-suit, French Tarot overtrump, and Excuse exemption" do
      trick = [
        {1, %{suit: :hearts, rank: 10}},
        {2, %{suit: :trump, rank: 5}}
      ]

      hand = [
        %{suit: :spades, rank: :king},
        %{suit: :trump, rank: 3},
        %{suit: :trump, rank: 9},
        %{suit: :excuse, rank: 0}
      ]

      legal =
        Tricks.legal_plays(hand, trick,
          trump: :trump,
          must_trump?: true,
          must_overtrump?: true,
          exempt_suits: [:excuse]
        )

      assert %{suit: :trump, rank: 9} in legal
      assert %{suit: :excuse, rank: 0} in legal
      refute %{suit: :trump, rank: 3} in legal
      refute %{suit: :spades, rank: :king} in legal

      assert {2, %{suit: :trump, rank: 5}} ==
               Tricks.winner(trick ++ [{3, %{suit: :excuse, rank: 0}}],
                 trump: :trump,
                 exempt_suits: [:excuse]
               )
    end
  end
end
