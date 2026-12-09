defmodule Emberwick.Village do
  @moduledoc "The village's rules: doors, talking to the folk, the mill race, lanterns, the cellar, running, and the keeper's sheet and menu."

  use Cauldron.Rules, palettes: [Emberwick.Palette]

  alias Emberwick.{Branch, Door, Folk, Keeper, Kindling, Lantern, Wheel}

  rule "go through a door" do
    on touch_starts(keeper <- Keeper, door <- Door)
    where not door.shut and (game.phase == :day or world.scene != Emberwick.Square)
    play_sound :door, at: door
    go_to_scene door.to, at: door.arrive
  end

  rule "the trapdoor opens" do
    on scene_starts()
    door <- Door
    where door.to == Emberwick.Cellar and game.cellar_open
    set door, shut: false
  end

  rule "talk to the folk" do
    on pressed(:use)
    where not talking?()
    keeper <- Keeper
    where keeper.player == player.id
    folk <- within(Folk, keeper, 1.6)
    where folk.talk != nil
    face folk, keeper
    play_sound :murmur, at: folk
    converse folk.talk
  end

  rule "clear the mill race" do
    on pressed(:use)
    keeper <- Keeper
    branch <- within(Branch, keeper, 1.9)
    destroy branch
    set_game wheel_free: true
    play_sound :creak, at: branch
    wheel <- Wheel
    play_animation wheel, :turn
  end

  rule "the race stays clear" do
    on scene_starts()
    where game.wheel_free

    where true do
      branch <- Branch
      destroy branch
    end

    wheel <- Wheel
    play_animation wheel, :turn
  end

  rule "light a lantern" do
    on pressed(:use)
    keeper <- Keeper
    where keeper.lantern
    lantern <- within(Lantern, keeper, 1.4)
    where not lantern.lit and not lantern.carried
    set lantern, lit: true
    show_frame lantern, 1
    play_sound :light, at: lantern
  end

  rule "the lanterns come on" do
    on signal(:lanterns_on)
    lantern <- Lantern
    set lantern, lit: true
    show_frame lantern, 1
  end

  rule "the lanterns stay lit" do
    on scene_starts()
    where game.phase in [:night, :dusk]
    lantern <- Lantern
    set lantern, lit: true
    show_frame lantern, 1
  end

  rule "pick up kindling" do
    on touch_starts(keeper <- Keeper, kindling <- Kindling)
    where not keeper.carrying
    set keeper, carrying: true, fuel: :kindling
    add_game kindling_found: 1
    destroy kindling
    play_sound :crackle, at: keeper
  end

  rule "running" do
    on every(0.1)
    keeper <- Keeper

    where held?(player_of(keeper), :run) and keeper.stamina > 0 do
      set_ability(keeper, :walks, speed: 6.5)
      set keeper, stamina: max(0.0, keeper.stamina - 0.03)
    end

    otherwise do
      set_ability(keeper, :walks, speed: 4.0)
      set keeper, stamina: min(1.0, keeper.stamina + 0.012)
    end
  end

  rule "the keeper's sheet" do
    on pressed(:sheet)

    where element_shown?(:sheet) do
      hide_element :sheet
    end

    otherwise do
      show_element :sheet
    end
  end

  rule "the night's menu" do
    on pressed(:menu)
    show_element :pause
  end

  rule "save the night" do
    on signal(:save)
    save_game :night
    say nil, "The night is saved.", 2.0
  end

  rule "load the night" do
    on signal(:load)
    load_game :night
  end

  rule "a second keeper carries a lantern" do
    on player_joins(joined)
    where count(Keeper) == 2
    keeper <- Keeper
    where keeper.player == joined.id
    set keeper, role: :lamplighter
    give_lantern()
  end

  rule "a third keeper cuts brambles" do
    on player_joins(joined)
    where count(Keeper) >= 3
    keeper <- Keeper
    where keeper.player == joined.id
    set keeper, role: :cutter
    set_ability(keeper, :strikes, reach: 2.2)
  end
end
