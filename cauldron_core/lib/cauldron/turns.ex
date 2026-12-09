defmodule Cauldron.Turns do
  @moduledoc """
  Turn and phase arrangement over an ordered list of seats.

  Tracks active seat, phase within a seat's turn, round counter, and direction (`1` or `-1`).
  Supports `:driven` mode where an external authority sets the active seat and round directly.
  """

  @type seat :: term()
  @type phase :: atom()

  @type t :: %__MODULE__{
          seats: [seat()],
          index: non_neg_integer(),
          phases: [phase()],
          phase_index: non_neg_integer(),
          round: pos_integer(),
          direction: 1 | -1,
          mode: :auto | :driven,
          driven_focus: seat() | nil
        }

  defstruct seats: [],
            index: 0,
            phases: [:main],
            phase_index: 0,
            round: 1,
            direction: 1,
            mode: :auto,
            driven_focus: nil

  @doc """
  Creates a turn arrangement for `seats`.

  Options:
    * `:phases` — ordered list of phase atoms per turn. Default `[:main]`.
    * `:direction` — `1` (clockwise) or `-1` (counter-clockwise). Default `1`.
    * `:mode` — `:auto` (default) or `:driven`.
  """
  @spec new([seat()], keyword()) :: t()
  def new(seats, opts \\ []) when is_list(seats) do
    phases = Keyword.get(opts, :phases, [:main])
    direction = Keyword.get(opts, :direction, 1)
    mode = Keyword.get(opts, :mode, :auto)

    %__MODULE__{
      seats: seats,
      phases: phases,
      direction: direction,
      mode: mode,
      driven_focus: List.first(seats)
    }
  end

  @doc "The seat whose turn is active, or `nil` when there are no seats."
  @spec current(t()) :: seat() | nil
  def current(%__MODULE__{mode: :driven, driven_focus: focus}), do: focus
  def current(%__MODULE__{seats: []}), do: nil
  def current(%__MODULE__{seats: seats, index: index}), do: Enum.at(seats, index)

  @doc "The current phase within the active turn."
  @spec phase(t()) :: phase() | nil
  def phase(%__MODULE__{phases: phases, phase_index: index}), do: Enum.at(phases, index)

  @doc "Advances to the next phase; on the last phase, advances to the next seat."
  @spec advance_phase(t()) :: t()
  def advance_phase(%__MODULE__{mode: :driven} = turns), do: turns

  def advance_phase(%__MODULE__{phases: phases, phase_index: idx} = turns)
      when idx + 1 < length(phases),
      do: %{turns | phase_index: idx + 1}

  def advance_phase(%__MODULE__{} = turns), do: advance(%{turns | phase_index: 0})

  @doc "Advances to the next seat in the current direction, incrementing `round` when wrapping."
  @spec advance(t()) :: t()
  def advance(%__MODULE__{mode: :driven} = turns), do: turns
  def advance(%__MODULE__{seats: []} = turns), do: turns

  def advance(%__MODULE__{seats: seats, index: index, direction: direction, round: round} = turns) do
    count = length(seats)
    raw = index + direction
    wrapped? = raw < 0 or raw >= count
    next_index = Integer.mod(raw, count)
    next_round = if wrapped?, do: round + 1, else: round
    %{turns | index: next_index, phase_index: 0, round: next_round}
  end

  @doc "Moves turn focus directly to `seat` (useful for trick winners or `:driven` mode)."
  @spec focus(t(), seat()) :: t()
  def focus(%__MODULE__{mode: :driven} = turns, seat),
    do: %{turns | driven_focus: seat, phase_index: 0}

  def focus(%__MODULE__{seats: seats} = turns, seat) do
    case Enum.find_index(seats, &(&1 == seat)) do
      nil -> turns
      idx -> %{turns | index: idx, phase_index: 0}
    end
  end

  @doc "Sets the round counter directly (primarily for `:driven` mode)."
  @spec set_round(t(), pos_integer()) :: t()
  def set_round(%__MODULE__{} = turns, round) when is_integer(round) and round > 0,
    do: %{turns | round: round}

  @doc "Reverses turn order direction (`1` <-> `-1`)."
  @spec reverse(t()) :: t()
  def reverse(%__MODULE__{direction: direction} = turns),
    do: %{turns | direction: -direction}

  @doc "Removes `seat` from the rotation while keeping the turn pointer valid."
  @spec remove_seat(t(), seat()) :: t()
  def remove_seat(%__MODULE__{seats: seats, index: index} = turns, seat) do
    case Enum.find_index(seats, &(&1 == seat)) do
      nil ->
        turns

      removed ->
        remaining = List.delete_at(seats, removed)
        next_index = adjusted_index(index, removed, length(remaining))
        %{turns | seats: remaining, index: next_index}
    end
  end

  defp adjusted_index(_index, _removed, 0), do: 0
  defp adjusted_index(index, removed, count) when removed < index, do: rem(index - 1, count)
  defp adjusted_index(index, _removed, count), do: rem(index, count)
end
