defmodule Cauldron.Decisions do
  @moduledoc """
  Open player decisions held as plain data inside a game's state.

  A turn-based or paused game asks one or more players for a structured choice with
  `ask/4` and resolves incoming answers with `answer/3`. Each decision records the
  sequence number it was asked at so stale answers from an earlier state can be rejected.

      decisions =
        Cauldron.Decisions.new()
        |> Cauldron.Decisions.ask(:alice, :play_card, options: [:ace_spades, :two_hearts], since: 3)

      {:ok, :ace_spades, decisions} = Cauldron.Decisions.answer(decisions, :alice, :ace_spades)
  """

  @type player_id :: term()

  @type entry :: %{
          id: pos_integer(),
          kind: term(),
          options: term(),
          since: non_neg_integer(),
          meta: map()
        }

  @type t :: %__MODULE__{
          open: %{player_id() => entry()},
          next: pos_integer()
        }

  defstruct open: %{}, next: 1

  @doc "An empty decision table."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Opens a decision of `kind` for `player`.

  Options:
    * `:options` — the legal answers (a list, `MapSet`, or `:any` for free-form answers). Default `:any`.
    * `:since` — the world sequence number when asked. Default `0`.
    * `:meta` — arbitrary map attached for the client UI. Default `%{}`.
  """
  @spec ask(t(), player_id(), term(), keyword()) :: t()
  def ask(%__MODULE__{} = decisions, player, kind, opts \\ []) do
    entry = %{
      id: decisions.next,
      kind: kind,
      options: Keyword.get(opts, :options, :any),
      since: Keyword.get(opts, :since, 0),
      meta: Keyword.get(opts, :meta, %{})
    }

    %{decisions | open: Map.put(decisions.open, player, entry), next: decisions.next + 1}
  end

  @doc """
  Submits `answer` for `player`.

  If `answer` is a map carrying `:since` (or `"since"`) and `:value`, the sequence is checked
  against the open decision's `:since` before validating the value against `:options`.
  Returns `{:ok, value, decisions}` or `{:error, :no_decision | :stale | :invalid}`.
  """
  @spec answer(t(), player_id(), term()) ::
          {:ok, term(), t()} | {:error, :no_decision | :stale | :invalid}
  def answer(%__MODULE__{} = decisions, player, submission) do
    case Map.fetch(decisions.open, player) do
      :error ->
        {:error, :no_decision}

      {:ok, entry} ->
        resolve(decisions, player, entry, submission)
    end
  end

  @doc "Whether `player` currently has an open decision."
  @spec open?(t(), player_id()) :: boolean()
  def open?(%__MODULE__{open: open}, player), do: Map.has_key?(open, player)

  @doc "Whether any decision is open."
  @spec any_open?(t()) :: boolean()
  def any_open?(%__MODULE__{open: open}), do: map_size(open) > 0

  @doc "The open decision entry for `player`, or `nil`."
  @spec for_player(t(), player_id()) :: entry() | nil
  def for_player(%__MODULE__{open: open}, player), do: Map.get(open, player)

  @doc "The player ids that currently have an open decision."
  @spec open_players(t()) :: [player_id()]
  def open_players(%__MODULE__{open: open}), do: Map.keys(open)

  @doc "Cancels any open decision for `player`."
  @spec cancel(t(), player_id()) :: t()
  def cancel(%__MODULE__{} = decisions, player),
    do: %{decisions | open: Map.delete(decisions.open, player)}

  @doc "Cancels all open decisions."
  @spec cancel_all(t()) :: t()
  def cancel_all(%__MODULE__{} = decisions), do: %{decisions | open: %{}}

  defp resolve(_decisions, _player, entry, %{since: since, value: _value})
       when is_integer(since) and since < entry.since,
       do: {:error, :stale}

  defp resolve(decisions, player, entry, %{since: _since, value: value}),
    do: accept(decisions, player, entry, value)

  defp resolve(decisions, player, entry, value),
    do: accept(decisions, player, entry, value)

  defp accept(decisions, player, entry, value) do
    if valid_option?(entry.options, value) do
      {:ok, value, %{decisions | open: Map.delete(decisions.open, player)}}
    else
      {:error, :invalid}
    end
  end

  defp valid_option?(:any, _value), do: true
  defp valid_option?(%MapSet{} = options, value), do: MapSet.member?(options, value)
  defp valid_option?(options, value) when is_list(options), do: value in options
  defp valid_option?(validator, value) when is_function(validator, 1), do: validator.(value)
  defp valid_option?(_options, _value), do: false
end
