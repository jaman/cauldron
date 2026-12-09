defmodule Cauldron.Game do
  @moduledoc """
  What a game gives `Cauldron.World` to run: a pure value and the callbacks that change it.

      defmodule MyGame do
        @behaviour Cauldron.Game

        def init(opts), do: ...
        def join(state, player_id, props), do: {:ok, state}
        def leave(state, player_id), do: state
        def handle_input(state, player_id, %{held: held, aim: aim}), do: state
        def step(state, dt), do: state
        def view(state, player_id), do: ...
        def drain_events(state), do: {events, state}
      end

  Every callback is pure. `step/2` is called once per fixed tick with `dt` in seconds;
  `handle_input/3` before the tick for each player whose input changed; `view/2` after it
  for each player, and what it returns is sent to that player; `drain_events/1` after it,
  once, and the events go to every player. Nothing here reads a clock, and a game built
  with the same options and given the same calls in the same order runs identically.

  `join/3`'s `props` are the game's to define. The clients in the `cauldron_2d_*`
  packages pass `:username` (the player's name as a string) and whatever the game's own
  `join_props` callback adds; a game that wants teams, spectators or anything else names
  those props itself and reads them here.

  A world on another machine can follow this one (`Cauldron.World`'s `:follow`),
  running the same calls on its own copy of the state. Three optional callbacks serve it:

    * `export/1` — what of the state a follower starts from, with what the follower's
      machine has of its own (the game's data, its pictures) left out. Default: the
      whole state
    * `restore/1` — the state a follower runs, from what `export/1` gave, filled in
      from this machine. Default: as it came
    * `checksum/1` — what host and follower compare to know their states agree, the
      parts the steps decide. Default: `:erlang.phash2/1` of the whole state

  A world playing with rollback (`Cauldron.World.Rollback`) also reads the optional
  `input_delay/1` after its steps: the frames its own players' input is stamped ahead,
  or `nil` to keep the delay it has. Both worlds run the same state, so both take the
  same delay.
  """

  @type state :: term()
  @type player_id :: term()

  @type event ::
          {:tick, float(), %{optional(player_id()) => input()}}
          | {:input, player_id(), input()}
          | {:decide, player_id(), term()}
          | {:control, :pause | :resume | {:step, pos_integer()}}
          | {:due, term()}
          | {:external, term()}

  @type emitted_event ::
          {:public, term()}
          | {:private, player_id() | [player_id()], term()}
          | term()

  @typedoc """
  A player's input: `Cauldron.Input.state/1`'s map, with what a client adds:

    * `:heading` — from a client looking through an eye, where the player looks, in
      radians with `0` along `+x`, so a game can walk `:up` along it, `:down` against it
      and `:left` and `:right` across it
    * `:options` — the player's game options (`c:Cauldron.Client.Game.options/0`'s keys,
      as the player set them)
    * `:request` — `{number, request}`, the latest request a game menu sent
      (`c:Cauldron.Client.Game.menu_event/3`), numbered so a world acts on each once; `nil`
      before the first
    * `:device` — what the player is pressing: the keyboard or a controller
    * `:keys` — the player's keymap
  """
  @type input :: %{
          required(:held) => MapSet.t(atom()),
          required(:aim) => {number(), number()} | nil,
          optional(:drag) => {number(), number()},
          optional(:strength) => %{atom() => float()},
          optional(:heading) => float(),
          optional(:options) => map(),
          optional(:request) => {non_neg_integer(), term()} | nil,
          optional(:device) => term(),
          optional(:keys) => map()
        }

  @callback init(keyword()) :: state()
  @callback join(state(), player_id(), map()) :: {:ok, state()} | {:error, term()}
  @callback leave(state(), player_id()) :: state()
  @callback handle_input(state(), player_id(), input()) :: state()
  @callback step(state(), float()) :: state()
  @callback handle_event(state(), event()) :: state() | {state(), [emitted_event()]}
  @callback view(state(), player_id()) :: term()
  @callback drain_events(state()) :: {[emitted_event()], state()}
  @callback export(state()) :: term()
  @callback restore(term()) :: state()
  @callback checksum(state()) :: term()

  @callback input_delay(state()) :: pos_integer() | nil

  @optional_callbacks handle_input: 3,
                      step: 2,
                      handle_event: 2,
                      drain_events: 1,
                      export: 1,
                      restore: 1,
                      checksum: 1,
                      input_delay: 1

  @doc """
  Validates that `game` exports either `handle_event/2` or both `step/2` and `handle_input/3`.
  """
  @spec validate!(module()) :: :ok
  def validate!(game) when is_atom(game) do
    Code.ensure_loaded?(game)

    has_fold? = function_exported?(game, :handle_event, 2)
    has_step? = function_exported?(game, :step, 2) and function_exported?(game, :handle_input, 3)

    if has_fold? or has_step? do
      :ok
    else
      raise ArgumentError,
            "#{inspect(game)} must export either handle_event/2 or both step/2 and handle_input/3"
    end
  end

  @doc """
  Applies `event` to `state` using `game.handle_event/2` when exported, or adapts
  `{:input, id, input}` and `{:tick, dt, inputs}` for games exporting `handle_input/3` and `step/2`.
  Returns `{next_state, emitted_events}`.
  """
  @spec apply_event(module(), state(), event()) :: {state(), [emitted_event()]}
  def apply_event(game, state, event) do
    if function_exported?(game, :handle_event, 2) do
      normalize_result(game.handle_event(state, event))
    else
      adapt_event(game, state, event)
    end
  end

  @doc "Drains any buffered events from `state` when `game` exports `drain_events/1`."
  @spec drain(module(), state()) :: {[emitted_event()], state()}
  def drain(game, state) do
    if function_exported?(game, :drain_events, 1),
      do: game.drain_events(state),
      else: {[], state}
  end

  @doc """
  Filters `events` to those visible to `player_id`, unwrapping `{:public, event}` and
  `{:private, recipient, event}` envelopes while dropping private events addressed elsewhere.
  """
  @spec visible_events([emitted_event()], player_id()) :: [term()]
  def visible_events(events, player_id) when is_list(events) do
    Enum.flat_map(events, &recipient_event(&1, player_id))
  end

  defp normalize_result({state, events}) when is_list(events), do: {state, events}
  defp normalize_result(state), do: {state, []}

  defp adapt_event(game, state, {:input, id, input}),
    do: {game.handle_input(state, id, input), []}

  defp adapt_event(game, state, {:tick, dt, inputs}) do
    state =
      Enum.reduce(inputs, state, fn {id, input}, acc ->
        game.handle_input(acc, id, input)
      end)

    {game.step(state, dt), []}
  end

  defp adapt_event(_game, state, _other), do: {state, []}

  defp recipient_event({:public, payload}, _player_id), do: [payload]

  defp recipient_event({:private, recipients, payload}, player_id) when is_list(recipients) do
    if player_id in recipients, do: [payload], else: []
  end

  defp recipient_event({:private, recipient, payload}, player_id) do
    if recipient == player_id, do: [payload], else: []
  end

  defp recipient_event(event, _player_id), do: [event]
end
