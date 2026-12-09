defmodule Emberwick.Soundtrack do
  @moduledoc "What plays when: the evening, dusk, the night and dawn, the drums rising as the hearth cools, and the stingers."

  use Cauldron.Soundtrack

  piece :village, song: Emberwick.Music.Night

  mood :day,
    piece: :village,
    section: :day,
    layers: [drums: 0.5, bass: 0.8, melody: 1.0, pad: 0.8]

  mood :dusk,
    piece: :village,
    section: :dusk,
    layers: [drums: 0.7, bass: 0.9, melody: 0.6, pad: 1.0]

  mood :night,
    piece: :village,
    section: :night,
    layers: [drums: 0.8, bass: 1.0, melody: 0.8, pad: 1.0]

  mood :dawn,
    piece: :village,
    section: :dawn,
    layers: [drums: 0.4, bass: 0.7, melody: 1.0, pad: 1.0]

  parameter :cold, layer: :drums, from: 0.7, to: 1.3
  parameter :cold, cutoff: :pad, from: 4000.0, to: 900.0

  transition :day, :dusk, at: :next_bar, enter: :start, fade: 1.0
  transition :dusk, :night, at: :section_end, enter: :start, fade: 0.5
  transition :any, :dawn, at: :next_bar, through: :bridge, fade: 1.0

  stinger :bell, piece: :village, section: :bell, at: :next_beat, duck_db: -8.0
  stinger :driven_off, piece: :village, section: :driven_off, at: :next_beat, duck_db: -6.0

  screen :title, :day
  screen :summary, :dawn

  snapshot :cellar,
    music: [level: 0.45, cutoff: 1100.0],
    effects: [cutoff: 2400.0],
    ambience: [level: 0.3]
end
