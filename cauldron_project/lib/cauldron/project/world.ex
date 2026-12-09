defmodule Cauldron.Project.World do
  @moduledoc """
  The value a running project is: its scene and that scene's things, the globals, the
  players, the random numbers, the timers and pending delays, the running sequences and
  motions, the music, and the events waiting for the clients. One `Cauldron.World`
  steps it through `Cauldron.Project.Runtime`.

  Rules see it as `world`, and its globals as `game`. Every action takes it first and
  returns it, with what it gives back as `:result`. Things are maps (`Cauldron.Thing`) kept by id; `things/1` gives them in
  creation order, which is the order rules and abilities run in.

      world = Cauldron.Project.World.new(Emberwick, seed: 7)
      Cauldron.Project.World.of_kind(world, Emberwick.Lantern)
  """

  alias Cauldron.{Rng, Thing}

  @type player :: %{
          id: term(),
          name: String.t(),
          held: MapSet.t(atom()),
          presses: Cauldron.Presses.t(),
          pressed: MapSet.t(atom()),
          released: MapSet.t(atom()),
          aim: {number(), number()} | nil,
          strength: %{atom() => float()},
          joined: non_neg_integer(),
          globals: map()
        }

  @typedoc """
  The rules' timing: the running timers' seconds left (`timers`), each `every` rule's
  seconds to its next run (`every`), the `later` blocks waiting (`later`), and each
  `becomes` rule's last value (`becomes`).
  """
  @type schedule :: %{
          timers: %{atom() => float()},
          every: %{term() => float()},
          later: [map()],
          becomes: %{term() => boolean()}
        }

  @type t :: %__MODULE__{
          project: module(),
          scene: module() | nil,
          tick: non_neg_integer(),
          time: float(),
          dt: float(),
          things: %{Thing.id() => Thing.t()},
          next_id: pos_integer(),
          game: map(),
          players: %{term() => player()},
          rng: Rng.t(),
          schedule: schedule(),
          groups_off: MapSet.t(atom()),
          touching: MapSet.t(term()),
          events: [term()],
          next_scene: nil | {module(), keyword()},
          starting: boolean(),
          signals: [atom()],
          sequences: [map()],
          motions: [map()],
          music: map(),
          screen: %{shown: MapSet.t(atom()), hidden: MapSet.t(atom())},
          camera: map(),
          outcome: map() | nil,
          talk: map() | nil,
          physics: Cauldron2D.Physics.t() | nil,
          effects: map(),
          saving: map(),
          trace: [Cauldron.Project.Trace.entry()] | nil,
          result: term()
        }

  defstruct project: nil,
            scene: nil,
            tick: 0,
            time: 0.0,
            dt: 1 / 30,
            things: %{},
            next_id: 1,
            game: %{},
            players: %{},
            rng: nil,
            schedule: %{timers: %{}, every: %{}, later: [], becomes: %{}},
            groups_off: MapSet.new(),
            touching: MapSet.new(),
            events: [],
            next_scene: nil,
            starting: true,
            signals: [],
            sequences: [],
            motions: [],
            music: %{},
            screen: %{shown: MapSet.new(), hidden: MapSet.new()},
            camera: %{},
            outcome: nil,
            talk: nil,
            physics: nil,
            effects: %{particles: [], emitters: %{}, hold: 0.0, shake: nil},
            saving: %{load: nil, saves: %{}, scores: []},
            trace: nil,
            result: nil

  @doc """
  A world of `project` before its first scene is entered: the globals at their
  defaults and the random numbers seeded with `:seed` (default `1`).
  """
  @spec new(module(), keyword()) :: t()
  def new(project, opts \\ []) do
    declared = project.__cauldron__(:project)

    %__MODULE__{
      project: project,
      dt: 1 / declared.tick_rate,
      game: Map.new(declared.globals, &{&1.name, &1.default}),
      rng: Rng.new(Keyword.get(opts, :seed, 1))
    }
  end

  @doc "Every live thing, in creation order."
  @spec things(t()) :: [Thing.t()]
  def things(%__MODULE__{things: things}),
    do: things |> Map.keys() |> Enum.sort() |> Enum.map(&Map.fetch!(things, &1))

  @doc "The live thing with `id`, or `nil`."
  @spec thing(t(), Thing.id()) :: Thing.t() | nil
  def thing(%__MODULE__{things: things}, id), do: Map.get(things, id)

  @doc "`thing` as it is now in `world`; the map given when it has been destroyed."
  @spec reread(t(), Thing.t()) :: Thing.t()
  def reread(%__MODULE__{things: things}, %{id: id} = thing), do: Map.get(things, id, thing)
  def reread(%__MODULE__{}, other), do: other

  @doc "The live things of `kind` (a kind or a family module), in creation order."
  @spec of_kind(t(), module()) :: [Thing.t()]
  def of_kind(%__MODULE__{} = world, kind),
    do: world |> things() |> Enum.filter(&member?(&1, kind))

  @doc "Whether `thing` is of `kind`, a kind or a family module."
  @spec member?(Thing.t(), module()) :: boolean()
  def member?(%{kind: kind}, kind), do: true
  def member?(%{kind: nil}, _other), do: false
  def member?(%{kind: kind}, other), do: kind in kinds_of(other)

  @doc "The kinds `module` stands for: itself for a kind, its members for a family."
  @spec kinds_of(module()) :: [module()]
  def kinds_of(module) do
    if function_exported?(module, :__cauldron__, 1) and module.__cauldron__(:role) == :family,
      do: module.__cauldron__(:kinds),
      else: [module]
  end

  @doc "`world` with `thing` kept under its id."
  @spec put_thing(t(), Thing.t()) :: t()
  def put_thing(%__MODULE__{} = world, %{id: id} = thing),
    do: %{world | things: Map.put(world.things, id, thing)}

  @doc "`world` with the live thing `id` changed by `fun`; unchanged when it is gone."
  @spec update_thing(t(), Thing.id(), (Thing.t() -> Thing.t())) :: t()
  def update_thing(%__MODULE__{} = world, id, fun) do
    case Map.fetch(world.things, id) do
      {:ok, thing} -> put_thing(world, fun.(thing))
      :error -> world
    end
  end

  @doc "`world` with `event` waiting for the clients."
  @spec event(t(), term()) :: t()
  def event(%__MODULE__{} = world, event), do: %{world | events: [event | world.events]}

  @doc "The players in the order they joined."
  @spec players(t()) :: [player()]
  def players(%__MODULE__{players: players}),
    do: players |> Map.values() |> Enum.sort_by(& &1.joined)

  @doc "The first player to have joined who is still here, or `nil`."
  @spec first_player(t()) :: player() | nil
  def first_player(%__MODULE__{} = world), do: world |> players() |> List.first()

  @doc "A number drawn with the world's random numbers: `fun` takes the generator and returns `{value, generator}`."
  @spec draw(t(), (Rng.t() -> {term(), Rng.t()})) :: {term(), t()}
  def draw(%__MODULE__{rng: rng} = world, fun) do
    {value, rng} = fun.(rng)
    {value, %{world | rng: rng}}
  end
end
