defmodule ParlorTabletop.Games.Wordshake do
  @moduledoc """
  Original 1–6 player simultaneous 3D dice word-hunt game (*Wordshake*) for Parlor's
  shared TV and personal devices.

  Players race against a shared sand egg timer to find valid English words on a shaken
  4×4 or 5×5 grid of 3D letter cubes using keyboard, stylus/pen tracing, or tap input.
  Each player's word list stays private during the round; when time expires, the TV reveals
  a side-by-side comparison crossing out duplicate words shared by multiple players and
  awarding classic length-based points for unique finds.
  """

  @behaviour Cauldron.Game
  @behaviour Cauldron.Parlor.Game

  alias Cauldron.{Decisions, Rng}
  alias ParlorTabletop.Games.Lettercraft

  @prefix_key {__MODULE__, :enable1_prefixes}
  @default_grid_size 4
  @default_round_seconds 180
  @default_min_length 3
  @max_solved_length 9
  @missed_limit 6
  @bot_word_cap 18
  @min_full_lexicon_size 1_000
  @max_roll_attempts 16
  @vowels MapSet.new(~w(A E I O U))

  @dice_4x4 [
    ~w(R I F O B X),
    ~w(I F E H E Y),
    ~w(D E N O W S),
    ~w(U T O K N D),
    ~w(H M S R A O),
    ~w(L U P E T S),
    ~w(A C I T O A),
    ~w(Y L G K U E),
    ["Qu", "B", "M", "J", "O", "A"],
    ~w(E H I S P N),
    ~w(V E T I G N),
    ~w(B A L I Y T),
    ~w(E Z A V N D),
    ~w(R A L E S C),
    ~w(U W I L R G),
    ~w(P A C E M D)
  ]

  @dice_5x5 [
    ~w(A A A F R S),
    ~w(A A E E E E),
    ~w(A A F I R S),
    ~w(A D E N N N),
    ~w(A E E E E M),
    ~w(A E E G M U),
    ~w(A E G M N N),
    ~w(A F I R S Y),
    ~w(B J K X Z Qu),
    ~w(C C E N S T),
    ~w(C E I I L T),
    ~w(C E I L P T),
    ~w(C E I P S T),
    ~w(D D H N O T),
    ~w(D H H L O R),
    ~w(D H L N O R),
    ~w(D H L N O R),
    ~w(E I I I T T),
    ~w(E M O T T T),
    ~w(E N S S S U),
    ~w(F I P R S Y),
    ~w(G O R R V W),
    ~w(I P R R R Y),
    ~w(N O O T U W),
    ~w(O O O T T U)
  ]

  @neighbor_offsets [
    {-1, -1},
    {-1, 0},
    {-1, 1},
    {0, -1},
    {0, 1},
    {1, -1},
    {1, 0},
    {1, 1}
  ]

  @impl Cauldron.Parlor.Game
  def meta do
    %{
      id: :wordshake,
      name: "Wordshake",
      tagline: "3D bouncing letter dice, sand egg timer & word-list showdown",
      seats: 1..6,
      genre: :word,
      tags: [:words, :dice, :timer, :party],
      theme: :warm_oak,
      options: [
        %{
          key: :target_seats,
          label: "Players",
          choices: [
            %{value: 1, label: "1 Player (Solo)"},
            %{value: 2, label: "2 Players"},
            %{value: 3, label: "3 Players"},
            %{value: 4, label: "4 Players"},
            %{value: 5, label: "5 Players"},
            %{value: 6, label: "6 Players"}
          ],
          default: 2
        },
        %{
          key: :grid_size,
          label: "Dice Grid",
          choices: [
            %{value: 4, label: "4×4 Classic"},
            %{value: 5, label: "5×5 Big"}
          ],
          default: @default_grid_size
        },
        %{
          key: :round_seconds,
          label: "Egg Timer",
          choices: [
            %{value: 60, label: "1 min"},
            %{value: 120, label: "2 min"},
            %{value: 180, label: "3 min"}
          ],
          default: @default_round_seconds
        },
        %{
          key: :min_length,
          label: "Min Word",
          choices: [
            %{value: 3, label: "3+ Letters"},
            %{value: 4, label: "4+ Letters"}
          ],
          default: @default_min_length
        }
      ]
    }
  end

  @impl Cauldron.Parlor.Game
  def world_spec(opts) do
    seed = Keyword.get(opts, :seed, 1)
    count = Keyword.get(opts, :seat_count, 2)
    active_seats = Keyword.get(opts, :active_seats)
    game_options = Keyword.get(opts, :game_options, %{})
    grid_size = option_int(game_options, :grid_size, @default_grid_size)
    round_seconds = option_int(game_options, :round_seconds, @default_round_seconds)
    min_length = option_int(game_options, :min_length, @default_min_length)
    lexicon = Keyword.get_lazy(opts, :lexicon, &Lettercraft.builtin_lexicon/0)

    {__MODULE__,
     sources: [:clock, :input, :decisions],
     tick: :fixed,
     hz: 2,
     game_opts: [
       seed: seed,
       seat_count: count,
       active_seats: active_seats,
       grid_size: grid_size,
       round_seconds: round_seconds,
       min_length: min_length,
       lexicon: lexicon
     ]}
  end

  @impl Cauldron.Parlor.Game
  def drawer_for(_role, _opts), do: :json

  @impl Cauldron.Parlor.Game
  def bot_pause_ms(_view, delay_ms), do: max(delay_ms, 2_800)

  @impl Cauldron.Parlor.Game
  def bot_answer(view, %{kind: :word_hunt}) do
    already = MapSet.new(view.my_words || [], & &1.word)

    if MapSet.size(already) >= @bot_word_cap do
      :noop
    else
      lexicon = Lettercraft.builtin_lexicon()
      prefixes = builtin_prefixes(lexicon)
      min_len = view.min_length || @default_min_length
      {:seat, seat_num} = view.seat

      candidates =
        view.board
        |> solve_board(view.grid_size, lexicon, prefixes, min_len)
        |> Enum.reject(&MapSet.member?(already, &1.word))
        |> Enum.sort_by(fn entry ->
          {rem(:erlang.phash2({view.shake_seq, seat_num, entry.word}), 97), byte_size(entry.word)}
        end)

      case candidates do
        [%{word: word} | _rest] -> {:submit_word, word}
        [] -> :noop
      end
    end
  end

  @doc """
  Finds a valid 8-directional non-repeating tile path on `board` spelling `word`,
  returning `{:ok, [{row, col}, ...]}` or `:error`. Handles `"Qu"` dice faces.
  """
  @spec find_path([map()], pos_integer(), String.t()) :: {:ok, [{integer(), integer()}]} | :error
  def find_path(board, grid_size, raw_word) when is_binary(raw_word) do
    target = raw_word |> String.trim() |> String.upcase()
    grid = Map.new(board, &{{&1.row, &1.col}, String.upcase(&1.face)})

    starts =
      for r <- 0..(grid_size - 1),
          c <- 0..(grid_size - 1),
          face = Map.fetch!(grid, {r, c}),
          String.starts_with?(target, face),
          do: {{r, c}, face}

    Enum.find_value(starts, :error, fn {coord, face} ->
      rest = binary_part(target, byte_size(face), byte_size(target) - byte_size(face))
      dfs_path(coord, rest, MapSet.new([coord]), [coord], grid, grid_size)
    end)
  end

  @doc "Classic word-hunt point value for a unique word of length `len`."
  @spec word_points(non_neg_integer()) :: non_neg_integer()
  def word_points(len) when len <= 2, do: 0
  def word_points(len) when len <= 4, do: 1
  def word_points(5), do: 2
  def word_points(6), do: 3
  def word_points(7), do: 5
  def word_points(_len), do: 11

  @doc "Solves all valid dictionary words traceable on `board` (up to 9 letters)."
  @spec solve_board(
          [map()],
          pos_integer(),
          MapSet.t(String.t()),
          MapSet.t(String.t()),
          pos_integer()
        ) ::
          [%{word: String.t(), path: [{integer(), integer()}]}]
  def solve_board(board, grid_size, lexicon, prefixes, min_length) do
    ctx = %{
      grid: Map.new(board, &{{&1.row, &1.col}, String.upcase(&1.face)}),
      size: grid_size,
      lexicon: lexicon,
      prefixes: prefixes,
      min_len: min_length
    }

    found =
      for r <- 0..(grid_size - 1),
          c <- 0..(grid_size - 1),
          reduce: %{} do
        acc ->
          coord = {r, c}
          face = Map.fetch!(ctx.grid, coord)
          dfs_solve(coord, face, MapSet.new([coord]), [coord], ctx, acc)
      end

    found
    |> Enum.map(fn {word, path} -> %{word: word, path: path} end)
    |> Enum.sort_by(&{-byte_size(&1.word), &1.word})
  end

  @doc "Builds or returns the cached prefix `MapSet` for `lexicon`."
  @spec builtin_prefixes(MapSet.t(String.t())) :: MapSet.t(String.t())
  def builtin_prefixes(lexicon) do
    if lexicon == Lettercraft.builtin_lexicon() do
      case :persistent_term.get(@prefix_key, nil) do
        nil ->
          built = build_prefixes(lexicon)
          :persistent_term.put(@prefix_key, built)
          built

        cached ->
          cached
      end
    else
      build_prefixes(lexicon)
    end
  end

  @impl Cauldron.Game
  def init(opts) do
    count = Keyword.get(opts, :seat_count, 2)
    seats = Keyword.get(opts, :active_seats) || for(n <- 1..count, do: {:seat, n})
    grid_size = Keyword.get(opts, :grid_size, @default_grid_size)
    round_seconds = Keyword.get(opts, :round_seconds, @default_round_seconds)
    min_length = Keyword.get(opts, :min_length, @default_min_length)
    lexicon = Keyword.get_lazy(opts, :lexicon, &Lettercraft.builtin_lexicon/0)
    rng = Rng.new(Keyword.get(opts, :seed, 1))
    {board, rng} = roll_playable_board(grid_size, min_length, lexicon, rng)
    total_ms = round_seconds * 1000
    decisions = ask_all_seats(seats, 1)

    %{
      phase: :playing,
      seats: seats,
      grid_size: grid_size,
      min_length: min_length,
      board: board,
      found: Map.new(seats, &{&1, []}),
      scores: Map.new(seats, &{&1, 0}),
      round_number: 1,
      shake_seq: 1,
      total_ms: total_ms,
      remaining_ms: total_ms,
      comparison: nil,
      winner: nil,
      winners: [],
      decisions: decisions,
      lexicon: lexicon,
      seq: 1,
      rng: rng
    }
  end

  @impl Cauldron.Game
  def join(state, _id, _props), do: {:ok, state}

  @impl Cauldron.Game
  def leave(state, _id), do: state

  @impl Cauldron.Game
  def handle_event(%{phase: :playing} = state, {:tick, dt, _inputs}) when is_number(dt) do
    step_ms = max(round(dt * 1000), 1)
    next_ms = max(state.remaining_ms - step_ms, 0)

    if next_ms == 0 do
      finish_round(%{state | remaining_ms: 0})
    else
      %{state | remaining_ms: next_ms}
    end
  end

  def handle_event(state, {:tick, _dt, _inputs}), do: state

  def handle_event(state, {:decide, id, %{value: value}}),
    do: handle_event(state, {:decide, id, value})

  def handle_event(%{phase: :playing} = state, {:decide, id, {:submit_word, raw_word}}) do
    if id in state.seats do
      submit_word(state, id, raw_word)
    else
      {state, [{:private, id, {:rejected, :not_seated}}]}
    end
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, {:remove_word, raw_word}}) do
    target = raw_word |> to_string() |> String.trim() |> String.upcase()
    next_list = Enum.reject(Map.get(state.found, id, []), &(&1.word == target))
    found = Map.put(state.found, id, next_list)
    {%{state | found: found}, [{:private, id, {:word_removed, target}}]}
  end

  def handle_event(%{phase: :playing} = state, {:decide, _id, :end_round}) do
    finish_round(%{state | remaining_ms: 0})
  end

  def handle_event(%{phase: :playing} = state, {:decide, id, :noop}) do
    decisions = Decisions.cancel(state.decisions, id)
    %{state | decisions: decisions}
  end

  def handle_event(state, {:decide, _id, op}) when op in [:next_hand, :next_round, :shake] do
    start_next_round(state)
  end

  def handle_event(state, _event), do: state

  @impl Cauldron.Game
  def view(state, :table) do
    %{
      game: :wordshake,
      phase: state.phase,
      round_number: state.round_number,
      shake_seq: state.shake_seq,
      grid_size: state.grid_size,
      min_length: state.min_length,
      board: state.board,
      total_ms: state.total_ms,
      remaining_ms: state.remaining_ms,
      scores: state.scores,
      word_counts: Map.new(state.seats, &{&1, length(Map.get(state.found, &1, []))}),
      comparison: state.comparison,
      winner: state.winner,
      winners: state.winners,
      can_continue: state.phase == :round_over
    }
  end

  def view(state, {:seat, _n} = id) do
    state
    |> view(:table)
    |> Map.merge(%{
      seat: id,
      my_words: Map.get(state.found, id, []),
      decision: Decisions.for_player(state.decisions, id)
    })
  end

  def view(state, _other), do: view(state, :table)

  defp submit_word(state, id, raw_word) do
    word = raw_word |> to_string() |> String.trim() |> String.upcase()
    existing = Map.get(state.found, id, [])

    with :ok <- validate_word_shape(word, state.min_length, existing),
         {:ok, path} <- verify_on_board(state.board, state.grid_size, word),
         :ok <- verify_in_lexicon(word, state.lexicon) do
      seq = state.seq + 1
      entry = %{word: word, path: path, seq: seq}
      next_list = [entry | existing]
      found = Map.put(state.found, id, next_list)
      decisions = Decisions.ask(state.decisions, id, :word_hunt, options: :any, since: seq)

      {%{state | found: found, decisions: decisions, seq: seq},
       [
         {:private, id, {:word_accepted, word, path}},
         {:public, {:word_found, id, length(next_list)}}
       ]}
    else
      {:error, reason} ->
        {state, [{:private, id, {:rejected, reason}}]}
    end
  end

  defp validate_word_shape(word, min_length, existing) do
    cond do
      byte_size(word) < min_length -> {:error, :too_short}
      not Regex.match?(~r/^[A-Z]+$/, word) -> {:error, :invalid_characters}
      Enum.any?(existing, &(&1.word == word)) -> {:error, :duplicate}
      true -> :ok
    end
  end

  defp verify_on_board(board, grid_size, word) do
    case find_path(board, grid_size, word) do
      {:ok, path} -> {:ok, path}
      :error -> {:error, :not_on_board}
    end
  end

  defp verify_in_lexicon(word, lexicon) do
    if MapSet.member?(lexicon, word), do: :ok, else: {:error, {:unknown_word, word}}
  end

  defp finish_round(state) do
    comparison = build_comparison(state)

    scores =
      Enum.reduce(state.seats, state.scores, fn seat, acc ->
        delta = comparison.by_seat[seat].round_score
        Map.update!(acc, seat, &(&1 + delta))
      end)

    {winner, winners} = determine_winners(state.seats, scores)

    {%{
       state
       | phase: :round_over,
         remaining_ms: 0,
         scores: scores,
         comparison: comparison,
         winner: winner,
         winners: winners,
         decisions: Decisions.new(),
         seq: state.seq + 1
     }, [{:public, :time_up}, {:public, :call_gong}]}
  end

  defp start_next_round(state) do
    {board, rng} =
      roll_playable_board(state.grid_size, state.min_length, state.lexicon, state.rng)

    seq = state.seq + 1

    next_round =
      if state.phase == :round_over, do: state.round_number + 1, else: state.round_number

    {%{
       state
       | phase: :playing,
         board: board,
         found: Map.new(state.seats, &{&1, []}),
         round_number: next_round,
         shake_seq: state.shake_seq + 1,
         remaining_ms: state.total_ms,
         comparison: nil,
         winner: nil,
         winners: [],
         decisions: ask_all_seats(state.seats, seq),
         seq: seq,
         rng: rng
     }, [{:public, :dice_shake}, {:public, :tile_clack}]}
  end

  defp build_comparison(state) do
    word_owners = collect_word_owners(state.seats, state.found)
    by_seat = Map.new(state.seats, &{&1, seat_comparison(&1, state.found, word_owners)})

    shared_words =
      word_owners
      |> Enum.filter(fn {_word, owners} -> length(owners) > 1 end)
      |> Enum.map(fn {word, owners} -> %{word: word, seats: Enum.reverse(owners)} end)
      |> Enum.sort_by(&{-byte_size(&1.word), &1.word})

    all_found = MapSet.new(Map.keys(word_owners))
    prefixes = builtin_prefixes(state.lexicon)

    missed =
      state.board
      |> solve_board(state.grid_size, state.lexicon, prefixes, state.min_length)
      |> Enum.reject(&MapSet.member?(all_found, &1.word))
      |> Enum.take(@missed_limit)
      |> Enum.map(&Map.put(&1, :points, word_points(byte_size(&1.word))))

    round_scores = Map.new(state.seats, &{&1, by_seat[&1].round_score})
    {round_winner, round_winners} = determine_winners(state.seats, round_scores)

    %{
      by_seat: by_seat,
      shared_words: shared_words,
      missed_highlights: missed,
      round_winner: round_winner,
      round_winners: round_winners
    }
  end

  defp collect_word_owners(seats, found) do
    Enum.reduce(seats, %{}, fn seat, acc ->
      found
      |> Map.get(seat, [])
      |> Enum.reduce(acc, fn %{word: word}, inner ->
        Map.update(inner, word, [seat], &[seat | &1])
      end)
    end)
  end

  defp seat_comparison(seat, found, word_owners) do
    entries =
      found
      |> Map.get(seat, [])
      |> Enum.reverse()
      |> Enum.map(&score_found_entry(&1, seat, word_owners))
      |> Enum.sort_by(&{not &1.unique, -&1.points, &1.word})

    round_score = Enum.reduce(entries, 0, &(&1.points + &2))
    unique_count = Enum.count(entries, & &1.unique)

    %{
      words: entries,
      round_score: round_score,
      unique_count: unique_count,
      duplicate_count: length(entries) - unique_count
    }
  end

  defp score_found_entry(%{word: word, path: path}, seat, word_owners) do
    owners = word_owners |> Map.fetch!(word) |> Enum.reverse()
    unique? = length(owners) == 1
    pts = if unique?, do: word_points(byte_size(word)), else: 0

    %{
      word: word,
      points: pts,
      unique: unique?,
      shared_with: Enum.reject(owners, &(&1 == seat)),
      path: path
    }
  end

  defp determine_winners(seats, scores) do
    top_score = seats |> Enum.map(&Map.get(scores, &1, 0)) |> Enum.max(fn -> 0 end)
    leaders = Enum.filter(seats, &(Map.get(scores, &1, 0) == top_score))

    case leaders do
      [single] -> {single, [single]}
      tied -> {nil, tied}
    end
  end

  defp ask_all_seats(seats, seq) do
    Enum.reduce(seats, Decisions.new(), fn seat, acc ->
      Decisions.ask(acc, seat, :word_hunt, options: :any, since: seq)
    end)
  end

  defp roll_playable_board(grid_size, min_length, lexicon, rng) do
    if MapSet.size(lexicon) < @min_full_lexicon_size do
      roll_board(grid_size, rng)
    else
      prefixes = builtin_prefixes(lexicon)
      min_vowels = if grid_size == 5, do: 7, else: 4
      min_words = if grid_size == 5, do: 90, else: 55

      criteria = %{
        size: grid_size,
        min_len: min_length,
        min_vowels: min_vowels,
        min_words: min_words
      }

      roll_until_playable(criteria, lexicon, prefixes, rng, @max_roll_attempts, nil)
    end
  end

  defp roll_until_playable(_criteria, _lexicon, _prefixes, rng, 0, {_best_count, best_board}),
    do: {best_board, rng}

  defp roll_until_playable(criteria, lexicon, prefixes, rng, attempts_left, best) do
    {board, next_rng} = roll_board(criteria.size, rng)
    vowels = Enum.count(board, &MapSet.member?(@vowels, String.upcase(&1.face)))
    word_count = length(solve_board(board, criteria.size, lexicon, prefixes, criteria.min_len))
    candidate = {word_count, board}
    next_best = pick_richer_board(candidate, best)

    if vowels >= criteria.min_vowels and word_count >= criteria.min_words do
      {board, next_rng}
    else
      roll_until_playable(criteria, lexicon, prefixes, next_rng, attempts_left - 1, next_best)
    end
  end

  defp pick_richer_board(candidate, nil), do: candidate
  defp pick_richer_board({c1, _} = candidate, {c2, _}) when c1 > c2, do: candidate
  defp pick_richer_board(_candidate, best), do: best

  defp roll_board(grid_size, rng) do
    dice_set = if grid_size == 5, do: @dice_5x5, else: @dice_4x4
    {shuffled, rng} = Rng.shuffle(rng, dice_set)

    {cells, rng} =
      shuffled
      |> Enum.with_index()
      |> Enum.map_reduce(rng, fn {faces, idx}, acc_rng ->
        {face, acc_rng} = Rng.pick(acc_rng, faces)
        {rot_idx, acc_rng} = Rng.between(acc_rng, 0, 3)
        {tilt_x, acc_rng} = Rng.between(acc_rng, -4, 4)
        {tilt_y, acc_rng} = Rng.between(acc_rng, -4, 4)
        {bounce_ms, acc_rng} = Rng.between(acc_rng, 0, 260)

        cell = %{
          row: div(idx, grid_size),
          col: rem(idx, grid_size),
          face: face,
          rot: rot_idx * 90,
          tilt_x: tilt_x,
          tilt_y: tilt_y,
          bounce_ms: bounce_ms
        }

        {cell, acc_rng}
      end)

    {cells, rng}
  end

  defp dfs_path(_coord, "", _visited, path, _grid, _size), do: {:ok, Enum.reverse(path)}

  defp dfs_path({r, c}, rest, visited, path, grid, size) do
    @neighbor_offsets
    |> Enum.find_value(fn {dr, dc} ->
      next = {r + dr, c + dc}

      with true <- in_bounds?(next, size),
           false <- MapSet.member?(visited, next),
           face = Map.fetch!(grid, next),
           true <- String.starts_with?(rest, face) do
        tail = binary_part(rest, byte_size(face), byte_size(rest) - byte_size(face))
        dfs_path(next, tail, MapSet.put(visited, next), [next | path], grid, size)
      else
        _no_match -> nil
      end
    end)
  end

  defp dfs_solve(coord, current, visited, path, ctx, acc) do
    acc = maybe_record_word(current, path, ctx, acc)

    if byte_size(current) >= @max_solved_length or not MapSet.member?(ctx.prefixes, current) do
      acc
    else
      extend_solve_neighbors(coord, current, visited, path, ctx, acc)
    end
  end

  defp maybe_record_word(current, path, ctx, acc) do
    if byte_size(current) >= ctx.min_len and MapSet.member?(ctx.lexicon, current) and
         not Map.has_key?(acc, current) do
      Map.put(acc, current, Enum.reverse(path))
    else
      acc
    end
  end

  defp extend_solve_neighbors({r, c}, current, visited, path, ctx, acc) do
    Enum.reduce(@neighbor_offsets, acc, fn {dr, dc}, inner ->
      step_neighbor({r + dr, c + dc}, current, visited, path, ctx, inner)
    end)
  end

  defp step_neighbor(next, current, visited, path, ctx, acc) do
    if in_bounds?(next, ctx.size) and not MapSet.member?(visited, next) do
      face = Map.fetch!(ctx.grid, next)
      dfs_solve(next, current <> face, MapSet.put(visited, next), [next | path], ctx, acc)
    else
      acc
    end
  end

  defp build_prefixes(lexicon) do
    Enum.reduce(lexicon, MapSet.new(), &add_word_prefixes/2)
  end

  defp add_word_prefixes(word, acc) do
    len = byte_size(word)

    if len >= 2 and len <= @max_solved_length do
      Enum.reduce(1..(len - 1), acc, &MapSet.put(&2, binary_part(word, 0, &1)))
    else
      acc
    end
  end

  defp in_bounds?({r, c}, size), do: r >= 0 and r < size and c >= 0 and c < size

  defp option_int(map, key, default) do
    raw = Map.get(map, key) || Map.get(map, Atom.to_string(key))

    case raw do
      n when is_integer(n) and n > 0 -> n
      s when is_binary(s) -> parse_pos_int(s, default)
      _other -> default
    end
  end

  defp parse_pos_int(str, default) do
    case Integer.parse(str) do
      {n, ""} when n > 0 -> n
      _err -> default
    end
  end
end
