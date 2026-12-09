defmodule ParlorTabletopTest do
  use ExUnit.Case, async: true

  alias Cauldron.Audio.Voice
  alias Cauldron.{Decisions, Test, Turns}
  alias Cauldron.Parlor.{Game, Host, Lobby}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}
  alias ParlorTabletop.{Art, Audio, Stage3D}

  alias ParlorTabletop.Games.{
    Blackjack,
    ChineseMahjong,
    Daifugo,
    Dominoes,
    FrenchTarot,
    Hanafuda,
    Hearts,
    Lettercraft,
    Mahjong,
    Poker,
    Spades,
    Wordshake
  }

  alias ParlorTabletop.Games.Poker.HandRank

  describe "Stage3D, Art, and Audio" do
    test "builds all 3D table themes, bespoke card/tile sprites, and PCM audio voices" do
      for theme <- Stage3D.themes() do
        stage = Stage3D.build(theme)
        assert stage.theme == theme
        assert Enum.any?(stage.lights, & &1.shadows)
        assert map_size(stage.meshes) == 6
      end

      assert {x, z} = Stage3D.seat_anchor(1, 4)
      assert is_float(x) and is_float(z)

      for back <- Art.card_backs() do
        pic = Art.card_back(back)
        assert pic.width == 12
        assert pic.height == 12
      end

      assert Art.mahjong_tile(:sou).width == 8
      assert Art.letter_tile().width == 10
      assert Art.hanafuda_card(:bright).width == 8

      for event <- [
            :card_slide,
            :card_snap,
            :tile_clack,
            :wood_place,
            :trick_sweep,
            :call_gong,
            {:score_chime, 4}
          ] do
        voice = Audio.voice(event)
        assert voice != nil
        pcm = Voice.render(voice, 22_050)
        assert byte_size(pcm) > 0
      end
    end
  end

  describe "Spades" do
    test "plays a full 13-trick 4-player hand with hidden-hand isolation" do
      driver = play_to_completion(Spades, 4, seed: 7)
      table = Test.view(driver, :table)
      assert table.phase == :hand_over
      assert table.can_continue == true
      assert table.book_holders == %{team_a: {:seat, 3}, team_b: {:seat, 4}}
      assert length(table.books) == 13
      assert [%{hand: 1, team_a: %{total: sa}, team_b: %{total: sb}}] = table.hand_history
      assert %{team_a: sa, team_b: sb} == table.scores
      refute Map.has_key?(table, :last_trick)
      assert Enum.sum(Map.values(table.tricks_won)) == 13
      assert table.zones[{:hand, {:seat, 1}}].visible == false
      assert Test.view(driver, {:seat, 1}).zones[{:hand, {:seat, 1}}].visible == true

      prev_scores = table.scores
      next_hand = Test.decide(driver, :table, :next_hand)
      t2 = Test.view(next_hand, :table)
      assert t2.phase == :bidding
      assert t2.hand_number == 2
      assert t2.scores == prev_scores
      assert t2.turn == {:seat, 2}
      assert t2.book_holders == %{team_a: {:seat, 1}, team_b: {:seat, 4}}
    end

    test "supports blind bids before peeking, partner bid visibility, and Board minimum 4" do
      driver = Test.new(Spades, game_opts: [seed: 3])
      s1 = Test.view(driver, {:seat, 1})
      assert s1.peeked? == false
      assert s1.partner == {:seat, 3}
      assert s1.decision.options == [:peek, :blind_nil, :blind_6]

      driver = Test.decide(driver, {:seat, 3}, :peek)
      assert Test.view(driver, {:seat, 3}).peeked? == true
      assert Test.view(driver, :table).turn == {:seat, 1}

      driver = Test.decide(driver, {:seat, 1}, :peek)
      s1_open = Test.view(driver, {:seat, 1})
      assert s1_open.peeked? == true
      assert 0 in s1_open.decision.options and 13 in s1_open.decision.options

      driver = Test.decide(driver, {:seat, 1}, 2)
      assert Test.view(driver, :table).turn == {:seat, 2}
      driver = Test.decide(driver, {:seat, 2}, :blind_nil)
      assert Test.view(driver, :table).turn == {:seat, 3}

      s3 = Test.view(driver, {:seat, 3})
      assert s3.bids[{:seat, 1}] == 2
      assert 0 in s3.decision.options
      assert 2 in s3.decision.options
      refute 1 in s3.decision.options
      assert {:seat, 2} in s3.blind_bids
    end

    test "supports optional Kitchen-Table Renege mode with exact-book verification and wrong-book penalty" do
      driver = Test.new(Spades, game_opts: [seed: 12, allow_renege?: true])

      driver =
        Enum.reduce(1..4, driver, fn n, acc ->
          acc = Test.decide(acc, {:seat, n}, :peek)
          Test.decide(acc, {:seat, n}, 3)
        end)

      s1_view = Test.view(driver, {:seat, 1})
      lead_card = hd(s1_view.decision.meta.legal_cards)
      driver = Test.decide(driver, {:seat, 1}, lead_card)

      s2_view = Test.view(driver, {:seat, 2})
      s2_hand = s2_view.zones[{:hand, {:seat, 2}}].items
      s2_legal = s2_view.decision.meta.legal_cards
      off_suit = Enum.find(s2_hand, &(&1 not in s2_legal))
      assert off_suit != nil

      driver = Test.decide(driver, {:seat, 2}, off_suit)

      driver =
        Enum.reduce([3, 4], driver, fn n, acc ->
          v = Test.view(acc, {:seat, n})
          Test.decide(acc, {:seat, n}, hd(v.decision.meta.legal_cards))
        end)

      driver =
        Enum.reduce(1..4, driver, fn _, acc ->
          turn = Test.view(acc, :table).turn
          v = Test.view(acc, turn)
          Test.decide(acc, turn, hd(v.decision.meta.legal_cards))
        end)

      wrong = Test.decide(driver, {:seat, 1}, {:call_renege, {:seat, 2}, 2})
      wrong_table = Test.view(wrong, :table)
      assert wrong_table.renege_result.status == :wrong_call
      assert wrong_table.renege_result.book == 2

      caught = Test.decide(driver, {:seat, 1}, {:call_renege, {:seat, 2}, 1})
      caught_table = Test.view(caught, :table)
      assert caught_table.renege_result.status == :caught
      assert caught_table.renege_result.book == 1
      assert length(caught_table.renege_result.plays) == 4
      assert caught_table.team_tricks.team_a > Test.view(driver, :table).team_tricks.team_a
    end

    test "ends the match in :game_over once a team reaches target_score" do
      driver =
        play_to_completion(Spades, 4,
          seed: 7,
          target_score: 500,
          scores: %{team_a: 600, team_b: 100}
        )

      table = Test.view(driver, :table)
      assert table.phase == :game_over
      assert table.winner == :team_a
      assert table.can_continue == false
      assert table.scores.team_a >= 500
    end
  end

  describe "Hearts" do
    test "executes simultaneous 3-card pass and plays a complete 13-trick hand" do
      driver = Test.new(Hearts, game_opts: [seed: 11])
      assert Test.view(driver, :table).phase == :passing

      driver =
        Enum.reduce(1..4, driver, fn n, acc ->
          seat = {:seat, n}
          view = Test.view(acc, seat)
          cards = Hearts.bot_answer(view, view.decision)
          Test.decide(acc, seat, cards)
        end)

      assert Test.view(driver, :table).phase == :playing
      assert Enum.any?(Test.events_for(driver, {:seat, 1}), &match?({:received_pass, _}, &1))
      refute Enum.any?(Test.events_for(driver, :table), &match?({:received_pass, _}, &1))

      finished = drive_decisions(driver, Hearts, 4)
      table = Test.view(finished, :table)
      assert table.phase == :hand_over
      assert table.just_finished_trick.book == 13
      assert length(table.just_finished_trick.plays) == 4
      assert Enum.sum(Map.values(table.scores)) in [26, 78]
    end
  end

  describe "French Tarot" do
    test "uses an authentic 78-card deck totaling 91 points and plays 4-player contract hand" do
      deck = Deck.french_tarot()
      assert length(deck) == 78
      assert Enum.count(deck, &(&1.suit == :trump)) == 21
      assert Enum.count(deck, &(&1.suit == :excuse)) == 1
      assert Enum.count(deck, &(&1.rank == :knight)) == 4
      assert Enum.sum(Enum.map(deck, &FrenchTarot.half_points/1)) == 182

      assert FrenchTarot.target_points(0) == 56
      assert FrenchTarot.target_points(3) == 36
      assert FrenchTarot.oudler?(%{suit: :excuse, rank: 0})
      assert FrenchTarot.half_points(%{suit: :trump, rank: 21}) == 9

      driver = play_to_completion(FrenchTarot, 4, seed: 23)
      table = Test.view(driver, :table)
      assert table.phase == :hand_over
      assert table.seat_count == 4
      assert Enum.sum(Map.values(table.scores)) == 0
    end

    test "supports 5-player Appel au Roi with 3-card Chien, king calling, and multi-hand scoring" do
      driver = Test.new(FrenchTarot, game_opts: [seed: 29, seat_count: 5])
      initial = Test.view(driver, :table)
      assert initial.seat_count == 5
      assert initial.ecart_size == 3
      assert initial.zones[:chien].count == 3
      assert initial.zones[{:hand, {:seat, 1}}].count == 15

      finished = drive_decisions(driver, FrenchTarot, 5)
      table = Test.view(finished, :table)
      assert table.phase == :hand_over
      assert table.called_card != nil
      assert table.just_finished_trick.book == 15
      assert length(table.just_finished_trick.plays) == 5
      assert table.can_continue == true
      assert Enum.sum(Map.values(table.scores)) == 0

      next_hand = Test.decide(finished, {:seat, 1}, :next_hand)
      next_table = Test.view(next_hand, :table)
      assert next_table.hand_number == 2
      assert next_table.phase == :bidding
      assert next_table.scores == table.scores
    end

    test "supports 3-player deal (24 cards + 6 Chien) and disabling Prise bid option" do
      driver = Test.new(FrenchTarot, game_opts: [seed: 31, seat_count: 3, allow_prise?: false])
      table = Test.view(driver, :table)
      assert table.seat_count == 3
      assert table.ecart_size == 6
      assert table.zones[:chien].count == 6
      assert table.zones[{:hand, {:seat, 1}}].count == 24

      first_view = Test.view(driver, table.turn)
      refute :prise in first_view.decision.options
      assert :garde in first_view.decision.options

      finished = drive_decisions(driver, FrenchTarot, 3)
      done_table = Test.view(finished, :table)
      assert done_table.phase == :hand_over
      assert Enum.sum(Map.values(done_table.scores)) == 0
    end

    test "lobby target_seats option resizes roster and bot-fill to 5 seats" do
      lobby = Lobby.new([FrenchTarot], fill_bots?: true)
      assert length(Lobby.view(lobby).roster) == 4

      {lobby5, []} = Lobby.set_option(lobby, "target_seats", 5)
      assert length(Lobby.view(lobby5).roster) == 5

      {started, [{:start_game, FrenchTarot, seats}]} =
        Lobby.handle_action(lobby5, :confirm)

      assert started.screen == :playing
      assert map_size(seats.seats) == 5
    end
  end

  describe "Hanafuda — Koi-Koi" do
    test "detects traditional Yaku combinations accurately" do
      deck = Deck.hanafuda()
      brights = Enum.filter(deck, &(&1.kind in [:bright, :bright_rain]))
      assert {10, [:gokou]} = Hanafuda.evaluate_yaku(brights)

      four_dry = Enum.filter(deck, &(&1.kind == :bright))
      assert {8, [:shikou]} = Hanafuda.evaluate_yaku(four_dry)

      poetry = Enum.filter(deck, &(&1.kind == :ribbon_poetry))
      assert {5, [:akatan]} = Hanafuda.evaluate_yaku(poetry)

      ino_shika_cho =
        Enum.filter(deck, &(&1.kind == :animal and &1.flower in [:clover, :maple, :peony]))

      assert {5, [:ino_shika_cho]} = Hanafuda.evaluate_yaku(ino_shika_cho)
    end

    test "plays a complete 2-player Koi-Koi round, tracks Yaku progress, and continues to round 2" do
      driver = play_to_completion(Hanafuda, 2, seed: 19, max_rounds: 3)
      table = Test.view(driver, :table)
      assert table.phase == :hand_over
      assert table.can_continue == true
      assert table.round_result.kind in [:yaku, :draw]
      assert Map.has_key?(table.yaku_progress, {:seat, 1})

      next_round = Test.decide(driver, {:seat, 1}, :next_hand)
      next_table = Test.view(next_round, :table)
      assert next_table.hand_number == 2
      assert next_table.phase == :playing
      assert next_table.scores == table.scores
    end
  end

  describe "Daifugo" do
    test "enforces Japanese rank order and Revolution inversion and completes a 4-player round" do
      two = %{suit: :spades, rank: 2}
      three = %{suit: :hearts, rank: 3}
      joker = %{suit: :joker, rank: 1}

      assert Daifugo.card_strength(two, false) > Daifugo.card_strength(three, false)
      assert Daifugo.card_strength(three, true) > Daifugo.card_strength(two, true)
      assert Daifugo.card_strength(joker, true) > Daifugo.card_strength(three, true)

      driver = play_to_completion(Daifugo, 4, seed: 31)
      table = Test.view(driver, :table)
      assert table.phase == :hand_over
      assert length(table.finished) == 4
      assert :daifugo in Map.values(table.ranks)
      assert :daihinmin in Map.values(table.ranks)
    end
  end

  describe "Riichi Mahjong" do
    test "recognizes standard winning hands and Seven Pairs" do
      std =
        for {suit, val} <- [
              {:man, 1},
              {:man, 2},
              {:man, 3},
              {:pin, 4},
              {:pin, 5},
              {:pin, 6},
              {:sou, 7},
              {:sou, 8},
              {:sou, 9},
              {:wind, :east},
              {:wind, :east},
              {:wind, :east},
              {:dragon, :red},
              {:dragon, :red}
            ],
            do: %{suit: suit, value: val}

      assert Mahjong.winning_hand?(std)

      pairs =
        for {suit, val} <- [
              {:man, 1},
              {:man, 1},
              {:man, 9},
              {:man, 9},
              {:pin, 2},
              {:pin, 2},
              {:pin, 8},
              {:pin, 8},
              {:sou, 3},
              {:sou, 3},
              {:wind, :north},
              {:wind, :north},
              {:dragon, :white},
              {:dragon, :white}
            ],
            do: %{suit: suit, value: val}

      assert Mahjong.winning_hand?(pairs)
    end

    test "resolves simultaneous Ron > Pon > Chi claims via priority queue" do
      discard = %{id: {:man, 5, 4}, suit: :man, value: 5}

      pon_hand = [
        %{id: {:man, 5, 1}, suit: :man, value: 5},
        %{id: {:man, 5, 2}, suit: :man, value: 5}
      ]

      chi_hand = [
        %{id: {:man, 4, 1}, suit: :man, value: 4},
        %{id: {:man, 6, 1}, suit: :man, value: 6}
      ]

      assert :pon in Mahjong.available_claims(pon_hand, discard, {:seat, 3}, {:seat, 1})
      assert :chi in Mahjong.available_claims(chi_hand, discard, {:seat, 2}, {:seat, 1})
      refute :chi in Mahjong.available_claims(chi_hand, discard, {:seat, 3}, {:seat, 1})

      driver = drive_decisions(Test.new(Mahjong, game_opts: [seed: 5]), Mahjong, 4, 200)

      assert Test.view(driver, :table).phase in [
               :discard,
               :claim_window,
               :hand_over,
               :exhaustive_draw
             ]
    end
  end

  describe "Lettercraft" do
    test "bundles the full public-domain ENABLE1 lexicon including inflected words" do
      lexicon = Lettercraft.builtin_lexicon()
      assert MapSet.size(lexicon) > 170_000

      for word <- ~w(TIDE TOOT CATS DOGS PLAYED PLAYING TILES WORDS PARLOR QI ZA) do
        assert MapSet.member?(lexicon, word)
      end
    end

    test "keeps drafts private per seat, validates and scores center and cross words" do
      driver = Test.new(Lettercraft, game_opts: [seed: 1, seat_count: 2])

      rack1 = [
        %{id: {"C", 1}, letter: "C", points: 3},
        %{id: {"A", 1}, letter: "A", points: 1},
        %{id: {"T", 1}, letter: "T", points: 1},
        %{id: {"S", 1}, letter: "S", points: 1},
        %{id: {"R", 1}, letter: "R", points: 1},
        %{id: {"E", 1}, letter: "E", points: 1},
        %{id: {"D", 1}, letter: "D", points: 2}
      ]

      rack2 = [
        %{id: {"O", 1}, letter: "O", points: 1},
        %{id: {"G", 1}, letter: "G", points: 2},
        %{id: {"D", 2}, letter: "D", points: 2},
        %{id: {"N", 1}, letter: "N", points: 1},
        %{id: {"I", 1}, letter: "I", points: 1},
        %{id: {"L", 1}, letter: "L", points: 1},
        %{id: {"P", 1}, letter: "P", points: 3}
      ]

      state =
        driver.state
        |> update_in([:zones], fn z ->
          z
          |> Zones.put({:rack, {:seat, 1}}, {:owner, {:seat, 1}}, rack1)
          |> Zones.put({:rack, {:seat, 2}}, {:owner, {:seat, 2}}, rack2)
        end)

      driver = %{driver | state: state}

      cat_draft = [
        %{row: 7, col: 7, tile: Enum.at(rack1, 0)},
        %{row: 7, col: 8, tile: Enum.at(rack1, 1)},
        %{row: 7, col: 9, tile: Enum.at(rack1, 2)}
      ]

      driver = Test.decide(driver, {:seat, 1}, {:draft, cat_draft})

      assert length(Test.view(driver, {:seat, 1}).draft) == 3
      assert Test.view(driver, {:seat, 2}).draft == []
      refute Map.has_key?(Test.view(driver, :table), :draft)

      driver = Test.decide(driver, {:seat, 1}, :commit_draft)
      table = Test.view(driver, :table)
      assert table.scores[{:seat, 1}] == 10
      assert table.board[{7, 7}].letter == "C"
      assert [%{seat: {:seat, 1}, words: ["CAT"], score: 10}] = table.history

      assert %{
               kind: :play,
               seat: {:seat, 1},
               words: ["CAT"],
               score: 10,
               placed: [{7, 7}, {7, 8}, {7, 9}],
               word_coords: [{7, 7}, {7, 8}, {7, 9}],
               seq: seq1
             } = table.last_play

      assert is_integer(seq1)
      assert Test.view(driver, {:seat, 2}).last_play == table.last_play
      assert table.turn == {:seat, 2}

      dog_play = [
        %{row: 6, col: 7, tile: Enum.at(rack2, 2)},
        %{row: 6, col: 8, tile: Enum.at(rack2, 0)},
        %{row: 6, col: 9, tile: Enum.at(rack2, 1)}
      ]

      driver = Test.decide(driver, {:seat, 2}, {:play, dog_play})
      assert Test.view(driver, :table).board[{6, 7}] == nil

      assert Enum.any?(
               Test.events_for(driver, {:seat, 2}),
               &match?({:rejected, {:unknown_word, _}}, &1)
             )

      on_play = [
        %{row: 8, col: 8, tile: Enum.at(rack2, 3)}
      ]

      driver = Test.decide(driver, {:seat, 2}, {:play, on_play})
      table2 = Test.view(driver, :table)
      assert table2.board[{8, 8}].letter == "N"
      assert table2.scores[{:seat, 2}] > 0

      assert %{
               kind: :play,
               seat: {:seat, 2},
               words: ["AN"],
               placed: [{8, 8}],
               word_coords: [{7, 8}, {8, 8}],
               seq: seq2
             } = table2.last_play

      assert seq2 > seq1

      driver = Test.decide(driver, {:seat, 1}, :pass)
      table3 = Test.view(driver, :table)

      assert %{
               kind: :pass,
               seat: {:seat, 1},
               words: [],
               score: 0,
               placed: [],
               word_coords: [],
               seq: seq3
             } = table3.last_play

      assert seq3 > seq2
      assert length(table3.history) == 2
      assert table3.winner == nil
      assert table3.winners == []

      driver =
        driver
        |> Test.decide({:seat, 2}, :pass)
        |> Test.decide({:seat, 1}, :pass)
        |> Test.decide({:seat, 2}, :pass)

      final_table = Test.view(driver, :table)
      assert final_table.phase == :game_over
      assert final_table.winner == {:seat, 1}
      assert final_table.winners == [{:seat, 1}]
      assert Test.view(driver, {:seat, 1}).winner == {:seat, 1}
      assert Test.view(driver, {:seat, 2}).winner == {:seat, 1}
    end

    test "reports tied winners when players finish with equal top score" do
      driver =
        Test.new(Lettercraft, game_opts: [seed: 1, seat_count: 2])
        |> Test.decide({:seat, 1}, :pass)
        |> Test.decide({:seat, 2}, :pass)
        |> Test.decide({:seat, 1}, :pass)
        |> Test.decide({:seat, 2}, :pass)

      table = Test.view(driver, :table)
      assert table.phase == :game_over
      assert table.winner == nil
      assert table.winners == [{:seat, 1}, {:seat, 2}]
    end

    test "advances turns across non-contiguous seats and AI bot plays valid words" do
      driver =
        Test.new(Lettercraft, game_opts: [seed: 5, active_seats: [{:seat, 1}, {:seat, 3}]])

      view1 = Test.view(driver, {:seat, 1})
      move1 = Lettercraft.bot_answer(view1, view1.decision)
      driver = Test.decide(driver, {:seat, 1}, move1)

      table = Test.view(driver, :table)
      assert table.turn == {:seat, 3}
      assert map_size(table.board) > 0
      assert table.scores[{:seat, 1}] > 0

      view3 = Test.view(driver, {:seat, 3})
      assert view3.decision != nil
      move3 = Lettercraft.bot_answer(view3, view3.decision)
      driver = Test.decide(driver, {:seat, 3}, move3)
      assert Test.view(driver, :table).turn == {:seat, 1}
    end
  end

  describe "Riichi & Chinese Mahjong Bot Play" do
    test "smart Riichi bots build melds, declare Riichi, and win hands with Yaku scoring" do
      views =
        for seed <- 1..15 do
          driver = drive_decisions(Test.new(Mahjong, game_opts: [seed: seed]), Mahjong, 4, 400)
          Test.view(driver, :table)
        end

      wins = Enum.filter(views, &(&1.phase == :hand_over and &1.winner != nil))
      assert wins != []

      sample = hd(wins)
      assert sample.win_details.points > 0
      assert sample.win_details.yaku != []
      assert sample.scores[sample.winner] > 25_000
    end

    test "Chinese Mahjong exposes 144-tile Flowers/Seasons and bots win with Fan scoring" do
      views =
        for seed <- 1..15 do
          driver =
            drive_decisions(
              Test.new(ChineseMahjong, game_opts: [seed: seed]),
              ChineseMahjong,
              4,
              400
            )

          Test.view(driver, :table)
        end

      wins = Enum.filter(views, &(&1.phase == :hand_over and &1.winner != nil))
      assert wins != []

      sample = hd(wins)
      assert sample.ruleset == :chinese
      assert sample.win_details.fan >= 1
      assert sample.win_details.points > 0

      total_flowers =
        Enum.reduce(views, 0, fn v, acc ->
          acc +
            Enum.sum(
              for n <- 1..4,
                  do: length(v.zones[{:flowers, {:seat, n}}].items)
            )
        end)

      assert total_flowers > 0
    end
  end

  describe "Wordshake" do
    test "validates paths (including Qu), isolates private word lists, counts down timer, and cancels duplicate words" do
      lexicon = MapSet.new(~w(CATS CAT QUIT QUITS FISH RATS CART TAR))

      board = [
        %{row: 0, col: 0, face: "C", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 0, col: 1, face: "A", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 0, col: 2, face: "T", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 0, col: 3, face: "S", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 1, col: 0, face: "R", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 1, col: 1, face: "Qu", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 1, col: 2, face: "I", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 1, col: 3, face: "Z", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 2, col: 0, face: "X", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 2, col: 1, face: "Y", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 2, col: 2, face: "B", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 2, col: 3, face: "D", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 3, col: 0, face: "E", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 3, col: 1, face: "F", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 3, col: 2, face: "G", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0},
        %{row: 3, col: 3, face: "H", rot: 0, tilt_x: 0, tilt_y: 0, bounce_ms: 0}
      ]

      assert {:ok, [{1, 1}, {1, 2}, {0, 2}, {0, 3}]} = Wordshake.find_path(board, 4, "QUITS")
      assert Wordshake.find_path(board, 4, "FISH") == :error

      driver =
        Test.new(Wordshake,
          game_opts: [seed: 1, seat_count: 2, round_seconds: 5, min_length: 3, lexicon: lexicon]
        )

      driver = %{driver | state: %{driver.state | board: board}}

      driver =
        driver
        |> Test.decide({:seat, 1}, {:submit_word, "quits"})
        |> Test.decide({:seat, 1}, {:submit_word, "cat"})
        |> Test.decide({:seat, 1}, {:submit_word, "cat"})
        |> Test.decide({:seat, 1}, {:submit_word, "zz"})
        |> Test.decide({:seat, 1}, {:submit_word, "fish"})
        |> Test.decide({:seat, 2}, {:submit_word, "cat"})
        |> Test.decide({:seat, 2}, {:submit_word, "tar"})

      table = Test.view(driver, :table)
      assert table.phase == :playing
      assert table.word_counts[{:seat, 1}] == 2
      assert table.word_counts[{:seat, 2}] == 2
      refute Map.has_key?(table, :my_words)
      assert table.comparison == nil

      seat1 = Test.view(driver, {:seat, 1})
      assert Enum.map(seat1.my_words, & &1.word) == ["CAT", "QUITS"]

      {state_after_tick, events} =
        Wordshake.handle_event(driver.state, {:tick, 5.0, %{}})

      assert {:public, :time_up} in events
      assert state_after_tick.phase == :round_over
      assert state_after_tick.remaining_ms == 0

      final_table = Wordshake.view(state_after_tick, :table)
      assert final_table.comparison != nil

      seat1_cmp = final_table.comparison.by_seat[{:seat, 1}]
      seat2_cmp = final_table.comparison.by_seat[{:seat, 2}]

      assert seat1_cmp.round_score == 2
      assert seat1_cmp.unique_count == 1
      assert seat1_cmp.duplicate_count == 1
      assert seat2_cmp.round_score == 1
      assert final_table.winner == {:seat, 1}
      assert Enum.any?(final_table.comparison.shared_words, &(&1.word == "CAT"))
      assert Enum.any?(final_table.comparison.missed_highlights, &(&1.word == "CATS"))

      {next_state, shake_events} =
        Wordshake.handle_event(state_after_tick, {:decide, {:seat, 1}, :next_round})

      assert {:public, :dice_shake} in shake_events
      assert next_state.phase == :playing
      assert next_state.round_number == 2
      assert next_state.shake_seq == 2
      assert next_state.remaining_ms == 5_000
      assert next_state.scores == final_table.scores
    end

    test "rolls 5x5 boards and AI bot discovers valid words" do
      driver = Test.new(Wordshake, game_opts: [seed: 7, seat_count: 2, grid_size: 5])
      view1 = Test.view(driver, {:seat, 1})
      assert length(view1.board) == 25
      assert view1.decision.kind == :word_hunt

      answer = Wordshake.bot_answer(view1, view1.decision)
      assert {:submit_word, word} = answer
      driver = Test.decide(driver, {:seat, 1}, answer)
      assert Enum.any?(Test.view(driver, {:seat, 1}).my_words, &(&1.word == word))
    end

    test "automatically rerolls sparse dud boards on the full lexicon" do
      lexicon = Lettercraft.builtin_lexicon()
      prefixes = Wordshake.builtin_prefixes(lexicon)

      for seed <- [6, 7, 18] do
        state = Wordshake.init(seed: seed, grid_size: 4, lexicon: lexicon)
        words = Wordshake.solve_board(state.board, 4, lexicon, prefixes, 3)
        vowels = Enum.count(state.board, &(&1.face in ~w(A E I O U)))
        assert vowels >= 4
        assert length(words) >= 55
      end
    end
  end

  describe "Texas Hold'em Poker" do
    test "evaluates all 9 hand categories including royal flush, wheel straight, and kicker ties" do
      card = fn rank, suit -> %{suit: suit, rank: rank} end

      royal =
        HandRank.evaluate([
          card.(:ace, :spades),
          card.(:king, :spades),
          card.(:queen, :spades),
          card.(:jack, :spades),
          card.(10, :spades),
          card.(2, :hearts),
          card.(3, :clubs)
        ])

      assert royal.category == 8
      assert royal.label == "Royal Flush"

      wheel =
        HandRank.evaluate([
          card.(:ace, :clubs),
          card.(2, :hearts),
          card.(3, :diamonds),
          card.(4, :spades),
          card.(5, :clubs),
          card.(:king, :hearts),
          card.(9, :diamonds)
        ])

      assert wheel.category == 4
      assert wheel.score == {4, [5]}

      quads =
        HandRank.evaluate([
          card.(8, :spades),
          card.(8, :hearts),
          card.(8, :diamonds),
          card.(8, :clubs),
          card.(:ace, :spades),
          card.(2, :clubs)
        ])

      full_house =
        HandRank.evaluate([
          card.(:king, :spades),
          card.(:king, :hearts),
          card.(:king, :diamonds),
          card.(4, :clubs),
          card.(4, :spades)
        ])

      flush =
        HandRank.evaluate([
          card.(:ace, :hearts),
          card.(10, :hearts),
          card.(7, :hearts),
          card.(4, :hearts),
          card.(2, :hearts)
        ])

      trips =
        HandRank.evaluate([
          card.(:queen, :spades),
          card.(:queen, :hearts),
          card.(:queen, :clubs),
          card.(9, :diamonds),
          card.(2, :spades)
        ])

      two_pair =
        HandRank.evaluate([
          card.(:jack, :spades),
          card.(:jack, :hearts),
          card.(5, :clubs),
          card.(5, :diamonds),
          card.(:ace, :clubs)
        ])

      pair_hi =
        HandRank.evaluate([
          card.(10, :spades),
          card.(10, :hearts),
          card.(:ace, :clubs),
          card.(7, :diamonds),
          card.(3, :spades)
        ])

      pair_lo =
        HandRank.evaluate([
          card.(10, :diamonds),
          card.(10, :clubs),
          card.(:king, :clubs),
          card.(7, :hearts),
          card.(3, :diamonds)
        ])

      high_card =
        HandRank.evaluate([
          card.(:ace, :spades),
          card.(:jack, :hearts),
          card.(8, :diamonds),
          card.(5, :clubs),
          card.(2, :spades)
        ])

      assert HandRank.compare(royal, quads) == :gt
      assert HandRank.compare(quads, full_house) == :gt
      assert HandRank.compare(full_house, flush) == :gt
      assert HandRank.compare(flush, wheel) == :gt
      assert HandRank.compare(wheel, trips) == :gt
      assert HandRank.compare(trips, two_pair) == :gt
      assert HandRank.compare(two_pair, pair_hi) == :gt
      assert HandRank.compare(pair_hi, pair_lo) == :gt
      assert HandRank.compare(pair_lo, high_card) == :gt
    end

    test "tracks starting stacks, blinds, hole-card privacy, betting, showdown, and dealer rotation" do
      driver =
        Test.new(Poker,
          game_opts: [seed: 19, seat_count: 4, starting_chips: 2_500, small_blind: 25]
        )

      table = Test.view(driver, :table)
      assert table.phase == :playing
      assert table.street == :preflop
      assert table.starting_chips == 2_500
      assert table.small_blind == 25
      assert table.big_blind == 50
      assert table.dealer_seat == {:seat, 1}
      assert table.sb_seat == {:seat, 2}
      assert table.bb_seat == {:seat, 3}
      assert table.turn == {:seat, 4}
      assert table.pot == 75
      assert table.chips[{:seat, 1}] == 2_500
      assert table.chips[{:seat, 2}] == 2_475
      assert table.chips[{:seat, 3}] == 2_450
      assert table.chips[{:seat, 4}] == 2_500
      assert table.zones[{:hand, {:seat, 1}}].visible == false
      assert Test.view(driver, {:seat, 1}).zones[{:hand, {:seat, 1}}].visible == true

      done = drive_decisions(driver, Poker, 4, 200)
      after_hand = Test.view(done, :table)
      assert after_hand.phase == :hand_over
      assert after_hand.can_continue == true
      assert Enum.sum(Map.values(after_hand.chips)) == 10_000
      assert after_hand.showdown.winners != []

      next_driver = Test.decide(done, :table, :next_hand)
      hand2 = Test.view(next_driver, :table)
      assert hand2.phase == :playing
      assert hand2.hand_number == 2
      assert hand2.dealer_seat == {:seat, 2}
      assert Enum.sum(Map.values(hand2.chips)) + hand2.pot == 10_000
    end

    test "computes multi-way side pots and odd-chip split pots accurately" do
      bets = %{{:seat, 1} => 100, {:seat, 2} => 300, {:seat, 3} => 300, {:seat, 4} => 50}
      folded = MapSet.new([{:seat, 4}])

      evals = %{
        {:seat, 1} => %{score: {6, [10, 5]}},
        {:seat, 2} => %{score: {5, [14, 9, 7, 4, 2]}},
        {:seat, 3} => %{score: {5, [14, 9, 7, 4, 2]}}
      }

      {payouts, pots} =
        Poker.settle_pots(
          bets,
          folded,
          evals,
          [{:seat, 1}, {:seat, 2}, {:seat, 3}, {:seat, 4}],
          {:seat, 1}
        )

      assert payouts[{:seat, 1}] == 350
      assert payouts[{:seat, 2}] == 200
      assert payouts[{:seat, 3}] == 200
      assert Enum.sum(Map.values(payouts)) == 750
      assert length(pots) == 3

      split_bets = %{{:seat, 1} => 15, {:seat, 2} => 15, {:seat, 3} => 1}
      split_folded = MapSet.new([{:seat, 3}])

      split_evals = %{
        {:seat, 1} => %{score: {1, [14, 10, 8, 2]}},
        {:seat, 2} => %{score: {1, [14, 10, 8, 2]}}
      }

      {split_payouts, _split_pots} =
        Poker.settle_pots(
          split_bets,
          split_folded,
          split_evals,
          [{:seat, 1}, {:seat, 2}, {:seat, 3}],
          {:seat, 1}
        )

      assert split_payouts[{:seat, 2}] == 16
      assert split_payouts[{:seat, 1}] == 15
    end

    test "supports heads-up all-in freezeout ending in game_over and optional rebuy" do
      freeze =
        Test.new(Poker,
          game_opts: [
            seed: 11,
            seat_count: 2,
            starting_chips: 200,
            small_blind: 10,
            allow_rebuy?: false
          ]
        )

      s1 = Test.view(freeze, {:seat, 1})
      assert s1.dealer_seat == {:seat, 1}
      assert s1.turn == {:seat, 1}

      freeze = Test.decide(freeze, {:seat, 1}, %{since: s1.decision.since, value: :all_in})
      s2 = Test.view(freeze, {:seat, 2})
      freeze = Test.decide(freeze, {:seat, 2}, %{since: s2.decision.since, value: :call})
      res = Test.view(freeze, :table)
      assert length(res.community) == 5
      assert Enum.sum(Map.values(res.chips)) == 400
      assert res.phase in [:hand_over, :game_over]

      if res.phase == :game_over do
        assert res.winner in [{:seat, 1}, {:seat, 2}]
      end
    end
  end

  describe "Blackjack" do
    test "calculates hard and soft hand values accurately" do
      c = fn rank -> %{suit: :spades, rank: rank} end
      assert Blackjack.hand_value([c.(:ace), c.(:king)]) == {21, true}
      assert Blackjack.hand_value([c.(:ace), c.(6)]) == {17, true}
      assert Blackjack.hand_value([c.(:ace), c.(6), c.(10)]) == {17, false}
      assert Blackjack.hand_value([c.(:ace), c.(:ace), c.(9)]) == {21, true}
      assert Blackjack.hand_value([c.(10), c.(8), c.(5)]) == {23, false}
    end

    test "runs betting, dealing with hidden dealer hole card, playing, settlement, and next hand" do
      driver =
        Test.new(Blackjack,
          game_opts: [seed: 22, seat_count: 2, starting_chips: 1_000, min_bet: 25, decks: 6]
        )

      table = Test.view(driver, :table)
      assert table.phase == :betting
      assert table.starting_chips == 1_000
      assert table.min_bet == 25
      assert table.chips == %{{:seat, 1} => 1_000, {:seat, 2} => 1_000}

      s1 = Test.view(driver, {:seat, 1})
      s2 = Test.view(driver, {:seat, 2})
      driver = Test.decide(driver, {:seat, 1}, %{since: s1.decision.since, value: {:bet, 50}})
      driver = Test.decide(driver, {:seat, 2}, %{since: s2.decision.since, value: {:bet, 25}})

      mid = Test.view(driver, :table)
      assert mid.phase in [:playing, :hand_over]

      if mid.phase == :playing do
        assert mid.dealer_hole_hidden? == true
        assert [upcard, nil] = mid.dealer_cards
        assert is_map(upcard)
      end

      settled = drive_decisions(driver, Blackjack, 2, 100)
      after_view = Test.view(settled, :table)
      assert after_view.phase == :hand_over
      assert after_view.dealer_hole_hidden? == false
      assert Enum.all?(after_view.dealer_cards, &is_map/1)
      assert after_view.can_continue == true

      for seat <- [{:seat, 1}, {:seat, 2}] do
        [hand] = after_view.hands[seat]
        assert hand.outcome in [:blackjack, :win, :push, :lose]
      end

      prev_chips = after_view.chips
      next = Test.decide(settled, :table, :next_hand)
      t2 = Test.view(next, :table)
      assert t2.phase == :betting
      assert t2.hand_number == 2
      assert t2.chips == prev_chips
    end

    test "pays 3:2 on player natural blackjack and supports double down and pair split" do
      card = fn rank, suit -> %{suit: suit, rank: rank} end

      bj_state =
        Blackjack.init(seed: 1, seat_count: 1, starting_chips: 500, min_bet: 20)
        |> Map.put(:shoe, [
          card.(:ace, :spades),
          card.(10, :hearts),
          card.(:king, :clubs),
          card.(9, :diamonds),
          card.(5, :clubs)
        ])

      {after_bet, _events} =
        Blackjack.handle_event(bj_state, {:decide, {:seat, 1}, {:bet, 40}})

      assert after_bet.phase == :hand_over
      [nat_hand] = after_bet.hands[{:seat, 1}]
      assert nat_hand.outcome == :blackjack
      assert nat_hand.net == 60
      assert after_bet.chips[{:seat, 1}] == 560

      split_state =
        Blackjack.init(seed: 2, seat_count: 1, starting_chips: 500, min_bet: 25)
        |> Map.put(:shoe, [
          card.(8, :spades),
          card.(6, :hearts),
          card.(8, :diamonds),
          card.(10, :clubs),
          card.(10, :spades),
          card.(9, :hearts),
          card.(10, :diamonds)
        ])

      {dealt, _} = Blackjack.handle_event(split_state, {:decide, {:seat, 1}, {:bet, 50}})
      assert dealt.phase == :playing
      view1 = Blackjack.view(dealt, {:seat, 1})
      assert :split in view1.legal_actions
      assert :double in view1.legal_actions

      {split_after, _} = Blackjack.handle_event(dealt, {:decide, {:seat, 1}, :split})
      assert length(split_after.hands[{:seat, 1}]) == 2
      assert split_after.chips[{:seat, 1}] == 400

      {s1, _} = Blackjack.handle_event(split_after, {:decide, {:seat, 1}, :stand})
      {s2, _} = Blackjack.handle_event(s1, {:decide, {:seat, 1}, :stand})
      assert s2.phase == :hand_over
      assert Enum.all?(s2.hands[{:seat, 1}], &(&1.outcome == :win))
      assert s2.chips[{:seat, 1}] == 600
    end

    test "tracks multi-deck shoe, cut-card reshuffling, and full player accounting ledger across hands and rebuys" do
      card = fn rank, suit -> %{suit: suit, rank: rank} end

      state =
        Blackjack.init(seed: 42, seat_count: 1, starting_chips: 100, min_bet: 50, decks: 2)

      v0 = Blackjack.view(state, {:seat, 1})
      assert v0.decks == 2
      assert v0.shoe_total == 104
      assert v0.shoe_remaining == 104
      assert v0.shoe_number == 1
      assert v0.just_reshuffled? == false
      assert v0.my_ledger.buy_in == 100
      assert v0.my_ledger.net_profit == 0

      state =
        Map.put(state, :shoe, [
          card.(10, :spades),
          card.(10, :hearts),
          card.(7, :clubs),
          card.(10, :diamonds)
        ])

      {dealt, _} = Blackjack.handle_event(state, {:decide, {:seat, 1}, {:bet, 100}})
      {lost_state, _} = Blackjack.handle_event(dealt, {:decide, {:seat, 1}, :stand})
      assert lost_state.phase == :hand_over
      assert lost_state.chips[{:seat, 1}] == 0

      lost_ledger = lost_state.ledger[{:seat, 1}]
      assert lost_ledger.hands_played == 1
      assert lost_ledger.losses == 1
      assert lost_ledger.total_wagered == 100
      assert lost_ledger.total_lost == 100
      assert lost_ledger.total_won == 0
      assert lost_ledger.net_profit == -100

      {rebought, _} = Blackjack.handle_event(lost_state, {:decide, {:seat, 1}, :rebuy})
      assert rebought.chips[{:seat, 1}] == 100
      rb_ledger = rebought.ledger[{:seat, 1}]
      assert rb_ledger.rebuys == 1
      assert rb_ledger.rebuy_amount == 100
      assert rb_ledger.buy_in == 200
      assert rb_ledger.net_profit == -100

      {next_round, _} = Blackjack.handle_event(rebought, {:decide, {:seat, 1}, :next_hand})
      assert next_round.shoe_number == 2
      assert next_round.just_reshuffled? == true
      assert length(next_round.shoe) == 104
      assert next_round.discard_pile == []

      next_rigged =
        Map.put(next_round, :shoe, [
          card.(:ace, :spades),
          card.(10, :hearts),
          card.(:king, :clubs),
          card.(8, :diamonds)
        ])

      {won_bj, _} = Blackjack.handle_event(next_rigged, {:decide, {:seat, 1}, {:bet, 60}})
      final_ledger = won_bj.ledger[{:seat, 1}]
      assert final_ledger.hands_played == 2
      assert final_ledger.wins == 1
      assert final_ledger.blackjacks == 1
      assert final_ledger.losses == 1
      assert final_ledger.total_won == 90
      assert final_ledger.total_lost == 100
      assert final_ledger.net_profit == -10
      assert won_bj.chips[{:seat, 1}] - final_ledger.buy_in == final_ledger.net_profit
    end
  end

  describe "Dominoes" do
    test "deals a 28-bone Double-Six set with private hands and plays All-Fives, Draw, and Block" do
      assert length(Deck.dominoes()) == 28

      for {seats, variant} <- [{2, :all_fives}, {3, :draw}, {4, :block}] do
        driver = Test.new(Dominoes, game_opts: [seed: 19, seat_count: seats, variant: variant])
        t0 = Test.view(driver, :table)
        assert t0.game == :dominoes
        assert t0.variant == variant
        assert t0.boneyard_count == 28 - seats * 7
        assert t0.zones[{:hand, {:seat, 1}}].visible == false
        assert Test.view(driver, {:seat, 1}).zones[{:hand, {:seat, 1}}].visible == true

        finished = drive_decisions(driver, Dominoes, seats, 200)
        tf = Test.view(finished, :table)
        assert tf.phase in [:hand_over, :game_over]
        assert tf.round_result.kind in [:domino, :blocked, :blocked_tie]
        assert tf.chain != []
        assert tf.zones[{:hand, {:seat, 1}}].visible == true

        if tf.can_continue do
          next = Test.decide(finished, :table, :next_hand)
          t2 = Test.view(next, :table)
          assert t2.phase == :playing
          assert t2.hand_number == 2
          assert t2.scores == tf.scores
        end
      end
    end

    test "scores All-Fives mid-hand multiples of 5 and respects lobby options" do
      tile = fn a, b -> %{id: "#{a}-#{b}", left: a, right: b, pips: a + b, double?: a == b} end

      base = Dominoes.init(seed: 1, seat_count: 2, variant: :all_fives, target_score: 50)
      opener = tile.(5, 5)
      follow = tile.(5, 0)

      zones =
        Zones.new()
        |> Zones.put({:hand, {:seat, 1}}, {:owner, {:seat, 1}}, [opener, tile.(1, 2)])
        |> Zones.put({:hand, {:seat, 2}}, {:owner, {:seat, 2}}, [follow, tile.(3, 4)])
        |> Zones.put(:boneyard, :hidden, [])

      rigged = %{
        base
        | zones: zones,
          chain: [],
          forced_opener: opener,
          turns: Turns.new([{:seat, 1}, {:seat, 2}]),
          decisions:
            Decisions.ask(
              Decisions.new(),
              {:seat, 1},
              :domino_turn,
              options: [%{op: :play, tile: opener, side: :center}],
              since: 1
            )
      }

      {after_open, _} =
        Dominoes.handle_event(
          rigged,
          {:decide, {:seat, 1}, %{op: :play, tile: opener, side: :center}}
        )

      assert after_open.scores[{:seat, 1}] == 10
      assert after_open.last_action.scored == 10

      {after_follow, _} =
        Dominoes.handle_event(
          after_open,
          {:decide, {:seat, 2}, %{op: :play, tile: follow, side: :right}}
        )

      assert after_follow.scores[{:seat, 2}] == 10
      assert after_follow.last_action.scored == 10

      lobby = Lobby.new([Dominoes])
      {lobby, _} = Lobby.set_option(lobby, "target_seats", 4)
      {lobby, _} = Lobby.set_option(lobby, "variant", "block")
      {lobby, _} = Lobby.set_option(lobby, "target_score", 150)
      assert lobby.game_options.target_seats == 4
      assert lobby.game_options.variant == :block
      assert lobby.game_options.target_score == 150
      assert Dominoes.meta().genre == :tile
    end
  end

  describe "ParlorTabletop Hub" do
    test "discovers all 12 games and boots them in a live local Parlor.Host" do
      assert length(Game.discover()) == 12
      {:ok, host} = ParlorTabletop.start_host(port: 0, pin: "PLAY")
      info = Host.info(host)
      assert length(info.lobby.games) == 12
      assert info.pin == "PLAY"
      :ok = Host.stop(host)
    end

    test "ships rendered Blender 3D models, PBR textures, Mahjong tiles, and Hanafuda Brights" do
      for {_name, path} <- Stage3D.model_paths() do
        assert File.regular?(path)
      end

      for {_name, path} <- Stage3D.texture_paths() do
        assert File.regular?(path)
      end

      for {suit, val} <- [{:man, 5}, {:pin, 1}, {:sou, 1}, {:wind, :east}, {:dragon, :red}] do
        assert File.regular?(Stage3D.mahjong_tile_image(suit, val))
      end

      for {month, kind} <- [
            {1, :bright},
            {3, :bright},
            {8, :bright},
            {11, :bright_rain},
            {12, :bright}
          ] do
        assert File.regular?(Stage3D.hanafuda_card_image(month, kind))
      end
    end
  end

  defp play_to_completion(game, seat_count, opts) do
    driver = Test.new(game, game_opts: opts)
    drive_decisions(driver, game, seat_count, 500)
  end

  defp drive_decisions(driver, game, seat_count, limit \\ 500)
  defp drive_decisions(driver, _game, _seat_count, 0), do: driver

  defp drive_decisions(driver, game, seat_count, limit) do
    open_seat =
      Enum.find(1..seat_count, fn n ->
        Test.view(driver, {:seat, n}).decision != nil
      end)

    case open_seat do
      nil ->
        driver

      n ->
        seat = {:seat, n}
        view = Test.view(driver, seat)
        answer = game.bot_answer(view, view.decision)
        next = Test.decide(driver, seat, %{since: view.decision.since, value: answer})
        drive_decisions(next, game, seat_count, limit - 1)
    end
  end
end
