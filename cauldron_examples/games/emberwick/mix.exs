defmodule Emberwick.MixProject do
  use Mix.Project

  def project do
    [
      app: :emberwick,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_options: [warnings_as_errors: true],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:cauldron_project, path: "../../../cauldron_project"},
      {:cauldron_3d_scene, path: "../../../cauldron_3d_scene"},
      {:cauldron_3d, path: "../../../cauldron_3d"},
      {:cauldron_3d_formats, path: "../../../cauldron_3d_formats"},
      {:cauldron_2d_drafter, path: "../../../cauldron_2d_drafter"},
      {:cauldron_net, path: "../../../cauldron_net"},
      {:cauldron_2d_net, path: "../../../cauldron_2d_net"},
      {:cauldron_2d_wx, path: "../../../cauldron_2d_wx"},
      {:phoenix, "~> 1.8"},
      {:jason, "~> 1.4"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:cauldron_3d_net, path: "../../../cauldron_3d_net"}
    ]
  end
end
