defmodule CauldronNative.Bonjour do
  @moduledoc """
  Local-network Bonjour/mDNS advertisement and browsing through the native shell
  (`Network.framework` on Apple platforms, `NsdManager` on Android).

  When running outside a native mobile/TV app (`CauldronNative.available?/0` is `false`),
  calls return `{:error, :unavailable}`.
  """

  alias CauldronNative.Device.Request

  @doc """
  Starts advertising a local service (e.g. `"_parlor._tcp"`) on `port`.
  Options: `:service` (required), `:name` (required), `:port` (required), `:txt` (map, optional).
  """
  @spec advertise(map() | keyword()) :: {:ok, reference()} | {:error, :unavailable}
  def advertise(opts) when is_list(opts), do: opts |> Map.new() |> advertise()

  def advertise(%{service: service, name: name, port: port} = opts) do
    if CauldronNative.available?() do
      ref = make_ref()

      Request.send({:bonjour_advertise, ref}, "bonjour_advertise", %{
        service: service,
        name: name,
        port: port,
        txt: Map.get(opts, :txt, %{})
      })

      {:ok, ref}
    else
      {:error, :unavailable}
    end
  end

  @doc """
  Starts browsing for `service` on the local network.

  Resolved services arrive at the subscribed app process as
  `{:device, tag, {:ok, [%{name: ..., service: ..., domain: ..., host: ..., port: ..., txt: ...}]}}`,
  where `tag` defaults to `{:bonjour_browse, ref}` (or a custom `:tag` option).
  """
  @spec browse(String.t(), keyword()) :: {:ok, reference()} | {:error, :unavailable}
  def browse(service, opts \\ []) when is_binary(service) and is_list(opts) do
    if CauldronNative.available?() do
      ref = make_ref()
      tag = Keyword.get(opts, :tag, {:bonjour_browse, ref})
      Request.send(tag, "bonjour_browse", %{service: service})
      {:ok, ref}
    else
      {:error, :unavailable}
    end
  end

  @doc "Stops all active Bonjour advertisements or browsing."
  @spec stop(term()) :: :ok
  def stop(_handle) do
    if CauldronNative.available?() do
      Request.send(:bonjour_stop, "bonjour_stop", %{})
    end

    :ok
  end
end
