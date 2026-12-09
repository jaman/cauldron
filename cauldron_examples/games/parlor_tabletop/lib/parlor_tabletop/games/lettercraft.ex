defmodule ParlorTabletop.Games.Lettercraft do
  @moduledoc """
  Original 2–4 player crossword word-tile game (*Lettercraft*) designed for Parlor's shared TV
  + mirrored personal-device experience.

  Each seat holds a private 7-tile rack AND a **private draft overlay** mirroring the 15×15
  table board, allowing players to arrange and test placements privately on their phone or
  tablet before committing to animate and score onto the TV board.

  Word validation accepts a bundled open English lexicon or any public-domain wordlist file
  (such as ENABLE or YAWL) loaded via `load_wordlist/1`.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng, Turns}
  alias Cauldron.Parlor.Tabletop.{Deck, Zones}

  @board_size 15
  @center {7, 7}
  @bingo_bonus 50
  @lexicon_key {__MODULE__, :enable1_lexicon}

  @extra_short_words MapSet.new(~w(
    AA AB AD AE AG AH AI AL AM AN AR AS AT AW AX AY
    BA BE BI BO BY DA DE DO ED EF EH EL EM EN ER ES ET EW EX
    FA FE GI GO HA HE HI HM HO ID IF IN IS IT JO KA KI LA LI LO
    MA ME MI MM MO MU MY NA NE NO NU OD OE OF OH OI OK OM ON OP OR OS OW OX OY
    PA PE PI PO QI RE SH SI SO TA TI TO UH UM UN UP US UT WE WO XI XU YA YE YO ZA
  ))

  @multipliers %{
    {0, 0} => :tw,
    {0, 7} => :tw,
    {0, 14} => :tw,
    {7, 0} => :tw,
    {7, 14} => :tw,
    {14, 0} => :tw,
    {14, 7} => :tw,
    {14, 14} => :tw,
    {1, 1} => :dw,
    {2, 2} => :dw,
    {3, 3} => :dw,
    {4, 4} => :dw,
    {7, 7} => :dw,
    {10, 10} => :dw,
    {11, 11} => :dw,
    {12, 12} => :dw,
    {13, 13} => :dw,
    {1, 13} => :dw,
    {2, 12} => :dw,
    {3, 11} => :dw,
    {4, 10} => :dw,
    {10, 4} => :dw,
    {11, 3} => :dw,
    {12, 2} => :dw,
    {13, 1} => :dw,
    {1, 5} => :tl,
    {1, 9} => :tl,
    {5, 1} => :tl,
    {5, 5} => :tl,
    {5, 9} => :tl,
    {5, 13} => :tl,
    {9, 1} => :tl,
    {9, 5} => :tl,
    {9, 9} => :tl,
    {9, 13} => :tl,
    {13, 5} => :tl,
    {13, 9} => :tl,
    {0, 3} => :dl,
    {0, 11} => :dl,
    {2, 6} => :dl,
    {2, 8} => :dl,
    {3, 0} => :dl,
    {3, 7} => :dl,
    {3, 14} => :dl,
    {6, 2} => :dl,
    {6, 6} => :dl,
    {6, 8} => :dl,
    {6, 12} => :dl,
    {7, 3} => :dl,
    {7, 11} => :dl,
    {8, 2} => :dl,
    {8, 6} => :dl,
    {8, 8} => :dl,
    {8, 12} => :dl,
    {11, 0} => :dl,
    {11, 7} => :dl,
    {11, 14} => :dl,
    {12, 6} => :dl,
    {12, 8} => :dl,
    {14, 3} => :dl,
    {14, 11} => :dl
  }

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :lettercraft,
      name: "Lettercraft",
      tagline: "Shared wooden-tile board with private mirrored phone drafting",
      seats: 2..4,
      genre: :word,
      tags: [:words, :tiles, :board],
      theme: :warm_oak,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 2, label: "2 Players"},
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"}
          ],
          default: 2
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    count = Keyword.get(opts, :seat_count, 2)
    active_seats = Keyword.get(opts, :active_seats)
    lexicon = Keyword.get_lazy(opts, :lexicon, &builtin_lexicon/0)

    {__MODULE__,
     sources: [:input, :decisions],
     game_opts: [seed: seed, seat_count: count, active_seats: active_seats, lexicon: lexicon]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(%{last_play: play}, delay_ms) when play != nil, do: max(delay_ms, 1_200)
  def bot_pause_ms(_view, delay_ms), do: delay_ms

  @impl Cauldron.Parlor.Game
  def bot_answer(view, %{kind: :turn}) do
    rack = Map.get(view.zones, {:rack, view.seat}, %{items: []}).items
    lexicon = builtin_lexicon()

    case find_bot_move(view.board, rack, lexicon) do
      {:ok, placements} -> {:play, placements}
      :pass -> :pass
    end
  end

  @doc "Loads an external newline-delimited public-domain wordlist (`.txt` or `.txt.gz`) into a `MapSet`."
  @spec load_wordlist(Path.t()) :: MapSet.t(String.t())
  def load_wordlist(path) do
    raw =
      case Path.extname(path) do
        ".gz" -> path |> File.read!() |> :zlib.gunzip()
        _plain -> File.read!(path)
      end

    raw
    |> String.split(["\r\n", "\n"], trim: true)
    |> MapSet.new(&(&1 |> String.trim() |> String.upcase()))
  end

  @doc """
  The bundled public-domain ENABLE1 English lexicon (~172,800 inflected words, plus standard
  2-letter words), cached in `:persistent_term` for zero-copy sharing across games.
  """
  @spec builtin_lexicon() :: MapSet.t(String.t())
  def builtin_lexicon do
    case :persistent_term.get(@lexicon_key, nil) do
      nil ->
        path = Application.app_dir(:parlor_tabletop, "priv/enable1.txt.gz")
        words = path |> load_wordlist() |> MapSet.union(@extra_short_words)
        :persistent_term.put(@lexicon_key, words)
        words

      cached ->
        cached
    end
  end

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 2)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    {bag, rng} = Deck.shuffle(Deck.letter_tiles(), rng)

    {zones, bag} =
      Enum.reduce(seats, {Zones.new(), bag}, fn seat, {z_acc, b_acc} ->
        {rack, rest} = Enum.split(b_acc, 7)
        {Zones.put(z_acc, {:rack, seat}, {:owner, seat}, rack), rest}
      end)

    zones = Zones.put(zones, :bag, :hidden, bag)
    turns = Turns.new(seats)
    first = Turns.current(turns)
    decisions = Decisions.ask(Decisions.new(), first, :turn, options: :any, since: 1)

    %{
      phase: :playing,
      seats: seats,
      zones: zones,
      board: %{},
      drafts: Map.new(seats, &{&1, []}),
      history: [],
      last_play: nil,
      winner: nil,
      winners: [],
      turns: turns,
      decisions: decisions,
      scores: Map.new(seats, &{&1, 0}),
      consecutive_passes: 0,
      lexicon: Keyword.get_lazy(opts, :lexicon, &builtin_lexicon/0),
      seq: 1,
      rng: rng
    }
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(state, {:decide, id, {:draft, placements}}) when is_list(placements) do
    drafts = Map.put(state.drafts, id, placements)
    {%{state | drafts: drafts}, [{:private, id, {:draft_updated, placements}}]}
  end

  def handle_event(state, {:decide, id, :clear_draft}) do
    drafts = Map.put(state.drafts, id, [])
    {%{state | drafts: drafts}, [{:private, id, {:draft_updated, []}}]}
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, answer}) do
    case Decisions.answer(state.decisions, id, answer) do
      {:ok, :pass, decisions} ->
        apply_pass(state, id, decisions)

      {:ok, :commit_draft, decisions} ->
        placements = Map.get(state.drafts, id, [])
        apply_commit(state, id, placements, decisions)

      {:ok, {:play, placements}, decisions} when is_list(placements) ->
        apply_commit(state, id, placements, decisions)

      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}

      _other ->
        {state, [{:private, id, {:rejected, :invalid}}]}
    end
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :lettercraft,
      phase: state.phase,
      turn: Turns.current(state.turns),
      board: state.board,
      history: state.history,
      last_play: state.last_play,
      winner: state.winner,
      winners: state.winners,
      multipliers: @multipliers,
      scores: state.scores,
      bag_count: length(Zones.items(state.zones, :bag)),
      zones: Zones.project(state.zones, :table, :table)
    }
  end

  def view(state, {:seat, _n} = id) do
    %{
      game: :lettercraft,
      phase: state.phase,
      seat: id,
      turn: Turns.current(state.turns),
      board: state.board,
      draft: Map.get(state.drafts, id, []),
      history: state.history,
      last_play: state.last_play,
      winner: state.winner,
      winners: state.winners,
      multipliers: @multipliers,
      scores: state.scores,
      bag_count: length(Zones.items(state.zones, :bag)),
      zones: Zones.project(state.zones, :seat, id),
      decision: Decisions.for_player(state.decisions, id)
    }
  end

  def view(state, _other), do: view(state, :table)

  defp apply_pass(state, id, decisions) do
    passes = state.consecutive_passes + 1
    seq = state.seq + 1

    last_play = %{
      kind: :pass,
      seat: id,
      words: [],
      score: 0,
      placed: [],
      word_coords: [],
      seq: seq
    }

    if passes >= length(state.seats) * 2 do
      {winner, winners} = determine_winners(state.seats, state.scores)

      {%{
         state
         | phase: :game_over,
           consecutive_passes: passes,
           last_play: last_play,
           winner: winner,
           winners: winners,
           decisions: decisions,
           seq: seq
       }, [{:public, {:passed, id}}, {:public, {:game_over, state.scores}}]}
    else
      turns = Turns.advance(state.turns)
      next = Turns.current(turns)
      next_dec = Decisions.ask(decisions, next, :turn, options: :any, since: seq)

      {%{
         state
         | turns: turns,
           consecutive_passes: passes,
           last_play: last_play,
           decisions: next_dec,
           seq: seq
       }, [{:public, {:passed, id}}]}
    end
  end

  defp apply_commit(state, id, placements, decisions) do
    rack = Zones.items(state.zones, {:rack, id})

    with :ok <- validate_placements(placements, state.board, rack),
         {:ok, words, word_coords, total_score} <-
           score_move(placements, state.board, state.lexicon) do
      used_tiles = Enum.map(placements, & &1.tile)
      placed_coords = Enum.map(placements, &{&1.row, &1.col})

      board =
        Enum.reduce(placements, state.board, &Map.put(&2, {&1.row, &1.col}, placed_cell(&1)))

      {zones, next_rack} = refill_rack(state.zones, id, used_tiles)
      scores = Map.update!(state.scores, id, &(&1 + total_score))
      drafts = Map.put(state.drafts, id, [])
      seq = state.seq + 1

      play = %{
        kind: :play,
        seat: id,
        words: words,
        score: total_score,
        placed: placed_coords,
        word_coords: word_coords,
        seq: seq
      }

      history = [play | state.history]

      if next_rack == [] and Zones.items(zones, :bag) == [] do
        {winner, winners} = determine_winners(state.seats, scores)

        {%{
           state
           | phase: :game_over,
             board: board,
             zones: zones,
             drafts: drafts,
             history: history,
             last_play: play,
             winner: winner,
             winners: winners,
             scores: scores,
             decisions: decisions,
             seq: seq
         },
         [
           {:public, {:word_played, id, words, total_score}},
           {:public, :wood_place},
           {:public, {:game_over, scores}}
         ]}
      else
        turns = Turns.advance(state.turns)
        next = Turns.current(turns)
        next_dec = Decisions.ask(decisions, next, :turn, options: :any, since: seq)

        {%{
           state
           | board: board,
             zones: zones,
             drafts: drafts,
             history: history,
             last_play: play,
             scores: scores,
             turns: turns,
             decisions: next_dec,
             consecutive_passes: 0,
             seq: seq
         }, [{:public, {:word_played, id, words, total_score}}, {:public, :wood_place}]}
      end
    else
      {:error, reason} ->
        reasked = Decisions.ask(decisions, id, :turn, options: :any, since: state.seq)
        {%{state | decisions: reasked}, [{:private, id, {:rejected, reason}}]}
    end
  end

  defp determine_winners(seats, scores) do
    top_score = seats |> Enum.map(&Map.get(scores, &1, 0)) |> Enum.max(fn -> 0 end)
    leaders = Enum.filter(seats, &(Map.get(scores, &1, 0) == top_score))

    case leaders do
      [single] -> {single, [single]}
      tied -> {nil, tied}
    end
  end

  defp validate_placements([], _board, _rack), do: {:error, :empty_play}

  defp validate_placements(placements, board, rack) do
    coords = Enum.map(placements, &{&1.row, &1.col})
    tiles = Enum.map(placements, & &1.tile)

    cond do
      not Enum.all?(coords, &in_bounds?/1) -> {:error, :out_of_bounds}
      length(Enum.uniq(coords)) != length(coords) -> {:error, :duplicate_square}
      Enum.any?(coords, &Map.has_key?(board, &1)) -> {:error, :occupied_square}
      not subset_multiset?(tiles, rack) -> {:error, :missing_tile}
      not aligned_and_contiguous?(coords, board) -> {:error, :not_aligned}
      not anchored?(coords, board) -> {:error, :not_anchored}
      true -> :ok
    end
  end

  defp in_bounds?({r, c}), do: r in 0..(@board_size - 1) and c in 0..(@board_size - 1)

  defp subset_multiset?(tiles, rack) do
    req = Enum.frequencies(tiles)
    avail = Enum.frequencies(rack)
    Enum.all?(req, fn {tile, count} -> Map.get(avail, tile, 0) >= count end)
  end

  defp aligned_and_contiguous?(coords, board) do
    rows = coords |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    cols = coords |> Enum.map(&elem(&1, 1)) |> Enum.uniq()

    case {rows, cols} do
      {[row], _cols} ->
        {min_c, max_c} = coords |> Enum.map(&elem(&1, 1)) |> Enum.min_max()
        Enum.all?(min_c..max_c, fn c -> {row, c} in coords or Map.has_key?(board, {row, c}) end)

      {_rows, [col]} ->
        {min_r, max_r} = coords |> Enum.map(&elem(&1, 0)) |> Enum.min_max()
        Enum.all?(min_r..max_r, fn r -> {r, col} in coords or Map.has_key?(board, {r, col}) end)

      _other ->
        false
    end
  end

  defp anchored?(coords, board) when map_size(board) == 0, do: @center in coords

  defp anchored?(coords, board) do
    Enum.any?(coords, fn {r, c} ->
      Enum.any?([{r - 1, c}, {r + 1, c}, {r, c - 1}, {r, c + 1}], &Map.has_key?(board, &1))
    end)
  end

  defp score_move(placements, board, lexicon) do
    new_map = Map.new(placements, &{{&1.row, &1.col}, placed_cell(&1)})
    merged = Map.merge(board, new_map)
    new_coords = Map.keys(new_map)
    lines = formed_word_runs(new_coords, merged)

    if lines == [] do
      {:error, :too_short}
    else
      validate_and_sum_lines(lines, new_map, merged, lexicon, length(placements))
    end
  end

  defp validate_and_sum_lines(lines, new_map, merged, lexicon, placed_count) do
    words_and_scores =
      Enum.map(lines, fn coords ->
        word = Enum.map_join(coords, &Map.fetch!(merged, &1).letter)
        {word, score_run(coords, new_map, merged)}
      end)

    invalid = Enum.find(words_and_scores, fn {word, _} -> not MapSet.member?(lexicon, word) end)

    case invalid do
      nil ->
        bonus = if placed_count == 7, do: @bingo_bonus, else: 0
        total = Enum.reduce(words_and_scores, bonus, fn {_, pts}, acc -> acc + pts end)
        word_coords = lines |> List.flatten() |> Enum.uniq()
        {:ok, Enum.map(words_and_scores, &elem(&1, 0)), word_coords, total}

      {bad_word, _} ->
        {:error, {:unknown_word, bad_word}}
    end
  end

  defp formed_word_runs(new_coords, merged) do
    primary_axis = detect_axis(new_coords, merged)
    secondary_axis = if primary_axis == :horizontal, do: :vertical, else: :horizontal

    main = [expand_run(hd(new_coords), primary_axis, merged)]
    cross = Enum.map(new_coords, &expand_run(&1, secondary_axis, merged))

    (main ++ cross)
    |> Enum.filter(&(length(&1) >= 2))
    |> Enum.uniq()
  end

  defp detect_axis([single], merged) do
    {r, c} = single

    if Map.has_key?(merged, {r, c - 1}) or Map.has_key?(merged, {r, c + 1}),
      do: :horizontal,
      else: :vertical
  end

  defp detect_axis([{r1, _c1}, {r2, _c2} | _], _merged) when r1 == r2, do: :horizontal
  defp detect_axis(_coords, _merged), do: :vertical

  defp expand_run({r, c}, :horizontal, merged) do
    start_c = walk_back(r, c, 0, -1, merged)
    walk_forward(r, start_c, 0, 1, merged)
  end

  defp expand_run({r, c}, :vertical, merged) do
    start_r = walk_back(r, c, -1, 0, merged)
    walk_forward(start_r, c, 1, 0, merged)
  end

  defp walk_back(r, c, dr, dc, merged) do
    if Map.has_key?(merged, {r + dr, c + dc}),
      do: walk_back(r + dr, c + dc, dr, dc, merged),
      else: if(dr == 0, do: c, else: r)
  end

  defp walk_forward(r, c, dr, dc, merged) do
    if Map.has_key?(merged, {r, c}),
      do: [{r, c} | walk_forward(r + dr, c + dc, dr, dc, merged)],
      else: []
  end

  defp score_run(coords, new_map, merged) do
    {sum, word_mult} =
      Enum.reduce(coords, {0, 1}, fn coord, {acc, mult} ->
        cell = Map.fetch!(merged, coord)
        bonus = if Map.has_key?(new_map, coord), do: Map.get(@multipliers, coord), else: nil
        apply_square_bonus(cell.points, bonus, acc, mult)
      end)

    sum * word_mult
  end

  defp apply_square_bonus(pts, :dl, acc, mult), do: {acc + pts * 2, mult}
  defp apply_square_bonus(pts, :tl, acc, mult), do: {acc + pts * 3, mult}
  defp apply_square_bonus(pts, :dw, acc, mult), do: {acc + pts, mult * 2}
  defp apply_square_bonus(pts, :tw, acc, mult), do: {acc + pts, mult * 3}
  defp apply_square_bonus(pts, _none, acc, mult), do: {acc + pts, mult}

  defp placed_cell(%{tile: %{letter: :blank, points: 0}, as: letter}),
    do: %{letter: String.upcase(letter), points: 0}

  defp placed_cell(%{tile: %{letter: letter, points: pts}}),
    do: %{letter: letter, points: pts}

  defp refill_rack(zones, seat, used_tiles) do
    remaining = Zones.items(zones, {:rack, seat}) -- used_tiles
    bag = Zones.items(zones, :bag)
    need = max(0, 7 - length(remaining))
    {drawn, rest_bag} = Enum.split(bag, need)
    next_rack = remaining ++ drawn

    next_zones =
      zones
      |> Zones.put({:rack, seat}, {:owner, seat}, next_rack)
      |> Zones.put(:bag, :hidden, rest_bag)

    {next_zones, next_rack}
  end

  defp find_bot_move(board, rack, lexicon) when map_size(board) == 0 do
    candidates =
      for len <- [4, 3, 2],
          combo <- rack_combos(rack, len),
          word = Enum.map_join(combo, &tile_letter/1),
          MapSet.member?(lexicon, word) do
        combo
        |> Enum.with_index()
        |> Enum.map(fn {tile, idx} -> placement_for(tile, 7, 7 + idx) end)
      end

    pick_best_candidate(candidates, board, rack, lexicon)
  end

  defp find_bot_move(board, rack, lexicon) do
    pairs = rack_combos(rack, 1) ++ Enum.take(rack_combos(rack, 2), 36)

    candidates =
      board
      |> Map.keys()
      |> Enum.take(18)
      |> Enum.flat_map(&anchor_candidates(&1, board, pairs))

    pick_best_candidate(candidates, board, rack, lexicon)
  end

  defp anchor_candidates({r, c}, board, combos) do
    for {dr, dc} <- [{0, 1}, {1, 0}],
        combo <- combos,
        dir <- [:after, :before],
        placements = build_hook({r, c}, {dr, dc}, dir, combo, board),
        placements != [] do
      placements
    end
  end

  defp build_hook({r, c}, {dr, dc}, :after, combo, board) do
    build_step(r + dr, c + dc, dr, dc, combo, board, [])
  end

  defp build_hook({r, c}, {dr, dc}, :before, combo, board) do
    n = length(combo)
    build_step(r - dr * n, c - dc * n, dr, dc, combo, board, [])
  end

  defp build_step(_r, _c, _dr, _dc, [], _board, acc), do: Enum.reverse(acc)

  defp build_step(r, c, dr, dc, [tile | rest], board, acc) do
    if in_bounds?(r, c) and not Map.has_key?(board, {r, c}) do
      build_step(r + dr, c + dc, dr, dc, rest, board, [placement_for(tile, r, c) | acc])
    else
      []
    end
  end

  defp pick_best_candidate(candidates, board, rack, lexicon) do
    candidates
    |> Enum.reduce(nil, &better_candidate(&1, &2, board, rack, lexicon))
    |> case do
      {_score, placements} -> {:ok, placements}
      nil -> :pass
    end
  end

  defp better_candidate(placements, best, board, rack, lexicon) do
    with :ok <- validate_placements(placements, board, rack),
         {:ok, _words, _word_coords, score} <- score_move(placements, board, lexicon) do
      if best == nil or score > elem(best, 0), do: {score, placements}, else: best
    else
      _err -> best
    end
  end

  defp rack_combos(_rack, 0), do: [[]]
  defp rack_combos([], _k), do: []

  defp rack_combos(rack, k) do
    rack
    |> Enum.with_index()
    |> Enum.uniq_by(fn {t, _i} -> tile_letter(t) end)
    |> Enum.flat_map(fn {tile, idx} ->
      rest = List.delete_at(rack, idx)
      for tail <- rack_combos(rest, k - 1), do: [tile | tail]
    end)
  end

  defp tile_letter(%{letter: :blank}), do: "E"
  defp tile_letter(%{letter: l}), do: l

  defp placement_for(%{letter: :blank} = tile, r, c),
    do: %{row: r, col: c, tile: tile, as: "E"}

  defp placement_for(tile, r, c), do: %{row: r, col: c, tile: tile}

  defp in_bounds?(r, c), do: r >= 0 and r < @board_size and c >= 0 and c < @board_size
end
