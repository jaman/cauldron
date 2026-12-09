defmodule Cauldron.Project.View do
  @moduledoc """
  What one player is shown of a running project, as plain data a client draws: the
  scene, every visible thing with the art picture it shows, where the camera looks, the
  screen's items, the line on screen, the round's end, the music, the particles and the
  shake.

      view = Cauldron.Project.View.of(world, "alice")
      view.things
      #=> [%{id: 1, art: :hearth, picture: 0, origin: {16, 24}, at: {8.0, 6.0}, ...}]

  The camera follows the scene's `camera follow:` kind — the player's own thing of it,
  else its first — or else the player's own thing, or else the scene's middle.

  `me` is the player: `id`, `name`, `thing` (the id of the player's own thing), `at`,
  `heading` (the eye's), `globals`, and `eye`, whether the player's own thing walks by the
  player's eye (`Cauldron.Abilities.Walks`'s `:eye`), so the client turns the eye itself.
  """

  alias Cauldron.Project.Assets
  alias Cauldron.Project.{Effects, Music, Saving, ScreenView, Shapes, World}

  @doc "The view of `world` for player `id`; one who is not a player sees it as a watcher."
  @spec of(World.t(), term()) :: map()
  def of(%World{} = world, id) do
    player = Map.get(world.players, id)
    focus = focus(world, player)

    %{
      project: world.project,
      scene: world.scene,
      space: world.scene && world.scene.__cauldron__(:space),
      size: world.scene && world.scene.__cauldron__(:size),
      view: world.scene && world.scene.__cauldron__(:view),
      views: world.scene && world.scene.__cauldron__(:views),
      tick: world.tick,
      time: world.time,
      things: things(world),
      me: me(world, player),
      focus: focus,
      game: world.game,
      screen: ScreenView.items(world, player),
      talk: world.talk,
      outcome: world.outcome,
      music: Music.view(world),
      particles: world.effects.particles,
      shake: Effects.offset(world),
      ambient: Map.get(world.camera, :ambient),
      tint: Map.get(world.camera, :tint),
      zoom: Map.get(world.camera, :zoom),
      board: Saving.board(world),
      lighting: world.scene && world.scene.__cauldron__(:lighting),
      lights: lights(world),
      shapes: outlines(world)
    }
  end

  defp things(world) do
    for thing <- World.things(world),
        thing.visible,
        drawn = drawn(world, thing),
        drawn != nil,
        do: drawn
  end

  defp drawn(world, thing) do
    case Shapes.frame(world, thing) do
      nil ->
        nil

      frame ->
        %{
          id: thing.id,
          kind: thing.kind,
          art: thing.kind.__cauldron__(:kind).look.art,
          picture: frame.picture,
          animation: thing.animation,
          since: thing.since,
          playing: thing.playing,
          origin: Map.get(frame, :origin, {0, 0}),
          at: thing.at,
          heading: thing.heading,
          angle: thing.angle,
          mirror: thing.mirror,
          tint: thing.tint,
          layer: thing.layer,
          player: thing.player
        }
    end
  end

  defp me(_world, nil), do: nil

  defp me(world, player) do
    own = world |> World.things() |> Enum.find(&(&1.player == player.id))

    %{
      id: player.id,
      name: player.name,
      thing: own && own.id,
      at: own && own.at,
      heading: player.heading,
      globals: player.globals,
      eye: own != nil and get_in(own.abilities, [:walks, :eye]) == true
    }
  end

  defp focus(%World{scene: nil}, _player), do: {0.0, 0.0}

  defp focus(world, player) do
    camera = world.scene.__cauldron__(:camera)
    followed = followed(world, Keyword.get(camera, :follow), player)

    case followed do
      %{at: at} ->
        at

      nil ->
        {columns, rows} = world.scene.__cauldron__(:size) || {0, 0}
        {columns / 2, rows / 2}
    end
  end

  defp followed(_world, nil, nil), do: nil

  defp followed(world, nil, player),
    do: world |> World.things() |> Enum.find(&(&1.player == player.id))

  defp followed(world, kind, player) do
    things = World.of_kind(world, kind)
    (player && Enum.find(things, &(&1.player == player.id))) || List.first(things)
  end

  defp lights(world) do
    for thing <- World.things(world),
        thing.kind != nil,
        light = thing.kind.__cauldron__(:kind).light,
        light != nil,
        light.while == nil or Map.get(thing, light.while) == true,
        do: %{at: thing.at, reach: light.reach, color: light.color, height: light.height}
  end

  defp outlines(world) do
    tile = Assets.tile(world.project)

    for thing <- World.things(world),
        placed <- Shapes.placed(world, thing),
        {left, top, right, bottom} = Cauldron2D.Shape.bounds(placed.shape),
        do:
          {{left / tile, top / tile, right / tile, bottom / tile},
           if(placed.role == :solid, do: {255, 120, 90, 255}, else: {120, 200, 255, 255})}
  end
end
