defmodule CauldronHearth.MixProject do
  use Mix.Project

  @version "0.4.0"
  @source_url "https://github.com/jaman/cauldron"
  @description "Hearth, Cauldron's game editor: a project's Elixir source read as scenes, kinds and rules, changed by operations that patch the source, compiled into the running game."

  def project do
    [
      app: :cauldron_hearth,
      version: @version,
      elixir: "~> 1.18",
      description: @description,
      start_permanent: Mix.env() == :prod,
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      name: "Cauldron Hearth",
      source_url: @source_url,
      package: package(),
      plumb: [readme: :exact],
      docs: [
        main: "readme",
        extras: ["README.md", "CHANGELOG.md"],
        skip_undefined_reference_warnings_on: ["CHANGELOG.md"]
      ]
    ]
  end

  def application do
    [extra_applications: [:logger], mod: {Cauldron.Hearth.Application, []}]
  end

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:sourceror, "~> 1.13"},
      {:file_system, "~> 1.1"},
      {:phoenix_pubsub, "~> 2.1"},
      family(:cauldron_project, "~> 0.4.0", "../cauldron_project", []),
      family(:cauldron_2d_gamemaker, "~> 0.4.0", "../cauldron_2d_gamemaker", []),
      family(:cauldron_3d_scene, "~> 0.4.0", "../cauldron_3d_scene", []),
      family(:cauldron_3d, "~> 0.4.0", "../cauldron_3d", []),
      family(:cauldron_3d_formats, "~> 0.4.0", "../cauldron_3d_formats", []),
      family(:french_curve, "~> 0.2.2", "../../french_curve", override: true)
    ]
  end

  defp family(app, requirement, path, opts) do
    if System.get_env("PLUMB_HEX") == nil and File.dir?(path),
      do: {app, [path: path] ++ opts},
      else: {app, requirement, Keyword.delete(opts, :override)}
  end

  defp package do
    [
      licenses: ["AGPL-3.0-only"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib mix.exs README.md CHANGELOG.md LICENSE COMMERCIAL.md NOTICE)
    ]
  end
end
