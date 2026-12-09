defmodule Cauldron.Hearth.Seat do
  @moduledoc """
  A player in a running world with no screen: it joins the world under an id, holds the
  actions it is told to, and is sent no frames. An agent plays the game through one.

      {:ok, _pid} = Cauldron.Hearth.Seat.start(world, "agent", %{username: "agent"})
      :ok = Cauldron.Hearth.Seat.hold(world, "agent", [:right, :use])
      ["agent"] = Cauldron.Hearth.Seat.seated(world)
      :ok = Cauldron.Hearth.Seat.stop(world, "agent")

  A seat leaves the world when it stops, and stops when the world does. Seats run under
  `Cauldron.Hearth.Seats`.
  """

  use GenServer

  @doc "Seats a player `id` with `props` in `world`; `{:error, reason}` when the world refuses it."
  @spec start(pid(), term(), map()) :: {:ok, pid()} | {:error, term()}
  def start(world, id, props) do
    case DynamicSupervisor.start_child(Cauldron.Hearth.Seats, {__MODULE__, {world, id, props}}) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Makes seat `id` in `world` hold `actions` from the next tick on, and nothing else."
  @spec hold(pid(), term(), [atom()]) :: :ok | {:error, :not_seated}
  def hold(world, id, actions) do
    GenServer.call(name(world, id), {:hold, actions})
  catch
    :exit, {:noproc, _call} -> {:error, :not_seated}
  end

  @doc "Takes seat `id` out of `world`."
  @spec stop(pid(), term()) :: :ok | {:error, :not_seated}
  def stop(world, id) do
    case Registry.lookup(Cauldron.Hearth.Registry, {:seat, world, id}) do
      [{pid, _value}] -> DynamicSupervisor.terminate_child(Cauldron.Hearth.Seats, pid)
      [] -> {:error, :not_seated}
    end
  end

  @doc "The ids of the seats in `world`."
  @spec seated(pid()) :: [term()]
  def seated(world) do
    Registry.select(Cauldron.Hearth.Registry, [{{{:seat, world, :"$1"}, :_, :_}, [], [:"$1"]}])
  end

  @doc false
  def child_spec({world, id, props}) do
    %{
      id: {__MODULE__, world, id},
      start: {GenServer, :start_link, [__MODULE__, {world, id, props}, [name: name(world, id)]]},
      restart: :temporary
    }
  end

  @impl GenServer
  def init({world, id, props}) do
    Process.flag(:trap_exit, true)
    Process.monitor(world)

    case Cauldron.Player.join(world, id, props, frames: false) do
      :ok -> {:ok, %{world: world, id: id}}
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl GenServer
  def handle_call({:hold, actions}, _from, state) do
    Cauldron.Player.input(state.world, state.id, %{held: MapSet.new(actions), aim: nil})
    {:reply, :ok, state}
  end

  @impl GenServer
  def handle_info({:DOWN, _ref, :process, world, _reason}, %{world: world} = state),
    do: {:stop, :normal, state}

  def handle_info(_message, state), do: {:noreply, state}

  @impl GenServer
  def terminate(_reason, state) do
    if Process.alive?(state.world), do: Cauldron.Player.leave(state.world, state.id)
    :ok
  end

  defp name(world, id), do: {:via, Registry, {Cauldron.Hearth.Registry, {:seat, world, id}}}
end
