defmodule ParlorTabletop do
  @moduledoc """
  Flagship multi-game Parlor Tabletop hub bundling twelve classic & original living-room games
  over `Cauldron.Parlor`, with 3D table staging (`ParlorTabletop.Stage3D`), bespoke card/tile
  art (`ParlorTabletop.Art`), and synthesized diegetic audio (`ParlorTabletop.Audio`).
  """

  alias Cauldron.Parlor.Host

  alias ParlorTabletop.Games.{
    Blackjack,
    ChineseMahjong,
    Daifugo,
    Dominoes,
    FrenchTarot,
    Hanafuda,
    Hearts,
    Lettercraft,
    Mahjong,
    Poker,
    Spades,
    Wordshake
  }

  @games [
    Spades,
    Hearts,
    FrenchTarot,
    Poker,
    Blackjack,
    Hanafuda,
    Daifugo,
    Mahjong,
    ChineseMahjong,
    Dominoes,
    Lettercraft,
    Wordshake
  ]

  @doc "All tabletop games bundled in this Parlor hub."
  @spec games() :: [module()]
  def games, do: @games

  @doc "Path to bundled high-fidelity 3D models, textures, and rendered Mahjong tile assets."
  @spec assets_dir() :: Path.t()
  def assets_dir, do: Application.app_dir(:parlor_tabletop, "priv/assets")

  @doc "Starts a local Parlor host serving the full tabletop hub and its high-fidelity assets."
  @spec start_host(keyword()) :: GenServer.on_start()
  def start_host(opts \\ []) do
    opts
    |> Keyword.put_new(:games, @games)
    |> Keyword.put_new(:assets_dir, assets_dir())
    |> Host.start_link()
  end
end
