defmodule Cauldron.Parlor.Application do
  @moduledoc """
  OTP application supervision tree for `Cauldron.Parlor`.

  Starts the default `Group` process group (`Cauldron.Parlor.Group`) used by
  `Cauldron.Parlor.Host` for lobby/world fan-out and live client presence.
  """

  use Application

  @impl Application
  def start(_type, _args) do
    children = [
      {Group, name: Cauldron.Parlor.Group}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Cauldron.Parlor.Supervisor)
  end
end
