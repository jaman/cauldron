defmodule Lamplight.Game do
  @moduledoc """
  The square at night as a `Cauldron.Game`: players walk it carrying a lantern, and knights
  cross it carrying torches, so there are always lights on the move.

  A player's input may carry `:heading`, the eye's, and then walking is relative to it, as
  the terminal client's first-person view sends it. Pressing one of
  `Lamplight.Settings.actions/0` steps that player's own lighting setting.

  ## Options

  `init/1` takes `:speed`, the tiles a second a player walks, `:wander`, the tiles a second
  a knight walks, `:knights`, how many cross the square, and `:seed`. Each defaults to
  `config :lamplight, Lamplight.Game` where set, and else to `tuning/0`.
  """

  @behaviour Cauldron.Game

  alias Cauldron.Rng
  alias Cauldron2D.Walk
  alias Lamplight.{Art, Legend, Settings}

  @tuning [
    speed: [default: 2.2, doc: "tiles a second a player walks"],
    wander: [default: 1.0, doc: "tiles a second a knight walks"],
    knights: [default: 2, doc: "how many knights cross the square"],
    walk_hold: [default: 0.15, doc: "seconds a mover keeps its walking pose after a step"],
    seed: [default: 20_261_120, doc: "the knights' wanderings"]
  ]

  defstruct players: %{}, walkers: [], rng: nil, elapsed: 0.0, tuning: %{}

  @type t :: %__MODULE__{}

  @doc "The game's tuning, each with its default and what it means."
  @spec tuning() :: keyword(keyword())
  def tuning, do: @tuning

  @impl true
  def init(opts) do
    Art.install()
    Legend.install()
    configured = Application.get_env(:lamplight, __MODULE__, [])

    tuning =
      Map.new(@tuning, fn {key, spec} ->
        {key, Keyword.get(opts, key, Keyword.get(configured, key, spec[:default]))}
      end)

    rng = Rng.new(tuning.seed)

    {walkers, rng} =
      Art.colors()
      |> Enum.drop(1)
      |> Enum.take(tuning.knights)
      |> Enum.map_reduce(rng, &walker/2)

    %__MODULE__{walkers: walkers, rng: rng, tuning: tuning}
  end

  defp walker(color, rng) do
    {place, rng} = somewhere(rng)
    {%{mover: mover(place, color), target: place, wait: 0.0}, rng}
  end

  defp somewhere(rng) do
    {{x, y}, rng} = Rng.pick(rng, Legend.open())
    {{x + 0.5, y + 0.5}, rng}
  end

  defp mover({x, y}, color),
    do: %{x: x, y: y, heading: :math.pi() / 2, color: color, moved_at: nil}

  @impl true
  def join(%__MODULE__{} = game, id, props) do
    player = %{
      id: id,
      name: Map.get(props, :username, "player"),
      mover: mover({3.5, 7.5}, hd(Art.colors())),
      held: MapSet.new(),
      eye: nil,
      push: 1.0,
      settings: %Settings{}
    }

    {:ok, %{game | players: Map.put(game.players, id, player)}}
  end

  @impl true
  def leave(%__MODULE__{} = game, id), do: %{game | players: Map.delete(game.players, id)}

  @impl true
  def handle_input(%__MODULE__{} = game, id, %{held: held} = input) do
    case Map.fetch(game.players, id) do
      {:ok, player} ->
        settings =
          Settings.actions()
          |> Enum.filter(&(MapSet.member?(held, &1) and not MapSet.member?(player.held, &1)))
          |> Enum.reduce(player.settings, &Settings.step(&2, &1))

        updated = %{
          player
          | held: held,
            eye: Map.get(input, :heading),
            push: Walk.strength(input),
            settings: settings
        }

        %{game | players: Map.put(game.players, id, updated)}

      :error ->
        game
    end
  end

  @impl true
  def step(%__MODULE__{} = game, dt) do
    game = %{game | elapsed: game.elapsed + dt}

    game
    |> Map.update!(:players, &Map.new(&1, fn {id, player} -> {id, walked(player, game, dt)} end))
    |> wander(dt)
  end

  defp walked(player, game, dt) do
    case direction(player) do
      {0, 0} ->
        player

      {dx, dy} ->
        step = game.tuning.speed * player.push * dt
        heading = :math.atan2(dy, dx)
        %{player | mover: stride(player.mover, {dx, dy}, step, game.elapsed, heading)}
    end
  end

  defp direction(%{eye: eye, held: held}) when is_float(eye) do
    case Walk.direction(held) do
      {0, 0} -> {0, 0}
      screen -> Walk.relative(screen, eye)
    end
  end

  defp direction(%{held: held}), do: Walk.direction(held)

  defp stride(mover, direction, step, now, heading) do
    case Walk.slide({mover.x, mover.y}, direction, step, &Legend.walkable?/1) do
      {:moved, {x, y}} -> %{mover | x: x, y: y, heading: heading, moved_at: now}
      :blocked -> %{mover | heading: heading}
    end
  end

  defp wander(%__MODULE__{} = game, dt) do
    {walkers, rng} = Enum.map_reduce(game.walkers, game.rng, &step_walker(&1, &2, game, dt))
    %{game | walkers: walkers, rng: rng}
  end

  defp step_walker(%{wait: wait} = walker, rng, _game, dt) when wait > 0,
    do: {%{walker | wait: wait - dt}, rng}

  defp step_walker(%{mover: mover, target: {tx, ty}} = walker, rng, game, dt) do
    {dx, dy} = {tx - mover.x, ty - mover.y}
    distance = :math.sqrt(dx * dx + dy * dy)

    if distance < 0.15 do
      {place, rng} = somewhere(rng)
      {%{walker | target: place, wait: 0.6}, rng}
    else
      step = min(game.tuning.wander * dt, distance)
      moved = stride(mover, {dx, dy}, step, game.elapsed, :math.atan2(dy, dx))
      stuck = moved.x == mover.x and moved.y == mover.y

      {%{walker | mover: moved, target: if(stuck, do: {moved.x, moved.y}, else: {tx, ty})}, rng}
    end
  end

  @impl true
  def view(%__MODULE__{} = game, id) do
    me = Map.get(game.players, id)
    players = Map.values(game.players)

    %{
      me: me && %{name: me.name, mover: me.mover, settings: me.settings},
      movers: Enum.map(game.walkers, & &1.mover) ++ Enum.map(players, & &1.mover),
      torches: Enum.map(game.walkers, &{&1.mover.x, &1.mover.y}),
      lanterns: Enum.map(players, &{&1.mover.x, &1.mover.y}),
      walk_hold: game.tuning.walk_hold,
      elapsed: game.elapsed
    }
  end

  @impl true
  def drain_events(%__MODULE__{} = game), do: {[], game}

  @doc "Whether a mover has stepped within the last `hold` seconds, at `elapsed` seconds in."
  @spec walking?(map(), float(), float()) :: boolean()
  def walking?(%{moved_at: nil}, _elapsed, _hold), do: false
  def walking?(%{moved_at: at}, elapsed, hold), do: elapsed - at < hold
end
