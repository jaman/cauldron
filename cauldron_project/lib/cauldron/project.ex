defmodule Cauldron.Project do
  @moduledoc """
  A project: the game. `use Cauldron.Project` makes the module a `Cauldron.Game` that
  plays its scenes, kinds and rules through `Cauldron.Project.Runtime`, so every
  Cauldron front end runs it.

      defmodule Emberwick do
        use Cauldron.Project, name: "Emberwick", tick: 30, start: Emberwick.Square

        players 1
        action :up, keys: [:up, :w]
        action :down, keys: [:down, :s]
        action :left, keys: [:left, :a]
        action :right, keys: [:right, :d]

        global :warmth, :integer, 0
        art Emberwick.Art
      end

  ## `use Cauldron.Project`

    * `:name` — the game's name. Required
    * `:tick` — ticks a second, or `:on_input` for a world that steps once per input,
      for turn-based games. Default `30`
    * `:start` — the scene it starts in. Required
    * `:seed` — the seed of the world's random numbers. Default `1`

  ## Declarations

    * `players count, options` — how many players a world takes; options `:seats`
      (players on one machine), `:robots` (whether computer players may join)
    * `action name, keys: [key], pad: button` — an input action, its keys and its
      controller button
    * `seat number, keys: [action: key]` — the keys further seat `number` (2 up to
      `players`' `:seats`) plays with on one machine; while it plays they are its own,
      and the first player keeps the rest (`Cauldron.Client.Party`)
    * `collision_layers [layer]` and `meets layer, [layer]` — the collision layers and
      which pairs meet; the matrix is symmetric. A project with none has every shape
      meet every other
    * `global name, type, default, options` — a global, read in rules as `game.name`;
      option `saved: false` leaves it out of saved games
    * `player_global name, type, default` — a global each player has of their own
    * `art module`, `sounds module`, `soundtrack module` — the art (`Cauldron.Art`),
      sound effects (`Cauldron.Sounds`) and music (`Cauldron.Soundtrack`)
    * `credits module` — the people and work the game is made with (`Cauldron.Credits`),
      a page from the title
    * `rules module` — rules run in every scene, before the scene's own
    * `metric name, expression` — a `Cauldron.Ledger` metric, recorded at the end of a
      round
    * `dialogue advance: action, up: action, down: action` — the keys a line of
      dialogue goes on with and a choice moves with; default `:use`, `:up` and `:down`

  Every `Cauldron.Game` callback may be written by hand in the module; the one written
  is used.
  """

  alias Cauldron.Project.{Declare, Runtime, Type, View}

  defmacro __using__(opts) do
    name =
      Keyword.get(opts, :name) || Declare.fail!(__CALLER__, "use Cauldron.Project needs name:")

    start =
      Keyword.get(opts, :start) || Declare.fail!(__CALLER__, "use Cauldron.Project needs start:")

    tick = Keyword.get(opts, :tick, 30)

    Declare.check!(
      tick == :on_input or (is_integer(tick) and tick > 0),
      __CALLER__,
      "tick: is ticks a second or :on_input"
    )

    quote do
      @behaviour Cauldron.Game

      import Cauldron.Project,
        only: [
          players: 1,
          players: 2,
          action: 2,
          seat: 2,
          collision_layers: 1,
          meets: 2,
          global: 3,
          global: 4,
          player_global: 3,
          art: 1,
          sounds: 1,
          soundtrack: 1,
          credits: 1,
          rules: 1,
          metric: 2,
          dialogue: 1,
          physics: 1
        ]

      Module.register_attribute(__MODULE__, :cauldron_actions, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_seats, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_meets, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_globals, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_player_globals, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_rules, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_metrics, accumulate: true)
      @cauldron_name unquote(name)
      @cauldron_start unquote(start)
      @cauldron_tick unquote(tick)
      @cauldron_seed unquote(Keyword.get(opts, :seed, 1))
      @cauldron_players %{count: 1, seats: 1, robots: false}
      @cauldron_layers []
      @cauldron_art nil
      @cauldron_sounds nil
      @cauldron_soundtrack nil
      @cauldron_credits nil
      @cauldron_dialogue %{advance: :use, up: :up, down: :down}
      @cauldron_physics %{gravity: {0.0, 0.0}, iterations: 8}
      @cauldron_app Mix.Project.config()[:app]
      @before_compile Cauldron.Project

      @impl Cauldron.Game
      def init(opts), do: unquote(Runtime).init(__MODULE__, opts)
      @impl Cauldron.Game
      def join(world, id, props), do: unquote(Runtime).join(world, id, props)
      @impl Cauldron.Game
      def leave(world, id), do: unquote(Runtime).leave(world, id)
      @impl Cauldron.Game
      def handle_input(world, id, input), do: unquote(Runtime).input(world, id, input)
      @impl Cauldron.Game
      def step(world, dt), do: unquote(Runtime).step(world, dt)
      @impl Cauldron.Game
      def view(world, id), do: unquote(View).of(world, id)
      @impl Cauldron.Game
      def drain_events(world), do: unquote(Runtime).drain(world)
      @impl Cauldron.Game
      def checksum(world), do: unquote(Runtime).checksum(world)

      defoverridable init: 1,
                     join: 3,
                     leave: 2,
                     handle_input: 3,
                     step: 2,
                     view: 2,
                     drain_events: 1,
                     checksum: 1
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    check_seats!(env)
    metrics = env.module |> Module.get_attribute(:cauldron_metrics) |> Enum.reverse()

    metric_clauses =
      for {name, expression} <- metrics do
        quote do
          def __cauldron_metric__(unquote(name), unquote(Macro.var(:game, nil))),
            do: unquote(expression)
        end
      end

    quote do
      @doc false
      def __cauldron__(:role), do: :project

      @doc false
      unquote_splicing(metric_clauses)
      def __cauldron_metric__(name, _game), do: raise(ArgumentError, "no metric #{inspect(name)}")

      def __cauldron__(:project) do
        %{
          name: @cauldron_name,
          start: @cauldron_start,
          tick: @cauldron_tick,
          tick_rate: if(@cauldron_tick == :on_input, do: 30, else: @cauldron_tick),
          seed: @cauldron_seed,
          players: @cauldron_players,
          actions: Enum.reverse(@cauldron_actions),
          seat_keys:
            Map.new(@cauldron_seats, fn seat ->
              {seat.number,
               Map.new(seat.keys, fn {action, keys} -> {action, List.wrap(keys)} end)}
            end),
          layers: @cauldron_layers,
          meets: Cauldron.Project.matrix(@cauldron_layers, Enum.reverse(@cauldron_meets)),
          globals: Enum.reverse(@cauldron_globals),
          player_globals: Enum.reverse(@cauldron_player_globals),
          art: @cauldron_art,
          sounds: @cauldron_sounds,
          soundtrack: @cauldron_soundtrack,
          credits: @cauldron_credits,
          rules: Enum.reverse(@cauldron_rules),
          metrics: Enum.map(Enum.reverse(@cauldron_metrics), &elem(&1, 0)),
          dialogue: @cauldron_dialogue,
          physics: @cauldron_physics,
          app: @cauldron_app
        }
      end
    end
  end

  @doc """
  How things with mass (`Cauldron.Abilities.HasMass`) move: `gravity` `{x, y}` in tiles a
  second a second (`y` grows downward; default none, for a game seen from above) and
  `iterations`, the impulse passes a tick (default 8).

      physics gravity: {0.0, 30.0}
  """
  defmacro physics(opts) do
    quote do
      @cauldron_physics Map.merge(@cauldron_physics, Map.new(unquote(opts)))
    end
  end

  @doc "How many players a world takes."
  defmacro players(count, opts \\ []) do
    quote do
      @cauldron_players %{
        count: unquote(count),
        seats: Keyword.get(unquote(opts), :seats, 1),
        robots: Keyword.get(unquote(opts), :robots, false)
      }
    end
  end

  @doc "An input action with its keys and controller button."
  defmacro action(name, opts) do
    line = __CALLER__.line

    quote do
      unquote(Declare).check!(
        is_atom(unquote(name)),
        {__ENV__.file, unquote(line)},
        "an action is named by an atom"
      )

      @cauldron_actions %{
        name: unquote(name),
        keys: Keyword.get(unquote(opts), :keys, []),
        pad: Keyword.get(unquote(opts), :pad)
      }
    end
  end

  @doc "The keys further seat `number` plays with on one machine, by action."
  defmacro seat(number, opts) do
    line = __CALLER__.line

    quote do
      @cauldron_seats %{
        number: unquote(number),
        keys: Keyword.get(unquote(opts), :keys, []),
        line: unquote(line)
      }
    end
  end

  @doc "The project's collision layers."
  defmacro collision_layers(names), do: quote(do: @cauldron_layers(unquote(names)))

  @doc "Which layers `layer` meets."
  defmacro meets(layer, others) do
    line = __CALLER__.line

    quote do
      Cauldron.Project.__meets__(
        @cauldron_layers,
        unquote(layer),
        unquote(others),
        {__ENV__.file, unquote(line)}
      )

      @cauldron_meets {unquote(layer), unquote(others)}
    end
  end

  @doc "A global."
  defmacro global(name, type, default, opts \\ []) do
    line = __CALLER__.line

    quote do
      Cauldron.Project.__global__(
        unquote(name),
        unquote(type),
        unquote(default),
        {__ENV__.file, unquote(line)}
      )

      @cauldron_globals %{
        name: unquote(name),
        type: unquote(type),
        default: unquote(default),
        saved: Keyword.get(unquote(opts), :saved, true)
      }
    end
  end

  @doc "A global each player has of their own."
  defmacro player_global(name, type, default) do
    line = __CALLER__.line

    quote do
      Cauldron.Project.__global__(
        unquote(name),
        unquote(type),
        unquote(default),
        {__ENV__.file, unquote(line)}
      )

      @cauldron_player_globals %{
        name: unquote(name),
        type: unquote(type),
        default: unquote(default)
      }
    end
  end

  @doc "The project's art module."
  defmacro art(module), do: quote(do: @cauldron_art(unquote(module)))

  @doc "The project's sound effects module."
  defmacro sounds(module), do: quote(do: @cauldron_sounds(unquote(module)))

  @doc "The project's soundtrack module."
  defmacro soundtrack(module), do: quote(do: @cauldron_soundtrack(unquote(module)))

  @doc "The project's credits module (`Cauldron.Credits`), shown as a page from the title."
  defmacro credits(module), do: quote(do: @cauldron_credits(unquote(module)))

  @doc "A rules module run in every scene."
  defmacro rules(module), do: quote(do: @cauldron_rules(unquote(module)))

  @doc "The keys a line of dialogue goes on with and a choice moves with: `dialogue advance: :use, up: :up, down: :down`, those the defaults."
  defmacro dialogue(keys),
    do: quote(do: @cauldron_dialogue(Map.merge(@cauldron_dialogue, Map.new(unquote(keys)))))

  @doc "A ledger metric recorded at the end of a round: `metric :warmth, game.warmth`."
  defmacro metric(name, expression),
    do: quote(do: @cauldron_metrics({unquote(name), unquote(Macro.escape(expression))}))

  @doc "The symmetric set of layer pairs that meet: `{a, b}` and `{b, a}` for each pair declared."
  @spec matrix([atom()], [{atom(), [atom()]}]) :: MapSet.t({atom(), atom()})
  def matrix(_layers, meets) do
    for {layer, others} <- meets,
        other <- others,
        pair <- [{layer, other}, {other, layer}],
        into: MapSet.new(),
        do: pair
  end

  @doc false
  def __meets__(layers, layer, others, at) do
    for name <- [layer | others],
        do:
          Declare.check!(
            name in layers,
            at,
            "#{inspect(name)} is not one of the collision layers #{inspect(layers)}"
          )
  end

  @doc false
  def __global__(name, type, default, at) do
    Declare.check!(is_atom(name), at, "a global is named by an atom")
    Declare.check!(Type.type?(type), at, "#{inspect(type)} is not a type")

    Declare.check!(
      Type.valid?(type, default),
      at,
      "global #{inspect(name)} is #{Type.describe(type)}, its default is #{inspect(default)}"
    )
  end

  defp check_seats!(env) do
    actions = env.module |> Module.get_attribute(:cauldron_actions) |> Enum.map(& &1.name)
    seats = Module.get_attribute(env.module, :cauldron_players).seats

    for seat <- Module.get_attribute(env.module, :cauldron_seats) do
      at = {env.file, seat.line}
      number = seat.number

      Declare.check!(
        is_integer(number) and number >= 2 and number <= seats,
        at,
        "seat #{inspect(number)}: further seats are numbered 2 up to players' seats: #{seats}"
      )

      Declare.check!(
        Keyword.keyword?(seat.keys) and seat.keys != [],
        at,
        "seat #{number} needs keys: [action: key]"
      )

      for {action, _keys} <- seat.keys,
          do:
            Declare.check!(
              action in actions,
              at,
              "seat #{number}: #{inspect(action)} is not an action"
            )
    end

    :ok
  end
end
