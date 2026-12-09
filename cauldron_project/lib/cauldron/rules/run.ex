defmodule Cauldron.Rules.Run do
  @moduledoc """
  What compiled rules call while they run: one pass of a generator, and keeping a
  `later` block until it is due.

      Cauldron.Rules.Run.each(world, Cauldron.Project.World.of_kind(world, Emberwick.Wisp), fn world, wisp -> ... end)
  """

  alias Cauldron.Project.{Trace, World}

  @doc """
  Runs `fun` for each of `things` still alive when its turn comes, threading the world:
  `{world, how many times fun ran to its end}`. A thing destroyed by an earlier pass is
  passed over; each pass is given the thing as it is now.
  """
  @spec each(World.t(), [map()], (World.t(), map() -> {World.t(), non_neg_integer()})) ::
          {World.t(), non_neg_integer()}
  def each(world, things, fun) do
    Enum.reduce(things, {world, 0}, fn thing, {world, matched} ->
      case current(world, thing) do
        nil ->
          {world, matched}

        found ->
          {world, more} = fun.(Trace.pass(world, found), found)
          {world, matched + more}
      end
    end)
  end

  @doc "A value a `later` block keeps: a thing by itself, so it is read again when the block runs."
  @spec capture(term()) :: {:thing, map()} | {:value, term()}
  def capture(%{id: id, kind: _kind, at: _at} = thing) when is_integer(id), do: {:thing, thing}
  def capture(value), do: {:value, value}

  @doc "What `capture/1` kept, as it is now in `world`."
  @spec restore(World.t(), %{atom() => {:thing, map()} | {:value, term()}}) :: %{atom() => term()}
  def restore(world, captured) do
    Map.new(captured, fn
      {name, {:thing, thing}} -> {name, World.reread(world, thing)}
      {name, {:value, value}} -> {name, value}
    end)
  end

  @doc """
  `world` with `module`'s `later` block `index` due `seconds` from now, with what it
  captured. Blocks due at the same time run in the order they were made.
  """
  @spec later(World.t(), number(), module(), non_neg_integer(), map()) :: World.t()
  def later(%World{} = world, seconds, module, index, captured) do
    due = %{due: world.time + seconds, module: module, index: index, captured: captured}
    %{world | schedule: %{world.schedule | later: world.schedule.later ++ [due]}}
  end

  defp current(world, %{id: id}) when is_integer(id), do: World.thing(world, id)
  defp current(_world, other), do: other
end
