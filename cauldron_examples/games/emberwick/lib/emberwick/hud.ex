defmodule Emberwick.Hud do
  @moduledoc "What the keeper sees over the village: warmth, lives, the night's clock, the line being said, the sheet and the menu."

  use Cauldron.Screen, palettes: [Emberwick.Palette]

  picture :flame, art: :flame, anchor: :top_left, offset: {6, 6}

  number :warmth,
    value: max(game.warmth, 0),
    digits: 2,
    label: "WARMTH ",
    anchor: :top_left,
    offset: {16, 7}

  repeat :lives, art: :heart, count: game.lives, anchor: :top_right, offset: {-6, 6}

  bar :night,
    value: game.clock,
    max: 480,
    size: {80, 3},
    anchor: :top,
    offset: {0, 6},
    color: "#e8955a"

  text :phase, value: phase_name(), anchor: :top, offset: {0, 12}
  dialogue(:talk, anchor: :bottom, offset: {0, -6})
  text :sheet, value: sheet_text(player), anchor: :left, offset: {6, 0}, visible: false

  menu :pause,
    items: [save: "SAVE THE NIGHT", load: "LOAD THE NIGHT", resume: "GO ON"],
    close: [:menu],
    anchor: :center,
    visible: false
end
