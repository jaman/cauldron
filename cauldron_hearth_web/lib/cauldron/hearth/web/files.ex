defmodule Cauldron.Hearth.Web.Files do
  @moduledoc """
  The editor's generated files: the game's atlas as one PNG sheet and its index
  (`Cauldron2D.Net.Atlas`), built again when the game's pictures change, and the theme as
  custom properties for light and dark (`Cauldron.Hearth.Theme.Panes`).

  The theme's descriptions come from `.hearth/settings.exs` in the game's directory,
  `[theme: [light: "...", dark: "..."]]`; by default Catppuccin Latte and Mocha.
  """

  @behaviour Plug

  import Plug.Conn

  alias Cauldron.Hearth.{Document, Theme, Web}
  alias Cauldron.Project.Assets
  alias Cauldron2D.Net.Atlas

  @impl Plug
  def init(action), do: action

  @impl Plug
  def call(conn, :atlas_png) do
    conn |> put_resp_content_type("image/png") |> send_resp(200, atlas().png)
  end

  def call(conn, :atlas_json) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(200, Jason.encode!(Atlas.index(atlas(), "/atlas.png")))
  end

  def call(conn, :icon) do
    conn
    |> put_resp_content_type("image/svg+xml")
    |> send_resp(
      200,
      ~s(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><path d="M8 1c2 3 5 5 5 9a5 5 0 0 1-10 0c0-2 1-3 2-4 0 2 1 3 2 3-1-3 0-6 1-8z" fill="#e2602a"/></svg>)
    )
  end

  def call(conn, :theme_css) do
    conn |> put_resp_content_type("text/css") |> send_resp(200, theme_css())
  end

  @doc "The atlas sheet and index of the open game, built once for each set of its pictures."
  @spec atlas() :: Cauldron2D.Net.Atlas.t()
  def atlas do
    project = Document.game(document()).project
    name = Assets.install(project)
    key = atlas_version()

    case :persistent_term.get({__MODULE__, :atlas}, nil) do
      {^key, built} ->
        built

      _other ->
        built = Atlas.build(name)
        :persistent_term.put({__MODULE__, :atlas}, {key, built})
        built
    end
  end

  @doc "A version of the atlas that changes when its pictures do."
  @spec atlas_version() :: non_neg_integer()
  def atlas_version,
    do: Assets.get(Document.game(document()).project).built

  defp theme_css do
    settings = settings()
    light = theme(get_in(settings, [:theme, :light]) || "catppuccin latte")
    dark = theme(get_in(settings, [:theme, :dark]) || "catppuccin mocha")
    Theme.Panes.css_pair(light, dark)
  end

  defp theme(description) do
    case Theme.resolve(description) do
      {:ok, theme, _notes} -> theme
      {:error, _message} -> elem(Theme.resolve("catppuccin mocha"), 1)
    end
  end

  defp settings do
    path = Path.join([Web.root(), ".hearth", "settings.exs"])

    if File.regular?(path) do
      {settings, _binding} = Code.eval_file(path)
      settings
    else
      []
    end
  end

  defp document do
    {:ok, doc} = Document.open(Web.root())
    doc
  end
end
