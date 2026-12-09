defmodule Emberwick do
  @moduledoc """
  Emberwick: a village at the edge of a wood whose great hearth is going out. Carry the
  embers that fall in the square to the hearth, run the errands that bring dry oak, a
  lantern and kindling, and keep the fire burning through the night until dawn.
  """

  use Cauldron.Project, name: "Emberwick", tick: 30, start: Emberwick.Square

  players 4, seats: 2
  action :up, keys: [:up, :w], pad: :dpad_up
  action :down, keys: [:down, :s], pad: :dpad_down
  action :left, keys: [:left, :a], pad: :dpad_left
  action :right, keys: [:right, :d], pad: :dpad_right
  action :use, keys: [:" ", :f], pad: :a
  action :run, keys: [:r], pad: :x
  action :sheet, keys: [:i], pad: :y
  action :menu, keys: [:m, :escape], pad: :start

  seat 2,
    keys: [up: :up, down: :down, left: :left, right: :right, use: :enter, run: :., sheet: :","]

  dialogue advance: :use, up: :up, down: :down

  collision_layers [:keeper, :folk, :creatures, :light, :hearth, :items]
  meets :keeper, [:keeper, :folk, :creatures, :hearth, :items]
  meets :light, [:creatures]
  meets :creatures, [:hearth]

  global :warmth, :integer, 5
  global :lives, :integer, 3
  global :clock, :integer, 0
  global :phase, {:choice, [:day, :dusk, :night, :dawn]}, :day
  global :wheel_free, :boolean, false
  global :oak_left, :integer, 3
  global :lantern_made, :boolean, false
  global :cellar_open, :boolean, false
  global :kindling_found, :integer, 0

  art Emberwick.Art
  sounds Emberwick.Sounds
  soundtrack Emberwick.Soundtrack
  rules Emberwick.Clock

  metric :warmth, game.warmth

  credits Emberwick.Credits
end
