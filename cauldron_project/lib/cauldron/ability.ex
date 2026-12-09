defmodule Cauldron.Ability do
  @moduledoc """
  An ability: movement or logic with settings that a kind takes on, as
  `ability Cauldron.Abilities.Walks, speed: 4.0`.

      defmodule Emberwick.Flickers do
        @behaviour Cauldron.Ability

        @impl true
        def settings, do: [{:every, :number, 0.2}]

        @impl true
        def start(_thing, settings), do: %{every: settings[:every], left: settings[:every]}

        @impl true
        def step(thing, state, dt, _world) do
          left = state.left - dt
          if left > 0, do: {thing, %{state | left: left}}, else: {%{thing | frame: rem(thing.frame + 1, 2)}, %{state | left: state.every}}
        end
      end

  `settings/0` lists the settings with their `Cauldron.Project.Type` and default. A
  kind's `ability` line gives some of them, and a thing's line may give more under the
  ability's short name (`walks: [speed: 6.0]`). `start/2` makes the ability's state
  from the thing when it is made and the settings, and `step/4` advances the thing and
  that state each tick, in the kind's order. The state lives in the thing, under
  `thing.abilities[short_name]`, so it saves and replays with the world.

  An ability that changes more of the world than its thing — making things, playing
  sounds — gives `act/3`, called after its step with the world, the thing as stepped and
  its state, and returning the world.

  An ability may also be a palette module (`Cauldron.Rules.Palette`): its entries are
  offered to every rule, such as `on_ground?/2` for a platform body.
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Project.World

  @callback settings() :: [{atom(), Cauldron.Project.Type.t(), term()}]
  @callback start(Cauldron.Thing.t(), keyword()) :: term()
  @callback step(Cauldron.Thing.t(), term(), float(), World.t()) :: {Cauldron.Thing.t(), term()}
  @callback act(World.t(), Cauldron.Thing.t(), term()) :: World.t()

  @optional_callbacks act: 3

  @doc "The settings of `ability` for a thing: the defaults, then `given`."
  @spec settings(module(), keyword()) :: keyword()
  def settings(ability, given) do
    defaults = for {name, _type, default} <- ability.settings(), do: {name, default}
    Keyword.merge(defaults, given)
  end

  @doc "The short name an ability's state and a thing line's settings go under."
  @spec name(module()) :: atom()
  def name(ability), do: Declare.short_name(ability)
end
