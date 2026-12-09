defmodule Cauldron.Parlor.HostAdapter.Default do
  @moduledoc """
  Pure-BEAM default `Cauldron.Parlor.HostAdapter` using `:inet.getifaddrs/0` and
  `Cauldron.Parlor.Discovery.None`.
  """

  @behaviour Cauldron.Parlor.HostAdapter

  alias Cauldron.Parlor.Discovery.None
  alias Cauldron.Parlor.HostAdapter

  @impl true
  def lan_addresses do
    case :inet.getifaddrs() do
      {:ok, interfaces} ->
        interfaces
        |> Enum.flat_map(&ipv4_addrs/1)
        |> Enum.sort_by(&address_rank/1)
        |> Enum.map(&to_string(:inet.ntoa(&1)))
        |> Enum.uniq()

      {:error, _reason} ->
        ["127.0.0.1"]
    end
  end

  @impl true
  def host_name do
    case :inet.gethostname() do
      {:ok, name} -> to_string(name)
      _other -> "Parlor Host"
    end
  end

  @impl true
  def discovery, do: None

  @impl true
  def default_standalone?, do: false

  @impl true
  def capabilities, do: HostAdapter.default_capabilities(:browser)

  defp ipv4_addrs({_name, opts}) do
    flags = Keyword.get(opts, :flags, [])

    if :up in flags and :running in flags and :loopback not in flags do
      for {:addr, {a, b, c, d}} <- opts, not link_local?(a, b), do: {a, b, c, d}
    else
      []
    end
  end

  defp link_local?(169, 254), do: true
  defp link_local?(_a, _b), do: false

  defp address_rank({192, 168, _c, _d}), do: 0
  defp address_rank({10, _b, _c, _d}), do: 1
  defp address_rank({172, b, _c, _d}) when b in 16..31, do: 2
  defp address_rank(_other), do: 3
end
