defmodule ParlorTabletop.Art do
  @moduledoc """
  Bespoke procedural `Cauldron2D.Picture` art for card backs, Mahjong tiles, Hanafuda flower
  cards, and engraved wooden letter tiles.
  """

  alias Cauldron2D.Picture

  @type card_back :: :filigree | :ukiyo_wave | :tarot_starlight | :emerald_botanical

  @card_backs %{
    filigree: {
      """
      BBBBBBBBBBBB
      BGGGGGGGGGGB
      BG..G..G..GB
      BG.G.GG.G.GB
      BGG.GGGG.GGB
      BG.GG..GG.GB
      BG.GG..GG.GB
      BGG.GGGG.GGB
      BG.G.GG.G.GB
      BG..G..G..GB
      BGGGGGGGGGGB
      BBBBBBBBBBBB
      """,
      [B: "#f5efe0", G: "#d8b263", .: "#1c3352"]
    },
    ukiyo_wave: {
      """
      BBBBBBBBBBBB
      BCCCCCCCCCCB
      BC..W..W..CB
      BC.WW.WW..CB
      BCWWW.WWW.CB
      BWWWWWWWWWWB
      BC..C..C..CB
      BCC.CC.CC.CB
      BCCCCCCCCCCB
      BC.W.CC.W.CB
      BCCCCCCCCCCB
      BBBBBBBBBBBB
      """,
      [B: "#f6efe2", C: "#173c64", W: "#dcecf7", .: "#2c6a9e"]
    },
    tarot_starlight: {
      """
      BBBBBBBBBBBB
      BNNNNNNNNNNB
      BN...SS...NB
      BN..S..S..NB
      BN.S.GG.S.NB
      BNS.G..G.SNB
      BNS.G..G.SNB
      BN.S.GG.S.NB
      BN..S..S..NB
      BN...SS...NB
      BNNNNNNNNNNB
      BBBBBBBBBBBB
      """,
      [B: "#e8d9b5", N: "#181533", S: "#f3d27a", G: "#7c67c9", .: "#26214f"]
    },
    emerald_botanical: {
      """
      BBBBBBBBBBBB
      BEEEEEEEEEEB
      BE..L..L..EB
      BE.LL..LL.EB
      BE..LGG.L.EB
      BE.LGGGG..EB
      BE..GGGGL.EB
      BE.L.GGL..EB
      BE.LL..LL.EB
      BE..L..L..EB
      BEEEEEEEEEEB
      BBBBBBBBBBBB
      """,
      [B: "#f3ebd7", E: "#123829", L: "#3f8d5b", G: "#d9b76a", .: "#1b4d37"]
    }
  }

  @doc "Available bespoke card-back designs."
  @spec card_backs() :: [card_back()]
  def card_backs, do: Map.keys(@card_backs)

  @doc "Builds a `Cauldron2D.Picture` for `design`."
  @spec card_back(card_back()) :: Picture.t()
  def card_back(design \\ :filigree) do
    {pattern, palette} = Map.fetch!(@card_backs, design)
    Picture.sprite(String.trim(pattern), palette)
  end

  @doc "Builds a beveled Mahjong tile sprite tinted by suit (`:man | :pin | :sou | :wind | :dragon`)."
  @spec mahjong_tile(atom()) :: Picture.t()
  def mahjong_tile(suit) do
    accent = mahjong_accent(suit)

    pattern = """
    JJJJJJJJ
    JIIIIIIJ
    JI.AA.IJ
    JIAAAAIJ
    JI.AA.IJ
    JIAAAAIJ
    JI.AA.IJ
    JIIIIIIJ
    JSSSSSSJ
    JJJJJJJJ
    """

    Picture.sprite(String.trim(pattern),
      J: "#2b7a53",
      I: "#f7f3e8",
      S: "#dfd7c3",
      A: accent,
      .: "#f7f3e8"
    )
  end

  @doc "Builds an engraved wooden letter-tile sprite."
  @spec letter_tile() :: Picture.t()
  def letter_tile do
    pattern = """
    DDDDDDDDDD
    DLLLLLLLLD
    DLWWWWWWLD
    DLWKKKKWLD
    DLWKWWKWLD
    DLWKKKKWLD
    DLWKWWKWLD
    DLWWWWWWLD
    DSSSSSSSS D
    DDDDDDDDDD
    """

    clean = String.replace(String.trim(pattern), " ", "")

    Picture.sprite(clean,
      D: "#5b3b1e",
      L: "#e6c79c",
      W: "#d7b07c",
      K: "#2e1a0c",
      S: "#a87e4c"
    )
  end

  @doc "Builds a Hanafuda flower card emblem tinted by card kind."
  @spec hanafuda_card(atom()) :: Picture.t()
  def hanafuda_card(kind) do
    accent = hanafuda_accent(kind)

    pattern = """
    KKKKKKKK
    KPPPPP K
    KP.AA.PK
    KPAAAAPK
    KP.AA.PK
    KPBBBBPK
    KPPPPPPK
    KKKKKKKK
    """

    clean = String.replace(String.trim(pattern), " ", "P")

    Picture.sprite(clean,
      K: "#161414",
      P: "#f4ede0",
      A: accent,
      B: "#254d32",
      .: "#f4ede0"
    )
  end

  defp mahjong_accent(:man), do: "#b82924"
  defp mahjong_accent(:pin), do: "#1d4e89"
  defp mahjong_accent(:sou), do: "#1f6f43"
  defp mahjong_accent(:wind), do: "#24242c"
  defp mahjong_accent(:dragon), do: "#9e1c28"
  defp mahjong_accent(_other), do: "#24242c"

  defp hanafuda_accent(:bright), do: "#d89c28"
  defp hanafuda_accent(:bright_rain), do: "#356ca6"
  defp hanafuda_accent(:ribbon_poetry), do: "#c62828"
  defp hanafuda_accent(:ribbon_blue), do: "#234a8a"
  defp hanafuda_accent(:ribbon_red), do: "#b73228"
  defp hanafuda_accent(_other), do: "#5e6b4a"
end
