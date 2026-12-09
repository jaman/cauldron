defmodule Emberwick.Dusk do
  @moduledoc "The cutscene as night falls: the bell, Marit shutting the inn, the sky turning, the lanterns lit, the first wisp at the wood's edge."

  use Cauldron.Sequence, holds_players: true, palettes: [Emberwick.Palette]

  step play_sound(:bell)
  step play_stinger(:bell)
  step set_mood(:dusk)

  together do
    step play_motion(Emberwick.Sky)
    step say(Emberwick.Marit, "Shut your doors! The hearth is low tonight.", seconds: 3.0)
  end

  step move(Emberwick.Marit, to: :inn_out, speed: 1.2)
  step shut_inn()
  step make(Emberwick.Wisp, at: :north_mouth)
  step wait(1.0)
end
