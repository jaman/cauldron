defmodule Cauldron.Parlor.HostAdapter do
  @moduledoc """
  Behaviour isolating host-platform specifics from Parlor's base runtime.

  Any server target (Apple TV, macOS, Linux, Android TV, iPad, or a headless box) supplies an
  adapter implementing these callbacks; `Cauldron.Parlor.HostAdapter.Default` provides a pure
  BEAM baseline using `:inet.getifaddrs/0`.
  """

  @type platform :: :tvos | :android_tv | :desktop | :browser
  @type input_mode :: :remote | :gamepad | :keyboard | :pointer
  @type capabilities :: %{
          platform: platform(),
          input_modes: [input_mode()],
          show_lan_badge?: boolean(),
          show_keyboard_hints?: boolean(),
          show_local_test_tab?: boolean()
        }

  @doc "Preferred local network IPv4 addresses (as strings), ordered best-first."
  @callback lan_addresses() :: [String.t()]

  @doc "Human-readable name for this host shown in discovery and lobby screens."
  @callback host_name() :: String.t()

  @doc "Discovery module paired with this host platform."
  @callback discovery() :: module()

  @doc "Whether the host should enable solo/bot fallback controls by default (e.g. for TV app stores)."
  @callback default_standalone?() :: boolean()

  @doc "Host platform and UI capability flags (input modes, keyboard hints, LAN/test chrome)."
  @callback capabilities() :: capabilities()

  @optional_callbacks [capabilities: 0]

  @doc "Returns resolved capabilities for `adapter`, falling back to browser/desktop defaults."
  @spec capabilities_for(module()) :: capabilities()
  def capabilities_for(adapter) do
    if Code.ensure_loaded?(adapter) and function_exported?(adapter, :capabilities, 0) do
      adapter.capabilities()
    else
      default_capabilities(:browser)
    end
  end

  @doc "Canonical capability preset for a given `platform` atom."
  @spec default_capabilities(platform()) :: capabilities()
  def default_capabilities(:tvos) do
    %{
      platform: :tvos,
      input_modes: [:remote, :gamepad],
      show_lan_badge?: false,
      show_keyboard_hints?: false,
      show_local_test_tab?: false
    }
  end

  def default_capabilities(:android_tv) do
    %{
      platform: :android_tv,
      input_modes: [:remote, :gamepad],
      show_lan_badge?: false,
      show_keyboard_hints?: false,
      show_local_test_tab?: false
    }
  end

  def default_capabilities(:desktop) do
    %{
      platform: :desktop,
      input_modes: [:keyboard, :pointer, :gamepad],
      show_lan_badge?: true,
      show_keyboard_hints?: true,
      show_local_test_tab?: true
    }
  end

  def default_capabilities(_browser) do
    %{
      platform: :browser,
      input_modes: [:keyboard, :pointer, :gamepad],
      show_lan_badge?: true,
      show_keyboard_hints?: true,
      show_local_test_tab?: true
    }
  end
end
