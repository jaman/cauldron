defmodule Cauldron.Parlor.Discovery do
  @moduledoc """
  Behaviour for optional local-network discovery of Parlor hosts.

  Platform adapters implement this behaviour using native discovery mechanisms—for example
  Bonjour (`NWListener` / `NWBrowser`) on Apple platforms or `NsdManager` on Android. The
  default implementation (`Cauldron.Parlor.Discovery.None`) is a no-op so QR codes and LAN
  URLs work everywhere without native dependencies.
  """

  @type service_opts :: %{
          required(:service) => String.t(),
          required(:name) => String.t(),
          required(:port) => :inet.port_number(),
          optional(:txt) => %{String.t() => String.t()}
        }

  @type handle :: term()

  @doc "Starts advertising a Parlor host on the local network."
  @callback advertise(service_opts()) :: {:ok, handle()} | {:error, term()}

  @doc "Stops an active advertisement or browse handle."
  @callback stop(handle()) :: :ok

  @doc "Starts browsing for Parlor hosts, delivering `{:parlor_discovery, :found | :lost, map()}` to `owner`."
  @callback browse(String.t(), pid()) :: {:ok, handle()} | {:error, term()}

  @optional_callbacks browse: 2
end
