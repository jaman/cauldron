defmodule Cauldron.Queue do
  @moduledoc """
  Ordered pending resolutions for turn-based and tabletop games.

  Supports four ordering disciplines:

    * `:fifo` — first in, first out (standard action queue)
    * `:lifo` — last in, first out (card/reaction stack)
    * `:simultaneous` — unordered batch collected until drained together
    * `:priority` — highest numeric priority first, breaking ties in arrival order
      (e.g. Mahjong claim resolution where `Ron` beats `Pon`/`Kan` beats `Chi`)
  """

  @type mode :: :fifo | :lifo | :simultaneous | :priority

  @type t :: %__MODULE__{
          mode: mode(),
          items: [{integer(), non_neg_integer(), term()}],
          seq: non_neg_integer()
        }

  @enforce_keys [:mode]
  defstruct mode: :fifo, items: [], seq: 0

  @doc "Creates a queue with `mode` (`:fifo`, `:lifo`, `:simultaneous`, or `:priority`)."
  @spec new(mode()) :: t()
  def new(mode \\ :fifo) when mode in [:fifo, :lifo, :simultaneous, :priority],
    do: %__MODULE__{mode: mode}

  @doc "Appends `item` with optional numeric `priority` (used in `:priority` mode, higher resolves first)."
  @spec push(t(), term(), integer()) :: t()
  def push(%__MODULE__{} = queue, item, priority \\ 0) when is_integer(priority) do
    entry = {priority, queue.seq, item}
    %{queue | items: insert(queue.mode, queue.items, entry), seq: queue.seq + 1}
  end

  @doc "Removes and returns the next item as `{:ok, item, queue}`, or `:empty`."
  @spec pop(t()) :: {:ok, term(), t()} | :empty
  def pop(%__MODULE__{items: []}), do: :empty

  def pop(%__MODULE__{items: [{_priority, _seq, item} | rest]} = queue),
    do: {:ok, item, %{queue | items: rest}}

  @doc "Returns the next item without removing it, or `nil`."
  @spec peek(t()) :: term() | nil
  def peek(%__MODULE__{items: []}), do: nil
  def peek(%__MODULE__{items: [{_priority, _seq, item} | _rest]}), do: item

  @doc "Drains all items in resolution order, returning `{items, empty_queue}`."
  @spec drain(t()) :: {[term()], t()}
  def drain(%__MODULE__{items: items} = queue) do
    {Enum.map(items, fn {_priority, _seq, item} -> item end), %{queue | items: []}}
  end

  @doc "Whether the queue holds no items."
  @spec empty?(t()) :: boolean()
  def empty?(%__MODULE__{items: items}), do: items == []

  @doc "Number of pending items."
  @spec size(t()) :: non_neg_integer()
  def size(%__MODULE__{items: items}), do: length(items)

  defp insert(:lifo, items, entry), do: [entry | items]
  defp insert(:fifo, items, entry), do: items ++ [entry]
  defp insert(:simultaneous, items, entry), do: items ++ [entry]

  defp insert(:priority, items, entry) do
    Enum.sort([entry | items], fn {p1, s1, _}, {p2, s2, _} ->
      p1 > p2 or (p1 == p2 and s1 < s2)
    end)
  end
end
