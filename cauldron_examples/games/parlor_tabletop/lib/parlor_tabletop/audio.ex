defmodule ParlorTabletop.Audio do
  @moduledoc """
  Synthesized diegetic table foley voices using `Cauldron.Audio.Voice` and `Envelope`.

  Produces physical parlor sounds (card snaps, Mahjong tile clacks, wooden tile placement,
  trick sweeps, call chimes, and pitch-escalating score tallies) with zero external audio
  files required.
  """

  alias Cauldron.Audio.{Envelope, Voice}

  @doc "Returns a `Cauldron.Audio.Voice` for `event`."
  @spec voice(term()) :: Voice.t() | nil
  def voice(:card_slide) do
    Voice.new(
      shape: :noise,
      freq: 620.0,
      envelope: Envelope.new(attack: 0.005, decay: 0.055, sustain: 0.0, release: 0.02)
    )
  end

  def voice(:card_snap) do
    Voice.new(
      shape: :triangle,
      freq: 280.0,
      envelope: Envelope.new(attack: 0.002, decay: 0.04, sustain: 0.0, release: 0.015)
    )
  end

  def voice(:tile_clack) do
    Voice.new(
      shape: :square,
      freq: 1_180.0,
      envelope: Envelope.new(attack: 0.001, decay: 0.032, sustain: 0.0, release: 0.012)
    )
  end

  def voice(:wood_place) do
    Voice.new(
      shape: :sine,
      freq: 340.0,
      envelope: Envelope.new(attack: 0.002, decay: 0.045, sustain: 0.0, release: 0.02)
    )
  end

  def voice(:trick_sweep) do
    Voice.new(
      shape: :noise,
      freq: 380.0,
      envelope: Envelope.new(attack: 0.01, decay: 0.14, sustain: 0.0, release: 0.05)
    )
  end

  def voice(:call_gong) do
    Voice.new(
      shape: :sine,
      freq: 440.0,
      envelope: Envelope.new(attack: 0.008, decay: 0.35, sustain: 0.15, release: 0.25)
    )
  end

  def voice({:score_chime, step}) when is_integer(step) and step >= 0 do
    freq = 392.0 * :math.pow(2.0, rem(step, 12) / 12.0)

    Voice.new(
      shape: :triangle,
      freq: freq,
      envelope: Envelope.new(attack: 0.004, decay: 0.12, sustain: 0.0, release: 0.08)
    )
  end

  def voice(_other), do: nil
end
