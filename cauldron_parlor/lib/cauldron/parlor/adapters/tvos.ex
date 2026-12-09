defmodule Cauldron.Parlor.Adapters.TvOS do
  @moduledoc """
  First concrete host adapter for Parlor: Apple TV (`tvos`).

  Sits cleanly on top of `Cauldron.Parlor.HostAdapter` and `Cauldron.Parlor.Discovery` so
  Apple TV–specific details—standalone bot-fill defaults for App Review, Siri Remote input
  mapping onto abstract lobby actions, and native Bonjour advertisement via
  `CauldronNative.Bonjour`—stay strictly out of Parlor's platform-agnostic core.
  """

  @behaviour Cauldron.Parlor.HostAdapter
  @behaviour Cauldron.Parlor.Discovery

  @compile {:no_warn_undefined, [CauldronNative, CauldronNative.Bonjour]}

  alias Cauldron.Parlor.HostAdapter
  alias Cauldron.Parlor.HostAdapter.Default

  @impl Cauldron.Parlor.HostAdapter
  def lan_addresses, do: Default.lan_addresses()

  @impl Cauldron.Parlor.HostAdapter
  def host_name, do: Default.host_name()

  @impl Cauldron.Parlor.HostAdapter
  def discovery, do: __MODULE__

  @impl Cauldron.Parlor.HostAdapter
  def default_standalone?, do: true

  @impl Cauldron.Parlor.HostAdapter
  def capabilities, do: HostAdapter.default_capabilities(:tvos)

  @impl Cauldron.Parlor.Discovery
  def advertise(opts) do
    if bonjour_available?() do
      CauldronNative.Bonjour.advertise(opts)
    else
      {:ok, :noop}
    end
  end

  @impl Cauldron.Parlor.Discovery
  def stop(handle) do
    if bonjour_available?() do
      CauldronNative.Bonjour.stop(handle)
    else
      :ok
    end
  end

  @doc """
  Maps Siri Remote / `Gamepad.Wire` events onto `Cauldron.Parlor.Lobby`'s abstract
  navigation actions (`:up`, `:down`, `:left`, `:right`, `:confirm`, `:back`, `:menu`).
  """
  @spec map_remote_event(map()) :: Cauldron.Parlor.Lobby.action() | nil
  def map_remote_event(%{type: :button, pressed: true, button: button}), do: button_action(button)
  def map_remote_event(%{type: :key, pressed: true, key: key}), do: key_action(key)
  def map_remote_event(_other), do: nil

  defp button_action(:dpad_up), do: :up
  defp button_action(:dpad_down), do: :down
  defp button_action(:dpad_left), do: :left
  defp button_action(:dpad_right), do: :right
  defp button_action(:south), do: :confirm
  defp button_action(:a), do: :confirm
  defp button_action(:east), do: :back
  defp button_action(:b), do: :back
  defp button_action(:menu), do: :menu
  defp button_action(:start), do: :menu
  defp button_action(_other), do: nil

  defp key_action(:up), do: :up
  defp key_action(:down), do: :down
  defp key_action(:left), do: :left
  defp key_action(:right), do: :right
  defp key_action(:enter), do: :confirm
  defp key_action(:escape), do: :back
  defp key_action(:menu), do: :menu
  defp key_action(_other), do: nil

  defp bonjour_available? do
    Code.ensure_loaded?(CauldronNative.Bonjour) and
      Code.ensure_loaded?(CauldronNative) and
      CauldronNative.available?()
  end
end
