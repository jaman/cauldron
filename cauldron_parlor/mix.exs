defmodule Cauldron.Parlor.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/jaman/cauldron"
  @description "Local-first living-room multi-device platform for Cauldron: host/seat routing, QR & pluggable LAN discovery, input-agnostic lobby scaffold, and composable tabletop helpers."

  def project do
    [
      app: :cauldron_parlor,
      version: @version,
      description: @description,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      name: "Cauldron.Parlor",
      source_url: @source_url
    ]
  end

  def application do
    [
      mod: {Cauldron.Parlor.Application, []},
      extra_applications: [:logger, :crypto]
    ]
  end

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      family(:cauldron_core, "~> 0.4.0", "../cauldron_core", []),
      family(:cauldron_net, "~> 0.4.0", "../cauldron_net", []),
      family(:cauldron_2d, "~> 0.4.0", "../cauldron_2d", []),
      family(:cauldron_2d_net, "~> 0.4.0", "../cauldron_2d_net", []),
      family(:cauldron_3d_scene, "~> 0.4.0", "../cauldron_3d_scene", []),
      family(:french_curve, "~> 0.2.2", "../../french_curve", override: true),
      family(:gamepad, "~> 0.1.1", "../../gamepad", []),
      family(:tuning_fork, "~> 0.1.15", "../../tuning_fork/tuning_fork", []),
      {:phoenix, "~> 1.8"},
      {:bandit, "~> 1.13"},
      {:group, "~> 0.3.2"},
      {:jason, "~> 1.4"}
    ]
  end

  defp family(app, requirement, path, opts) do
    if System.get_env("PLUMB_HEX") == nil and File.dir?(path),
      do: {app, [path: path] ++ opts},
      else: {app, requirement, Keyword.delete(opts, :override)}
  end
end
