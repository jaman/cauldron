defmodule Emberwick.Village3D do
  @moduledoc """
  The square and the village around it in 3D, laid out as the square's map lays them
  out, on the ground of `Emberwick.Wood`: the stream in its bed, and the wood's edge
  rising to the north.
  """

  use Cauldron.Scene3D

  terrain {Emberwick.Wood, 7},
    cells: {-2..4, -3..3},
    colors: ["#4f7d3c", "#6b5a3e", "#7d7a70", "#34492a"],
    water: "#3d74a0",
    things: [pine: :pine, oak: :oak],
    cover: [[prop: :fern, kind: 3, per: 0.12]]

  sky top: "#3b5f8f",
      horizon: "#e8b98a",
      ground: "#3a3328",
      ambient: "#9aa6b8",
      ambient_intensity: 0.45,
      fog: 0.012

  prop :pine,
       [
         {:cylinder, {0.2, 1.2}, color: "#5a3e25", sides: 6},
         {:cylinder, {1.1, 1.4}, at: {0.0, 1.0, 0.0}, color: "#2b4a26", sides: 7},
         {:cylinder, {0.75, 1.2}, at: {0.0, 2.2, 0.0}, color: "#2f5229", sides: 7},
         {:cylinder, {0.4, 1.0}, at: {0.0, 3.2, 0.0}, color: "#33592c", sides: 6}
       ],
       solid: 0.35

  prop :oak,
       [
         {:cylinder, {0.28, 1.6}, color: "#5a3e25", sides: 6},
         {:cylinder, {1.5, 2.2}, at: {0.0, 1.5, 0.0}, color: "#3a6b33", sides: 9}
       ],
       solid: 0.45

  prop :fern, [{:cylinder, {0.3, 0.25}, color: "#3f6a32", sides: 5}]

  block :box, {12.0, 0.03, 8.0}, at: {24.0, 0.0, 18.0}, color: "#948a7b"
  block :box, {2.0, 0.02, 36.0}, at: {24.0, 0.0, 18.0}, color: "#8d7050"
  block :box, {37.8, 0.02, 2.0}, at: {18.9, 0.0, 18.0}, color: "#8d7050"
  block :box, {4.8, 0.02, 2.0}, at: {42.6, 0.0, 18.0}, color: "#8d7050"
  block :box, {2.6, 0.18, 2.0}, at: {39.0, 0.0, 18.0}, color: "#946e48"
  block :box, {37.7, 0.15, 1.0}, at: {18.85, 0.0, 35.5}, color: "#6b665f"
  block :box, {7.7, 0.15, 1.0}, at: {44.15, 0.0, 35.5}, color: "#6b665f"

  block :box, {6.0, 3.0, 6.0},
    at: {11.0, 0.0, 8.0},
    color: "#8a8478",
    faces: [top: "#a8513a"]

  block :wedge, {6.4, 1.6, 3.2}, at: {11.0, 3.0, 9.6}, color: "#a8513a"
  block :wedge, {6.4, 1.6, 3.2}, at: {11.0, 3.0, 6.4}, turn: 3.1416, color: "#a8513a"

  block :box, {6.0, 3.0, 5.0}, at: {29.0, 0.0, 7.5}, color: "#87603e"
  block :wedge, {6.4, 1.4, 2.7}, at: {29.0, 3.0, 8.85}, color: "#a8513a"
  block :wedge, {6.4, 1.4, 2.7}, at: {29.0, 3.0, 6.15}, turn: 3.1416, color: "#a8513a"

  block :box, {6.0, 3.0, 5.0}, at: {44.0, 0.0, 14.5}, color: "#87603e"
  block :wedge, {6.4, 1.4, 2.7}, at: {44.0, 3.0, 15.85}, color: "#a8513a"
  block :wedge, {6.4, 1.4, 2.7}, at: {44.0, 3.0, 13.15}, turn: 3.1416, color: "#a8513a"
  block :cylinder, {1.6, 0.4}, at: {41.0, 0.6, 14.0}, color: "#6b4a2e", sides: 12

  block :box, {5.0, 2.5, 4.0}, at: {5.5, 0.0, 28.0}, color: "#87603e"
  block :wedge, {5.4, 1.2, 2.2}, at: {5.5, 2.5, 29.1}, color: "#a8513a"
  block :wedge, {5.4, 1.2, 2.2}, at: {5.5, 2.5, 26.9}, turn: 3.1416, color: "#a8513a"

  block :box, {5.0, 2.5, 4.0}, at: {11.5, 0.0, 28.0}, color: "#87603e"
  block :wedge, {5.4, 1.2, 2.2}, at: {11.5, 2.5, 29.1}, color: "#a8513a"
  block :wedge, {5.4, 1.2, 2.2}, at: {11.5, 2.5, 26.9}, turn: 3.1416, color: "#a8513a"

  block :box, {7.0, 3.5, 6.0}, at: {34.5, 0.0, 29.0}, color: "#87603e"
  block :wedge, {7.4, 1.8, 3.2}, at: {34.5, 3.5, 30.6}, color: "#a8513a"
  block :wedge, {7.4, 1.8, 3.2}, at: {34.5, 3.5, 27.4}, turn: 3.1416, color: "#a8513a"

  block :box, {13.0, 0.9, 0.12}, at: {8.5, 0.0, 31.5}, color: "#87603e"

  for x <- [2.5, 6.5, 10.5, 14.5, 18.5, 28.5, 32.5, 36.5, 42.5, 46.5],
      z <- [0.8, 2.8] do
    block :cylinder, {0.25, 1.6}, at: {x, 0.0, z}, color: "#5a3e25", sides: 6
    block :cylinder, {1.3, 2.4}, at: {x, 1.6, z}, color: "#2f5a2a", sides: 8
  end

  for {x, z} <- [
        {14.5, 8.5},
        {2.5, 9.5},
        {5.5, 13.5},
        {2.5, 21.5},
        {16.5, 30.5},
        {45.5, 6.5},
        {35.5, 8.5},
        {44.5, 26.5},
        {44.5, 31.5}
      ] do
    block :cylinder, {0.25, 1.4}, at: {x, 0.0, z}, color: "#5a3e25", sides: 6
    block :cylinder, {1.1, 2.0}, at: {x, 1.4, z}, color: "#3a6b33", sides: 8
  end
end
