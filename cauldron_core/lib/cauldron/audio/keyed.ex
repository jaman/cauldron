defmodule Cauldron.Audio.Keyed do
  @moduledoc """
  A sound event under a key, as `Cauldron.Audio.keyed/4`, `moved/2` and `stopped/2`
  build it for `Cauldron.Audio.play/2`.

    * `:play` — sound `name` under `key`, at `at`, replacing whatever sounds under `key`;
      with `loop` `true`, round and round until stopped
    * `:move` — the sound under `key` is now at `at`
    * `:stop` — let the sound under `key` go over `fade` seconds
    * `:stream` — the next block of a continuous source under `key`: `name` is `{pcm, rate}`,
      mono signed 16-bit little-endian samples at `rate`; blocks under one key play back to
      back whenever they arrive

  `at` is `{x, y}` against the listener, `nil` for full level centered, or
  `{:level, gain, pan}` for a level the game works out itself. With `music` `true` the
  music level scales it instead of the effects level. `bus` puts it on a bus
  (`:effects`, `:voice` or `:ambience`) over the one the sound table gives.
  """

  @type position :: {number(), number()} | {:level, number(), number()} | nil
  @type t :: %__MODULE__{
          action: :play | :move | :stop | :stream,
          key: term(),
          name: term(),
          at: position(),
          fade: float(),
          loop: boolean(),
          music: boolean(),
          bus: Cauldron.Audio.Buses.bus() | nil
        }

  @enforce_keys [:action, :key]
  defstruct [:action, :key, :name, :at, :bus, fade: 0.05, loop: false, music: false]
end
