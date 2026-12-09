defmodule Lamplight.Client do
  @moduledoc """
  The `Cauldron.Client.Game` for the lamplit square: a village square at night, lamps high
  on their posts, a walled yard in its own darker light, and knights crossing with
  torches while you carry a lantern.

      mix lamplight

  The keys `l` and `1` to `8` step the lighting's settings, so each can be seen against
  its cost (`mix lamplight.cost` times them): `l` lighting on and off, `1` light map
  samples a tile, `2` smooth or nearest samples, `3` moving lights worked out per pixel
  or on the light map, `4` shadows, `5` how much facing away darkens, `6` the lamplight
  cut into bands, `7` ambient light by region or one color, `8` the lamps' level.

  Walk behind a house and you stay in sight: `r` steps how, a silhouette, a ghost, the
  walls fading, the walls cut away, or not at all, and `f` sets whether the knights and
  lamp posts hide you too.

  It opens isometric. WASD or the arrows walk, `Tab` changes the view, `Q`/`E` turn,
  `\\`/`Z` and `/`/`C` tilt or pitch, `T` toggles pictures against cells, `B` cycles the
  glyph sets, `M` mouse look, `+`/`-` zoom, `?` the hints, `^Q` quits.
  """

  use Cauldron2D.Client.Game

  alias Lamplight.{Art, Game, Legend, Lights, Settings}

  @impl true
  def title, do: %{name: "LAMPLIGHT", tagline: "a square at night, lit"}

  @impl true
  def atlas, do: Art.install()

  @impl true
  def actions, do: [:up, :down, :left, :right | Settings.actions()]

  @impl true
  def keymaps do
    [
      arrows:
        Map.merge(
          %{up: [:up, :w], down: [:down, :s], left: [:left, :a], right: [:right, :d]},
          Settings.keys()
        )
    ]
  end

  @impl true
  def holds, do: Enum.map([:up, :down, :left, :right], &{&1, 400})

  @impl true
  def start, do: {:play, :square}

  @impl true
  def look,
    do: %{
      projection: :iso,
      projections: [:iso, :oblique, :mode7, :first_person, :top],
      facings: 16,
      density: %{iso: 16, oblique: 16, top: 16, mode7: 6, first_person: 6}
    }

  @impl true
  def chat?, do: false

  @impl true
  def client_keys do
    %{
      back: nil,
      title: nil,
      settings: nil,
      settings_menu: nil,
      talk: nil,
      team: nil,
      watch: nil,
      chat: nil,
      guide: nil,
      projection: :tab,
      turn_left: :q,
      turn_right: :e,
      tilt_up: [:"\\", :z],
      tilt_down: [:/, :c],
      display: :t,
      glyphs: :b,
      mouse_look: :m
    }
  end

  @impl true
  def client_pad do
    %{projection: :start, display: :x, zoom_in: :right_bumper, zoom_out: :left_bumper}
  end

  @impl true
  def worlds(_props) do
    [%{id: :square, name: "The square", world: {Game, [hz: 30]}, players: 0, humans: []}]
  end

  @impl true
  def scene(%{me: nil} = view) do
    {width, height} = Legend.size()

    %{
      focus: {width / 2, height / 2},
      bounds: Legend.size(),
      cell: &Legend.cell/1,
      movers: Enum.map(view.movers, &mover(&1, view, nil)),
      lighting: Lights.lighting(%Settings{}, moving(view)),
      labels: []
    }
  end

  def scene(%{me: me} = view) do
    %{
      focus: {me.mover.x, me.mover.y},
      bounds: Legend.size(),
      cell: &Legend.cell/1,
      eye: Art.walker(me.mover.color, false),
      movers: Enum.map(view.movers, &mover(&1, view, me.mover)),
      lighting: Lights.lighting(me.settings, moving(view)),
      reveal: Settings.reveal(me.settings),
      labels: []
    }
  end

  defp moving(view),
    do: Enum.map(view.lanterns, &Lights.lantern/1) ++ Enum.map(view.torches, &Lights.torch/1)

  defp mover(mover, view, mine) do
    walking = Game.walking?(mover, view.elapsed, view.walk_hold)

    {Art.walker(mover.color, walking), {mover.x, mover.y}, mover.heading,
     %{reveal: mover == mine}}
  end

  @impl true
  def hud(%{me: nil}), do: [["watching"]]

  def hud(%{me: me}) do
    described = Settings.described(me.settings)

    [[{me.name, {232, 180, 137}}, {"  carrying a lantern", {150, 150, 165}}]] ++
      (described |> Enum.chunk_every(3) |> Enum.map(&line/1))
  end

  defp line(settings) do
    Enum.flat_map(settings, fn {key, name, value} ->
      [
        {"#{key} ", {150, 150, 165}},
        {"#{name} ", {120, 120, 135}},
        {"#{value}   ", {232, 210, 160}}
      ]
    end)
  end

  @impl true
  def listener(%{me: nil}), do: nil
  def listener(%{me: me}), do: {me.mover.x, me.mover.y}

  @impl true
  def guide do
    [
      {"the square",
       [
         %{art: :walker_crimson, name: "you", text: "carry a lantern; Tab changes the view"},
         %{art: :walker_forest, name: "knight", text: "crosses the square with a torch"},
         %{art: :pillar, name: "lamp", text: "a lamp high on its post, baked into the square"},
         %{art: :wall, name: "walls", text: "houses two stories tall, garden walls one"}
       ]}
    ]
  end
end
