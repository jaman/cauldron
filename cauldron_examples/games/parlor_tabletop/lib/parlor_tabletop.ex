defmodule ParlorTabletop do
  @moduledoc """
  Flagship multi-game Parlor Tabletop hub bundling twelve classic & original living-room games
  over `Cauldron.Parlor`, with 3D table staging (`ParlorTabletop.Stage3D`), bespoke card/tile
  art (`ParlorTabletop.Art`), and synthesized diegetic audio (`ParlorTabletop.Audio`).
  """

  alias Cauldron.Parlor.Host

  @doc "Path to bundled high-fidelity 3D models, textures, and rendered Mahjong tile assets."
  @spec assets_dir() :: Path.t()
  def assets_dir, do: Application.app_dir(:parlor_tabletop, "priv/assets")

  @doc """
  Starts a local Parlor host serving every discovered game, these twelve and any other in
  the project, with the tabletop's high-fidelity assets.
  """
  @spec start_host(keyword()) :: GenServer.on_start()
  def start_host(opts \\ []) do
    opts
    |> Keyword.put_new(:assets_dir, assets_dir())
    |> Host.start_link()
  end
end
