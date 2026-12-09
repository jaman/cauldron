defmodule Emberwick.Sounds do
  @moduledoc "Emberwick's sound effects, made from tones and noise."

  use Cauldron.Sounds, dir: "priv/sounds"

  sound :crackle, gain: 0.7 do
    noise decay: 0.09, cutoff: 0.6, gain: 0.5
    noise decay: 0.06, cutoff: 0.7, gain: 0.45
  end

  sound :step, gain: 0.35 do
    tone :triangle, freq: 140.0, decay: 0.04, sweep: 0.7, gain: 0.4
    tone :triangle, freq: 120.0, decay: 0.05, sweep: 0.7, gain: 0.4
  end

  sound :roar, priority: 2 do
    layers do
      part 0, noise(decay: 0.7, cutoff: 0.35, gain: 0.6)
      part 20, tone(:saw, freq: 70.0, decay: 0.5, sweep: 0.6, gain: 0.35)
    end
  end

  sound :hiss do
    noise decay: 0.4, highpass: 0.6, cutoff: 0.9, gain: 0.4
  end

  sound :chill, priority: 2 do
    tone :sine, freq: 880.0, decay: 0.5, sweep: 0.5, fm: 3.0, gain: 0.45
  end

  sound :bell, priority: 3 do
    tone :sine, freq: 523.0, decay: 2.0, fm: 1.4, fmh: 2.0, gain: 0.6
  end

  sound :wisp do
    tone :sine, freq: 1200.0, decay: 0.3, sweep: 1.6, gain: 0.25
  end

  sound :creep do
    noise decay: 0.15, cutoff: 0.3, gain: 0.3
  end

  sound :cut, priority: 2 do
    layers do
      part 0, noise(decay: 0.06, highpass: 0.5, gain: 0.5)
      part 0, tone(:square, freq: 300.0, decay: 0.05, sweep: 0.6, gain: 0.3)
    end
  end

  sound :creak do
    tone :saw, freq: 90.0, decay: 0.6, sweep: 1.3, cutoff: 0.3, gain: 0.4
  end

  sound :door do
    tone :square, freq: 180.0, decay: 0.12, sweep: 0.6, cutoff: 0.4, gain: 0.4
  end

  sound :light do
    tone :sine, freq: 660.0, decay: 0.2, sweep: 1.5, gain: 0.4
  end

  sound :murmur, bus: :voice do
    tone :triangle, freq: 220.0, decay: 0.15, sweep: 0.9, gain: 0.3
    tone :triangle, freq: 196.0, decay: 0.18, sweep: 1.1, gain: 0.3
  end

  sound :stream, bus: :ambience do
    noise decay: 2.0, attack: 0.2, sustain: 1.0, release: 0.2, cutoff: 0.18, gain: 0.35
  end

  sound :wind, bus: :ambience do
    noise decay: 3.0, attack: 0.5, sustain: 1.0, release: 0.5, cutoff: 0.08, gain: 0.3
  end
end
