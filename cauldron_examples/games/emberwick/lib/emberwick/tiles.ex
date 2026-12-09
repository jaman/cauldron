defmodule Emberwick.Tiles do
  @moduledoc "The village's tiles: ground, water, the houses' walls and roofs, trees, and the furniture inside."

  use Cauldron.Tiles, sheet: "priv/art/tiles.pic", size: 32

  data :terrain, :text

  tile :grass, at: {0, 0}, terrain: "grass", glyph: ",", color: "#4f7d3c"
  tile :cobble, at: {1, 0}, terrain: "stone", glyph: ".", color: "#948a7b"
  tile :lane, at: {2, 0}, terrain: "earth", glyph: ":", color: "#8d7050"
  tile :curb, at: {3, 0}, solid: true, glyph: "=", color: "#6b665f"

  tile :water,
    at: {4, 0},
    frames: [{4, 0}, {5, 0}],
    ms: 400,
    solid: true,
    glyph: "~",
    color: "#3d74a0"

  tile :wall,
    at: {6, 0},
    solid: true,
    height: 2,
    faces: [top: {9, 0}, side: {6, 0}],
    glyph: "#",
    color: "#87603e"

  tile :door, at: {7, 0}, terrain: "wood", glyph: "+", color: "#946e48"
  tile :floor, at: {8, 0}, terrain: "wood", glyph: "_", color: "#946e48"

  tile :roof,
    at: {9, 0},
    solid: true,
    height: 2,
    faces: [top: {9, 0}, side: {6, 0}],
    glyph: "^",
    color: "#a8513a"

  tile :bank_north, at: {10, 0}, solid: true, glyph: "~", color: "#3d74a0"
  tile :bank_south, at: {11, 0}, solid: true, glyph: "~", color: "#3d74a0"
  tile :bridge, at: {12, 0}, terrain: "wood", glyph: "=", color: "#946e48"

  tile :window,
    at: {13, 0},
    solid: true,
    height: 2,
    faces: [top: {9, 0}, side: {13, 0}],
    glyph: "#",
    color: "#87603e"

  tile :fence, at: {14, 0}, solid: true, glyph: "|", color: "#87603e"
  tile :flowers, at: {15, 0}, terrain: "grass", glyph: "*", color: "#c86070"

  tile :tree,
    at: {16, 0},
    solid: true,
    height: 2,
    faces: [top: {16, 0}, side: {17, 0}],
    glyph: "T",
    color: "#2f5a2a"

  tile :wood, at: {17, 0}, terrain: "earth", glyph: ";", color: "#2c3a24"

  tile :stone,
    at: {18, 0},
    solid: true,
    height: 2,
    faces: [top: {9, 0}, side: {18, 0}],
    glyph: "#",
    color: "#8a867d"

  tile :hay, at: {19, 0}, terrain: "earth", glyph: "%", color: "#c8a050"
  tile :counter, at: {20, 0}, solid: true, glyph: "=", color: "#87603e"
  tile :anvil, at: {21, 0}, solid: true, glyph: "n", color: "#55514c"
  tile :barrel, at: {22, 0}, solid: true, glyph: "o", color: "#87603e"

  tile :cellar_wall,
    at: {23, 0},
    solid: true,
    height: 1,
    faces: [top: {23, 0}, side: {23, 0}],
    glyph: "#",
    color: "#3a3630"

  tile :cellar_floor, at: {24, 0}, terrain: "earth", glyph: ".", color: "#4a3a2a"
end
