defmodule ParlorTabletop.MixProject do
  use Mix.Project

  @version "0.1.0"

  def project do
    [
      app: :parlor_tabletop,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      elixirc_options: [warnings_as_errors: true],
      releases: [parlor_tabletop: [include_erts: false, strip_beams: true]],
      cauldron_native: [
        name: "Parlor Tabletop",
        id: "io.github.jaman.parlor.tabletop",
        orientation: :landscape,
        permissions: [
          local_network: "Lets nearby phones and tablets join your local game table.",
          bonjour: ["_parlor._tcp"]
        ]
      ],
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:logger, :crypto]]
  end

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:cauldron_core, path: "../../../cauldron_core"},
      {:cauldron_net, path: "../../../cauldron_net"},
      {:cauldron_2d, path: "../../../cauldron_2d"},
      {:cauldron_2d_net, path: "../../../cauldron_2d_net"},
      {:cauldron_3d_scene, path: "../../../cauldron_3d_scene"},
      {:cauldron_parlor, path: "../../../cauldron_parlor"},
      {:french_curve, path: "../../../../french_curve", override: true},
      {:gamepad, path: "../../../../gamepad"},
      {:tuning_fork, path: "../../../../tuning_fork/tuning_fork"}
    ]
  end
end
