defmodule CauldronNative.LocalNetworkTest do
  use ExUnit.Case, async: true

  alias CauldronNative.Bonjour
  alias CauldronNative.Build.{App, Apple}
  alias CauldronNative.Device.{Answer, Request}

  test "Apple Info.plist emits NSLocalNetworkUsageDescription and NSBonjourServices" do
    app = %App{
      name: "Parlor Tabletop",
      id: "io.github.jaman.parlor",
      release: :parlor_tabletop,
      version: "0.1.0",
      permissions: [
        local_network: "Lets nearby phones join your local game table",
        bonjour: ["_parlor._tcp"]
      ]
    }

    plist = Apple.info_plist(app, :tvos)

    assert String.contains?(plist, "<key>NSLocalNetworkUsageDescription</key>")
    assert String.contains?(plist, "Lets nearby phones join your local game table")
    assert String.contains?(plist, "<key>NSBonjourServices</key>")
    assert String.contains?(plist, "<string>_parlor._tcp</string>")
  end

  test "Bonjour returns :unavailable cleanly outside a native app" do
    assert {:error, :unavailable} =
             Bonjour.advertise(service: "_parlor._tcp", name: "TV", port: 4320)

    assert {:error, :unavailable} = Bonjour.browse("_parlor._tcp")
    assert {:error, :unavailable} = Bonjour.browse("_parlor._tcp", tag: :bonjour)
    assert :ok = Bonjour.stop(:noop)
  end

  test "Device.Answer decodes resolved Bonjour service lists with IP, port, and TXT metadata" do
    payload =
      JSON.encode!(%{
        id: Request.id(:bonjour),
        status: "ok",
        value: %{
          services: [
            %{
              name: "Living Room Apple TV",
              service: "_parlor._tcp.",
              domain: "local.",
              host: "192.168.1.42",
              port: 4322,
              txt: %{"pin" => "ABCD", "v" => "1"}
            }
          ]
        }
      })

    assert {:device, :bonjour,
            {:ok,
             [
               %{
                 name: "Living Room Apple TV",
                 service: "_parlor._tcp.",
                 domain: "local.",
                 host: "192.168.1.42",
                 port: 4322,
                 txt: %{"pin" => "ABCD", "v" => "1"}
               }
             ]}} = Answer.decode(payload)
  end
end
