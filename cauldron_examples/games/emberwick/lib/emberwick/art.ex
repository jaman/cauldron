defmodule Emberwick.Art do
  @moduledoc """
  Emberwick's pictures, with each frame's origin, shapes and timing: the keeper and the
  villagers, the hearth, embers and fuels, lanterns, the mill wheel, and the wood's
  creatures.
  """

  use Cauldron.Art, dir: "priv/art", tile: 32

  @feet polygon([{5, 19}, {15, 19}, {16, 28}, {4, 28}])
  @poppet_feet polygon([{7, 38}, {17, 38}, {18, 46}, {6, 46}])
  @ring polygon([
          {6, 30},
          {14, 25},
          {24, 24},
          {34, 25},
          {42, 30},
          {42, 39},
          {34, 44},
          {24, 45},
          {14, 44},
          {6, 39}
        ])

  art :keeper,
    picture:
      for(
        pose <- [:front, :front_side, :side, :back_side, :back],
        do: {pose, "keeper_#{pose}.pic"}
      ),
    glyph: "@",
    color: "#e0a95a" do
    animation :stand do
      frame 0, origin: {12, 45}, shapes: [solid: @poppet_feet]
    end

    animation :walk, rate: 8 do
      frame 0, origin: {12, 45}, shapes: [solid: @poppet_feet]

      for index <- 1..7 do
        frame index, shapes: :same
      end
    end
  end

  for name <- [:oda, :teague, :marit] do
    art name,
      picture: [front: "#{name}_front.pic", back: "#{name}_back.pic", side: "#{name}_side.pic"],
      glyph: name |> Atom.to_string() |> String.first() |> String.upcase(),
      color: "#d8c8a8" do
      animation :stand do
        frame 0, origin: {10, 27}, shapes: [solid: @feet]
      end

      animation :walk, rate: 8 do
        frame 1, origin: {10, 27}, shapes: [solid: @feet]
        frame 2, shapes: :same
      end
    end
  end

  art :ember, picture: "ember.pic", glyph: "*", color: "#ffa040" do
    animation :glow, rate: 3 do
      frame 0, origin: {6, 6}, shapes: [sensor: circle({6, 6}, 5)]
      frame 1, shapes: :same
    end
  end

  art :hearth, picture: "hearth.pic", glyph: "&", color: "#e2602a" do
    animation :sizes, still: true do
      frame 0, origin: {24, 34}, shapes: [solid: @ring, sensor: circle({24, 34}, 23)]
      frame 1, shapes: :same
      frame 2, shapes: :same
      frame 3, shapes: :same
      frame 4, shapes: :same
      frame 5, shapes: :same
    end
  end

  art :lantern, picture: "lantern.pic", glyph: "i", color: "#f3c04a" do
    animation :lamp, still: true do
      frame 0, origin: {6, 15}, shapes: [solid: box({3, 12, 9, 16})]

      frame 1,
        shapes: [solid: box({3, 12, 9, 16}), light: sensor(circle({6, 8}, 72), layers: [:light])]
    end
  end

  art :branch, picture: "branch.pic", glyph: "/", color: "#9a6c44" do
    animation :jammed do
      frame 0, origin: {16, 8}, shapes: [solid: box({0, 5, 32, 11})]
    end
  end

  art :wheel, picture: "wheel.pic", glyph: "O", color: "#9a6c44" do
    animation :stuck, still: true do
      frame 0, origin: {24, 24}
    end

    animation :turn, rate: 6 do
      frame 0, origin: {24, 24}
      frame 1
      frame 2
      frame 3
    end
  end

  art :kindling, picture: "kindling.pic", glyph: "=", color: "#c89a62" do
    animation :lying do
      frame 0, origin: {7, 5}, shapes: [sensor: circle({7, 5}, 6)]
    end
  end

  art :wisp, picture: "wisp.pic", glyph: "o", color: "#9fd8ff" do
    animation :drift, rate: 5, ping_pong: true do
      frame 0, origin: {8, 8}, shapes: [sensor: circle({8, 8}, 6)]
      frame 1, shapes: :same
      frame 2, shapes: :same
    end

    animation :fade, loop: false do
      frame 3, origin: {8, 8}, ms: 1200
    end
  end

  art :brambling, picture: "brambling.pic", glyph: "%", color: "#6a3a5a" do
    animation :grow, still: true do
      frame 0, origin: {16, 31}, shapes: [sensor: box({10, 24, 22, 32})]
      frame 1, shapes: [solid: box({8, 22, 24, 32})]
      frame 2, shapes: [solid: box({3, 15, 29, 32})]
      frame 3, shapes: [solid: box({0, 9, 32, 32})]
    end
  end

  art :hollow, picture: "hollow.pic", glyph: "H", color: "#30283a" do
    animation :breathe, rate: 1 do
      frame 0, origin: {32, 60}, shapes: [sensor: circle({32, 38}, 26)]
      frame 1, shapes: :same
    end
  end

  art :heart, picture: "heart.pic", glyph: "v", color: "#e05050"
  art :flame, picture: "flame.pic", glyph: "^", color: "#ffa040"
end
