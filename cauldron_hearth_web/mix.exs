defmodule CauldronHearthWeb.MixProject do
  use Mix.Project

  @version "0.5.0"
  @source_url "https://github.com/jaman/cauldron"
  @description "Hearth, Cauldron's game editor, in a browser: the project tree, scene viewport, rules sheet, inspector, code pane and play pane over a game's own source."

  def project do
    [
      app: :cauldron_hearth_web,
      version: @version,
      elixir: "~> 1.18",
      description: @description,
      start_permanent: Mix.env() == :prod,
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      aliases: aliases(),
      name: "Cauldron Hearth Web",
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
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:esbuild, "~> 0.10", only: :dev, runtime: false},
      {:phoenix, "~> 1.8"},
      {:phoenix_live_view, "~> 1.1"},
      {:phoenix_html, "~> 4.2"},
      {:bandit, "~> 1.6"},
      {:jason, "~> 1.4"},
      family(:cauldron_hearth, "~> 0.5.0", "../cauldron_hearth", []),
      family(:cauldron_2d_net, "~> 0.5.0", "../cauldron_2d_net", []),
      family(:cauldron_2d_drafter, "~> 0.5.0", "../cauldron_2d_drafter", []),
      family(:cauldron_3d_net, "~> 0.5.0", "../cauldron_3d_net", []),
      family(:french_curve, "~> 0.3.0", "../../french_curve", override: true)
    ]
  end

  defp aliases do
    ["assets.build": ["esbuild hearth --minify", "esbuild terminal --minify"]]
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
      files: ~w(lib priv/static mix.exs README.md CHANGELOG.md LICENSE COMMERCIAL.md)
    ]
  end
end
