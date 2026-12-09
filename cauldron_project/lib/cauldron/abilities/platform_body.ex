defmodule Cauldron.Abilities.PlatformBody do
  @moduledoc """
  A body that runs and jumps under gravity, landing on solids, solid tiles and one-way
  platforms from above, with coyote time and a jump buffer (`Cauldron2D.Jump`).

      ability Cauldron.Abilities.PlatformBody, speed: 6.0, jump: 14.0

  ## Settings

    * `:speed` — tiles a second it runs. Default `6.0`
    * `:jump` — tiles a second it leaves the ground at. Default `14.0`
    * `:gravity` — tiles a second squared. Default `40.0`
    * `:buffer` — seconds a jump pressed before landing still counts. Default `0.1`
    * `:actions` — `[left: :left, right: :right, jump: :up]`

  Its palette entry `on_ground?/2` tells a rule whether the thing stands on something.
  """

  @behaviour Cauldron.Ability
  use Cauldron.Rules.Palette

  alias Cauldron.Abilities
  alias Cauldron.Project.Movement
  alias Cauldron2D.Jump

  @impl true
  def settings do
    [
      {:speed, :number, 6.0},
      {:jump, :number, 14.0},
      {:gravity, :number, 40.0},
      {:buffer, :number, 0.1},
      {:actions, :any, [left: :left, right: :right, jump: :up]}
    ]
  end

  @impl true
  def start(_thing, settings),
    do:
      settings
      |> Map.new()
      |> Map.merge(%{vx: 0.0, vy: 0.0, grounded?: false, jumping: Jump.new(), buffered: 0.0})

  @impl true
  def step(thing, state, dt, world) do
    input = Abilities.input(world, thing)
    actions = Map.new(state.actions)
    held? = &MapSet.member?(input.held, Map.fetch!(actions, &1))
    run = direction(held?.(:right)) - direction(held?.(:left))
    buffered = buffered(state, MapSet.member?(input.pressed, actions.jump), dt)
    body = %{vy: state.vy, grounded?: state.grounded?}
    {jumping, body, buffered} = jumped(state, body, buffered)
    body = Jump.fall(body, held?.(:jump), state.gravity, dt)
    vx = run * state.speed
    {moved, blocked} = Movement.move(world, thing, {vx * dt, body.vy * dt})
    vy = if blocked.y != nil, do: 0.0, else: body.vy
    grounded? = grounded?(world, moved, blocked, body)
    jumping = Jump.step(jumping, %{body | grounded?: grounded?, vy: vy}, dt)

    {headed(moved, run),
     %{state | vx: vx, vy: vy, grounded?: grounded?, jumping: jumping, buffered: buffered}}
  end

  @doc "Whether `thing` stands on something."
  @palette :condition
  @spec on_ground?(Cauldron.Project.World.t(), map()) :: boolean()
  def on_ground?(_world, thing),
    do: get_in(thing, [:abilities, :platform_body, :grounded?]) == true

  defp direction(true), do: 1
  defp direction(false), do: 0

  defp buffered(state, true, _dt), do: state.buffer
  defp buffered(state, false, dt), do: max(0.0, state.buffered - dt)

  defp jumped(state, body, buffered) do
    if buffered > 0 and Jump.ready?(state.jumping, body) do
      {jumping, body} = Jump.launch(state.jumping, body, state.jump)
      {jumping, body, 0.0}
    else
      {state.jumping, body, buffered}
    end
  end

  defp grounded?(world, moved, %{y: nil}, _body), do: Movement.grounded?(world, moved)
  defp grounded?(_world, _moved, _blocked, body), do: body.vy >= 0

  defp headed(moved, 0), do: moved
  defp headed(moved, run) when run > 0, do: %{moved | heading: 0.0}
  defp headed(moved, _run), do: %{moved | heading: :math.pi()}
end
