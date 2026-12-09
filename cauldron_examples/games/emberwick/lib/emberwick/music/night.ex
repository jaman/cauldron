defmodule Emberwick.Music.Night do
  @moduledoc "Emberwick's song: the evening, dusk, the night, a bridge, and dawn."

  use Cauldron.Song, bpm: 84, meter: 4, key: {:d, :minor}, kit: "RolandTR808"

  section :day, bars: 1..8
  section :dusk, bars: 9..12
  section :night, bars: 13..20
  section :bridge, bars: 21..22
  section :dawn, bars: 23..26
  section :bell, bars: 27..27
  section :driven_off, bars: 28..28

  track :drums, instrument: "kick" do
    clip bars: 1..8, steps: [kick: "x.......x.......", hat: "....x.......x..."]
    clip bars: 9..12, steps: [kick: "x.......x...x...", hat: "..x...x...x...x."]

    clip bars: 13..22,
         steps: [kick: "x..x....x..x....", snare: "....x.......x...", hat: "x.x.x.x.x.x.x.x."]

    clip bars: 23..26, steps: [kick: "x...............", hat: "........x......."]
  end

  track :bass, instrument: "bass", gain_db: -3.0 do
    clip bars: 1..12, pattern: "x---....x---....", pitches: [:d2, :a1, :bb1, :c2]
    clip bars: 13..22, pattern: "x-.x-.x.x-.x-.x.", pitches: [:d2, :d2, :f2, :a1]
    clip bars: 23..26, pattern: "x-------........", pitches: [:f2, :c2]
  end

  track :melody, instrument: "pipe", gain_db: -4.0 do
    clip bars: 1..8,
         notes: [
           {0.0, :d5, 1.0},
           {1.0, :f5, 0.5},
           {1.5, :e5, 0.5},
           {2.0, :a4, 2.0},
           {4.0, :c5, 1.0},
           {5.0, :d5, 3.0}
         ]

    clip bars: 13..20,
         notes: [
           {0.0, :a4, 1.5},
           {1.5, :g4, 0.5},
           {2.0, :f4, 2.0},
           {4.0, :e4, 1.0},
           {5.0, :d4, 3.0}
         ]

    clip bars: 23..26, notes: [{0.0, :f5, 2.0}, {2.0, :a5, 2.0}, {4.0, :d5, 4.0}]
    clip bars: 27..27, notes: [{0.0, :a5, 0.5}, {0.5, :d5, 3.5}]
    clip bars: 28..28, notes: [{0.0, :d5, 0.5}, {0.5, :f5, 0.5}, {1.0, :a5, 3.0}]
  end

  track :pad, instrument: "pad", gain_db: -8.0 do
    clip bars: 1..26,
         pattern: "x---------------",
         chords: [[:d3, :f3, :a3], [:bb2, :d3, :f3], [:c3, :e3, :g3], [:a2, :c3, :e3]]
  end
end
