defmodule Cauldron.Parlor.Discovery.None do
  @moduledoc """
  No-op discovery adapter used when no OS-level mDNS/Bonjour bridge is configured.
  QR codes and direct LAN URLs remain fully functional.
  """

  @behaviour Cauldron.Parlor.Discovery

  @impl true
  def advertise(_opts), do: {:ok, :noop}

  @impl true
  def stop(_handle), do: :ok

  @impl true
  def browse(_service, _owner), do: {:ok, :noop}
end
