defmodule CauldronProject.MixProject do
  use Mix.Project

  @version "0.4.0"
  @source_url "https://github.com/jaman/cauldron"
  @description "Cauldron games written as modules: kinds, scenes, rules, art, tiles, screens, sound and music, and the runtime that plays them."

  def project do
    [
      app: :cauldron_project,
      version: @version,
      elixir: "~> 1.18",
      description: @description,
      start_permanent: Mix.env() == :prod,
      elixirc_options: [warnings_as_errors: true],
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      name: "Cauldron Project",
      source_url: @source_url,
      package: package(),
      plumb: [readme: :exact],
      docs: docs()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      family(:cauldron_core, "~> 0.4.0", "../cauldron_core", []),
      family(:cauldron_2d, "~> 0.4.0", "../cauldron_2d", []),
      family(:cauldron_2d_easel, "~> 0.4.0", "../cauldron_2d_easel", []),
      family(:cauldron_3d_scene, "~> 0.4.0", "../cauldron_3d_scene", optional: true),
      family(:cauldron_3d, "~> 0.4.0", "../cauldron_3d", optional: true),
      family(:cauldron_3d_formats, "~> 0.4.0", "../cauldron_3d_formats", optional: true),
      family(:tuning_fork_composer, "~> 0.1.15", "../../tuning_fork/tuning_fork_composer", []),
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
      files: ~w(lib mix.exs .formatter.exs README.md CHANGELOG.md LICENSE COMMERCIAL.md)
    ]
  end

  defp docs do
    [
      main: "readme",
      skip_undefined_reference_warnings_on: ["CHANGELOG.md"],
      source_ref: "v#{@version}",
      source_url_pattern: "#{@source_url}/blob/v#{@version}/cauldron_project/%{path}#L%{line}",
      extras: ["README.md", "CHANGELOG.md"],
      groups_for_modules: [
        "The project": [Cauldron.Project, Cauldron.Project.Client, Cauldron.Project.Type],
        "Things and scenes": [Cauldron.Kind, Cauldron.Family, Cauldron.Scene, Cauldron.Thing],
        Rules: [~r/^Cauldron\.Rules/],
        Abilities: [Cauldron.Ability, ~r/^Cauldron\.Abilities\./],
        Content: [Cauldron.Art, Cauldron.Tiles, Cauldron.Table, Cauldron.Talk],
        "Story and time": [Cauldron.Sequence, Cauldron.Motion],
        Screens: [Cauldron.Screen],
        "Sound and music": [Cauldron.Sounds, Cauldron.Song, Cauldron.Soundtrack],
        Runtime: [~r/^Cauldron\.Project\./]
      ]
    ]
  end
end
