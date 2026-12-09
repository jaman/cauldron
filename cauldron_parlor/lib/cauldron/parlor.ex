defmodule Cauldron.Parlor do
  @moduledoc """
  Local-first, living-room multi-device platform for Cauldron.

  Parlor connects a host (`Cauldron.Parlor.Host`) running an authoritative `Cauldron.World`
  to personal devices joining over the local network via QR code (`Cauldron.Parlor.QR`) or a
  pluggable `Cauldron.Parlor.Discovery` adapter. Each device attaches under a role
  (`:table`, `:seat`, `:gm`, `:spectator`) and renders using whichever Cauldron drawer or
  interface the game chooses.
  """

  alias Cauldron.Parlor.Host

  @doc "Starts a local Parlor host; see `Cauldron.Parlor.Host.start_link/1`."
  @spec start_host(keyword()) :: GenServer.on_start()
  defdelegate start_host(opts), to: Host, as: :start_link
end
