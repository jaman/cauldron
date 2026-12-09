defmodule Cauldron.Hearth.Application do
  @moduledoc "Hearth's processes: the registry, the supervisors of document servers and of seats (`Cauldron.Hearth.Seat`), where the recordings agents start are kept (`Cauldron.Hearth.Mcp`), and the PubSub documents broadcast on."

  use Application

  @impl Application
  def start(_type, _args) do
    children = [
      {Registry, keys: :unique, name: Cauldron.Hearth.Registry},
      {DynamicSupervisor, name: Cauldron.Hearth.Documents, strategy: :one_for_one},
      {DynamicSupervisor, name: Cauldron.Hearth.Seats, strategy: :one_for_one},
      %{
        id: Cauldron.Hearth.Mcp.Recordings,
        start: {Agent, :start_link, [fn -> %{} end, [name: Cauldron.Hearth.Mcp.Recordings]]}
      },
      {Phoenix.PubSub, name: Cauldron.Hearth.PubSub}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Cauldron.Hearth.Supervisor)
  end
end
