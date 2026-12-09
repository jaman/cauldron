defmodule Cauldron.World.History do
  @moduledoc """
  The last few hundred game states a `Cauldron.World` kept, one after each step, and the
  joins and leaves since the oldest of them, for `Cauldron.World.rewind/2`.

  States share structure, so keeping a few hundred costs little more than the changes
  between them.

      history = Cauldron.World.History.new(600)
      history = Cauldron.World.History.push(history, 1, state)
      {:ok, state} = Cauldron.World.History.fetch(history, 1)

  A state kept at step `n` is the state after `n` steps, its events taken out (they went
  to the players with that step's frame); a join or leave logged at step `n` happened
  after it.
  """

  @type action :: {:join, term(), map()} | {:leave, term()}
  @type t :: %__MODULE__{
          size: pos_integer(),
          states: :queue.queue({non_neg_integer(), term()}),
          count: non_neg_integer(),
          presence: [{non_neg_integer(), action()}]
        }

  @enforce_keys [:size]
  defstruct [:size, states: :queue.new(), count: 0, presence: []]

  @doc "A history keeping the last `size` states, or `nil` for a `size` of `0`."
  @spec new(non_neg_integer()) :: t() | nil
  def new(0), do: nil
  def new(size) when is_integer(size) and size > 0, do: %__MODULE__{size: size}

  @doc "`history` with `state` kept as the state after `step` steps, the oldest dropped past its size."
  @spec push(t() | nil, non_neg_integer(), term()) :: t() | nil
  def push(nil, _step, _state), do: nil

  def push(%__MODULE__{} = history, step, state) do
    states = :queue.in({step, state}, history.states)

    if history.count < history.size,
      do: %{history | states: states, count: history.count + 1},
      else: trimmed(%{history | states: :queue.drop(states)})
  end

  @doc "`history` with a join or leave logged at `step`."
  @spec log(t() | nil, non_neg_integer(), action()) :: t() | nil
  def log(nil, _step, _action), do: nil

  def log(%__MODULE__{} = history, step, action),
    do: %{history | presence: history.presence ++ [{step, action}]}

  @doc "The oldest and newest steps kept, or `nil` when none is."
  @spec span(t() | nil) :: {non_neg_integer(), non_neg_integer()} | nil
  def span(nil), do: nil

  def span(%__MODULE__{states: states}) do
    case {:queue.peek(states), :queue.peek_r(states)} do
      {{:value, {oldest, _}}, {:value, {newest, _}}} -> {oldest, newest}
      _empty -> nil
    end
  end

  @doc "`fun` applied to each kept state, oldest first: `[{step, result}]`."
  @spec map(t() | nil, (term() -> result)) :: [{non_neg_integer(), result}] when result: term()
  def map(nil, _fun), do: []

  def map(%__MODULE__{states: states}, fun),
    do: for({step, state} <- :queue.to_list(states), do: {step, fun.(state)})

  @doc "The state kept at `step`, or `:error`."
  @spec fetch(t() | nil, non_neg_integer()) :: {:ok, term()} | :error
  def fetch(nil, _step), do: :error

  def fetch(%__MODULE__{states: states}, step) do
    case Enum.find(:queue.to_list(states), &(elem(&1, 0) == step)) do
      {^step, state} -> {:ok, state}
      nil -> :error
    end
  end

  @doc "`history` with nothing after `step`, and the joins and leaves it held from `step` on, oldest first."
  @spec cut(t(), non_neg_integer()) :: {t(), [action()]}
  def cut(%__MODULE__{} = history, step) do
    kept = Enum.filter(:queue.to_list(history.states), &(elem(&1, 0) <= step))
    {before, later} = Enum.split_with(history.presence, &(elem(&1, 0) < step))

    {%{history | states: :queue.from_list(kept), count: length(kept), presence: before},
     Enum.map(later, &elem(&1, 1))}
  end

  defp trimmed(history) do
    case :queue.peek(history.states) do
      {:value, {oldest, _}} ->
        %{history | presence: Enum.drop_while(history.presence, &(elem(&1, 0) < oldest))}

      :empty ->
        history
    end
  end
end
