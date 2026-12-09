import Config

config :phoenix, :json_library, Jason

if config_env() == :dev do
  config :esbuild,
    version: "0.25.4",
    hearth: [
      args:
        ~w(js/hearth.js --bundle --target=es2022 --format=iife --outfile=../priv/static/hearth.js),
      cd: Path.expand("../assets", __DIR__),
      env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
    ],
    terminal: [
      args: ~w(css/terminal.css --bundle --outfile=../priv/static/terminal.css),
      cd: Path.expand("../assets", __DIR__)
    ]
end
