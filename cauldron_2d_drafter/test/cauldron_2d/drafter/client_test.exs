defmodule Cauldron2D.Drafter.ClientTest do
  @moduledoc """
  The client's screens driven headlessly against a tiny game and a real world.
  """

  use ExUnit.Case, async: false

  alias Cauldron.{Player, World}
  alias Cauldron2D.Atlas
  alias Cauldron2D.Drafter.Client
  alias Cauldron2D.Drafter.Client.{Screens, Settings}
  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.TestGames.Dots
  alias Drafter.Test.HeadlessDriver
  alias Drafter.Widget.Registry
  alias FrenchCurve.Raster

  defmodule DotsClient do
    @moduledoc false
    use Cauldron2D.Client.Game

    def title, do: %{name: "DOTS", tagline: "little dots"}
    def start, do: :lobby
    def home, do: :dots
    def atlas, do: :dots
    def actions, do: [:left, :right]

    def keymaps,
      do: [
        wasd: %{left: [:a], right: [:d, {:mouse, :right}]},
        arrows: %{left: [:left], right: [:right]}
      ]

    def refusal_text(:already_joined), do: "you are already in it"
    def refusal_text(other), do: inspect(other)
    def player_label({:bot, n}), do: "Bot #{n}"
    def player_label("alice"), do: "red-fox-12"
    def player_label(id), do: to_string(id)

    def pages(%{served_by: %{host: host}}),
      do: [
        %{
          key: :n,
          hint: "No sound?",
          title: "Sound",
          render: fn -> [["run the player, then connect to #{host}"]] end
        }
      ]

    def pages(_props), do: []
    def toggles, do: []

    def worlds(_props) do
      humans = if Process.whereis(:dots_world), do: World.players(:dots_world), else: []

      [
        %{
          id: :main,
          name: "Main",
          world: :dots_world,
          players: length(humans),
          humans: humans,
          map: "flat"
        },
        %{id: :other, name: "Other", world: :dots_world, players: 0, map: "flat"}
      ]
    end

    def scene(view),
      do: %{
        focus: view.me.pos,
        bounds: {view.width, view.height},
        cell: fn _ -> {:floor, [], nil} end,
        movers: view.movers
      }

    def hud(view),
      do: %{
        left: [["SIDE"], ["x=#{elem(view.me.pos, 0) |> Float.round(1)}"]],
        width: 12,
        bottom: [["under the world"]]
      }

    def listener(view), do: view.me.pos
    def sounds, do: fn _ -> nil end
    def music, do: []
    def cue(_view, _screen), do: nil
    def steering, do: [:left, :right]
    def client_keys, do: %{fps: :i, display: :g, glyphs: :b, mouse_look: :m}

    def outcome(%{me: %{pos: {x, _}}}) when x > 6.0,
      do: %{
        title: "Far enough",
        lines: ["you reached x=" <> Float.to_string(Float.round(x, 1))],
        next: :same_world
      }

    def outcome(_view), do: nil

    def guide do
      [
        {"Dots",
         for(
           n <- 1..30,
           do: %{
             art: :dot,
             name: "Dot #{n}",
             text: "the #{n}th dot, which is white like the others"
           }
         )},
        {"Floor", [%{art: :floor, name: "Floor", text: "what the dots lie on"}]}
      ]
    end
  end

  defmodule AimingDotsClient do
    @moduledoc false
    use Cauldron2D.Client.Game

    def start, do: :lobby
    defdelegate title, to: DotsClient
    defdelegate atlas, to: DotsClient
    defdelegate actions, to: DotsClient
    defdelegate keymaps, to: DotsClient
    defdelegate toggles, to: DotsClient
    defdelegate worlds(props), to: DotsClient
    defdelegate scene(view), to: DotsClient
    defdelegate hud(view), to: DotsClient
    defdelegate listener(view), to: DotsClient
    defdelegate sounds, to: DotsClient
    defdelegate music, to: DotsClient
    defdelegate cue(view, screen), to: DotsClient
    defdelegate steering, to: DotsClient

    def padmap(_props), do: %{aim: [{:stick, :left}], left: [:dpad_left], right: [:dpad_right]}
  end

  setup_all do
    Atlas.new(:dots, tile: 8)
    |> Atlas.put(:floor, Raster.new(8, 8, background: {20, 20, 30, 255}),
      glyph: "· ",
      color: {60, 60, 80}
    )
    |> Atlas.put(:dot, Raster.new(8, 8, background: {250, 250, 250, 255}),
      glyph: "@ ",
      color: {250, 250, 250}
    )
    |> Atlas.install()

    Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
    Registry.register(Cauldron2D.Drafter.Surface)
    :ok
  end

  setup do
    {:ok, world} = World.start_link(game: Dots, hz: 50, name: :dots_world)
    :ok = World.pause(world)

    dir =
      Path.join(
        System.tmp_dir!(),
        "client_test_#{System.os_time(:nanosecond)}_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(dir)
    previous_config = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", Path.join(dir, "config"))

    {:ok, accounts} =
      Drafter.Accounts.start_link(path: Path.join(dir, "accounts.bin"), iterations: 1_000)

    case Drafter.Accounts.register(accounts, "alice", "correct horse") do
      :ok -> :ok
      other -> raise "register #{inspect(other)} dir=#{dir} ls=#{inspect(File.ls!(dir))}"
    end

    ctx =
      DT.start(
        %{
          game: DotsClient,
          username: "alice",
          accounts: accounts,
          sink: TuningFork.Sink.Silent,
          settings: %{display: :glyphs, pointer: false}
        },
        size: {80, 24}
      )

    on_exit(fn ->
      DT.stop(ctx)
      if Process.alive?(world), do: GenServer.stop(world)
      File.rm_rf!(dir)

      if previous_config,
        do: System.put_env("XDG_CONFIG_HOME", previous_config),
        else: System.delete_env("XDG_CONFIG_HOME")
    end)

    {:ok, ctx: ctx, world: world, accounts: accounts, config_dir: Path.join(dir, "config")}
  end

  test "a pan is kept while the scene follows the same subject and dropped when it follows another" do
    panned = %{pan: {3.0, -2.0}, subject: "alice"}
    assert Client.follow(panned, %{focus: {0.0, 0.0}, subject: "alice"}) == panned
    assert Client.follow(panned, %{focus: {0.0, 0.0}}) == panned

    assert Client.follow(panned, %{focus: {0.0, 0.0}, subject: "bob"}) == %{
             pan: {0.0, 0.0},
             subject: "bob"
           }

    assert Client.follow(%{pan: {0.0, 0.0}, subject: nil}, %{focus: {0.0, 0.0}, subject: "bob"}) ==
             %{pan: {0.0, 0.0}, subject: "bob"}
  end

  test "the session is listed under the username from mount until the client stops", %{ctx: ctx} do
    assert [%{id: "alice", kind: :terminal}] =
             Enum.filter(Cauldron.Sessions.list(), &(&1.id == "alice"))

    Cauldron.Sessions.subscribe()
    DT.stop(ctx)
    assert_receive {:cauldron_sessions, :closed, %{id: "alice"}}
    assert Enum.filter(Cauldron.Sessions.list(), &(&1.id == "alice")) == []
  end

  test "the arrow keys move the lobby's selection even though the chat line could take focus", %{
    ctx: ctx
  } do
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "▶ Main"

    DT.send_key(ctx, :down)
    assert DT.screen_text(ctx) =~ "▶ Other"

    DT.send_key(ctx, :up)
    assert DT.screen_text(ctx) =~ "▶ Main"

    DT.send_key(ctx, :j)
    assert DT.screen_text(ctx) =~ "▶ Other"
    refute DT.screen_text(ctx) =~ "j\n"
  end

  test "the wheel moves the lobby's selection and a click chooses a row, a second click joins it",
       %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "▶ Main"

    DT.send_mouse(ctx, %{type: :scroll, direction: :down, x: 5, y: 5, modifiers: []})
    assert DT.screen_text(ctx) =~ "▶ Other"

    row = ctx |> DT.screen_lines() |> Enum.find_index(&String.contains?(&1, "Main"))
    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 4, y: row, modifiers: []})
    assert DT.screen_text(ctx) =~ "▶ Main"

    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 4, y: row, modifiers: []})
    assert World.players(world) == ["alice"]
  end

  test "a name another process plays as is joined as a numbered namesake", %{
    ctx: ctx,
    world: world
  } do
    holder = self()
    :ok = Player.join(world, "alice", %{username: "alice"})
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "▶ Main"
    DT.send_key(ctx, :enter)

    assert Enum.sort(World.players(world)) == ["alice", "alice (2)"]
    assert %{pid: ^holder} = :sys.get_state(world).players["alice"]
  end

  test "a player whose world stops is taken to the lobby and told", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "▶ Main"
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]

    app = ctx.app_pid
    :erlang.trace(app, true, [:receive])
    GenServer.stop(world)
    assert_receive {:trace, ^app, :receive, {:DOWN, _ref, :process, ^world, _reason}}
    DT.sync(ctx)

    assert DT.screen_text(ctx) =~ "Main stopped"
  end

  test "a refused join is said in the lobby rather than swallowed", %{ctx: ctx, world: world} do
    GenServer.stop(world)
    seated = %{pos: {5.0, 5.0}, held: MapSet.new(), spectator: false}

    {:ok, _world} =
      World.start_link(
        game: Dots,
        hz: 50,
        name: :dots_world,
        state: %{players: %{"alice" => seated}, events: []}
      )

    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "▶ Main"
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "could not join: you are already in it"
  end

  test "pointer steering is on unless the player turned it off, and presets come in the game's order" do
    alias Cauldron2D.Drafter.Client.Settings
    assert Settings.new(DotsClient).pointer
    refute Settings.new(DotsClient, %{pointer: false}).pointer
    assert Settings.presets(DotsClient) == [:wasd, :arrows]
    assert Settings.new(DotsClient).preset == :wasd
  end

  test "a game's pages show as small buttons on the title, and the lobby's kind column and player labels are the game's" do
    served = %{
      game: DotsClient,
      username: "alice",
      pages: DotsClient.pages(%{served_by: %{host: "arcade"}}),
      keys: Client.default_keys()
    }

    tree = Screens.title(served)
    {:layout, :vertical, children, _} = tree

    assert {:layout, :horizontal, [_spacer, {:button, "No sound?  n", opts}], _} =
             List.last(children)

    assert opts[:compact] == true
    assert opts[:on_click] == {:page, :n}

    refute Enum.any?(flatten_tree(Screens.title(%{served | pages: []})), &page_button?/1)

    assert Enum.any?(labels(Screens.page(served, :n)), &(&1 =~ "connect to arcade"))

    plain =
      labels(
        Screens.lobby(%{
          game: DotsClient,
          username: "alice",
          keys: Client.default_keys(),
          chat?: true,
          lobby: %{selected: 0, messages: [], team: nil}
        })
      )

    assert Enum.any?(plain, &(&1 =~ ~r/Worlds\s+Players\s+Map/))
    refute Enum.any?(plain, &(&1 =~ "Kind"))
  end

  test "the lobby's header shows the player their own name and, when the game writes them differently, how others see them" do
    header = fn username ->
      Screens.lobby(%{
        game: DotsClient,
        username: username,
        keys: Client.default_keys(),
        chat?: true,
        lobby: %{selected: 0, messages: [], team: nil}
      })
      |> flatten_tree()
      |> Enum.find_value(fn
        {:header, text, _} -> text
        _ -> nil
      end)
    end

    assert header.("alice") =~ "alice (red-fox-12)"
    assert header.("bob") =~ "bob"
    refute header.("bob") =~ "("
  end

  test "h opens the guide from the title and the lobby, the arrows and page keys scroll it, Esc returns",
       %{ctx: ctx} do
    DT.send_key(ctx, :h)
    assert DT.screen_text(ctx) =~ "Dot 1"
    text = DT.screen_text(ctx)
    assert text =~ "Dots" and text =~ "the 1th dot"
    refute text =~ "Dot 30"
    refute text =~ "Floor"

    DT.send_key(ctx, :page_down)
    DT.send_key(ctx, :page_down)
    assert DT.screen_text(ctx) =~ "Dot 30"
    assert DT.screen_text(ctx) =~ "what the dots lie on"
    DT.send_key(ctx, :up)
    DT.send_key(ctx, :home)
    assert DT.screen_text(ctx) =~ "Dot 1"

    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "little dots"
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "Worlds"
    DT.send_key(ctx, :h)
    assert DT.screen_text(ctx) =~ "Dot 1"
    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"
  end

  test "the lobby follows players coming and going without a key being pressed", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "nobody yet"
    :ok = Player.join(world, "bob", %{})
    DT.sync(ctx)
    assert DT.screen_text(ctx) =~ "bob"
    :ok = Player.leave(world, "bob")
    DT.sync(ctx)
    assert DT.screen_text(ctx) =~ "nobody yet"
  end

  test "the lobby knows which world a screen row shows" do
    worlds = __MODULE__.ManyWorlds.worlds(%{})
    assert Screens.world_at(worlds, 0, 3) == 0
    assert Screens.world_at(worlds, 0, 2) == nil
    assert Screens.world_at(worlds, 0, 3 + Screens.lobby_window()) == nil
    assert Screens.world_at(worlds, 20, 3) == nil
    assert Screens.world_at(worlds, 20, 4) == 20 - div(Screens.lobby_window(), 2)
    assert Screens.world_at([], 0, 3) == nil
  end

  test "= and - zoom the world in and out, shown under the world, and 0 puts it back", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="
    refute DT.screen_text(ctx) =~ "zoom"

    DT.send_key(ctx, :=)
    assert DT.screen_text(ctx) =~ "zoom 2×"
    assert DT.get_state(ctx).zoom == 2
    DT.send_key(ctx, :=)
    DT.send_key(ctx, :=)
    assert DT.screen_text(ctx) =~ "zoom 4×"
    DT.send_key(ctx, :"0")
    refute DT.screen_text(ctx) =~ "zoom"
    DT.send_key(ctx, :-)
    assert DT.screen_text(ctx) =~ "zoom 1/2×"
    assert DT.get_state(ctx).zoom == 0.5
    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"
    assert DT.get_state(ctx).zoom == 1
  end

  test "watching, the arrows and a drag pan the view and the wheel zooms about the pointer; 0 recenters",
       %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :w)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="
    assert DT.get_state(ctx).watching?

    DT.send_key(ctx, :right)
    DT.send_key(ctx, :down)
    DT.sync(ctx)
    assert {dx, dy} = DT.get_state(ctx).pan
    assert dx > 0 and dy > 0

    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 10, y: 5, modifiers: []})
    DT.send_mouse(ctx, %{type: :drag, button: :left, x: 14, y: 7, modifiers: []})
    DT.send_mouse(ctx, %{type: :mouse_up, button: :left, x: 14, y: 7, modifiers: []})
    DT.sync(ctx)
    assert {dragged_x, dragged_y} = DT.get_state(ctx).pan
    assert dragged_x < dx and dragged_y < dy

    DT.send_mouse(ctx, %{type: :scroll, direction: :up, x: 4, y: 2, modifiers: []})
    DT.sync(ctx)
    assert DT.get_state(ctx).zoom == 2
    assert DT.get_state(ctx).pan != {dragged_x, dragged_y}

    DT.send_key(ctx, :"0")
    DT.sync(ctx)
    assert DT.get_state(ctx).pan == {0.0, 0.0}
    assert DT.get_state(ctx).zoom == 1
  end

  test "flying, the arrows steer rather than pan, and the wheel zooms about the ship", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="
    refute DT.get_state(ctx).watching?

    DT.send_key(ctx, :right)
    DT.sync(ctx)
    assert DT.get_state(ctx).pan == {0.0, 0.0}
    DT.send_mouse(ctx, %{type: :scroll, direction: :up, x: 4, y: 2, modifiers: []})
    DT.sync(ctx)
    assert DT.get_state(ctx).zoom == 2
    assert DT.get_state(ctx).pan == {0.0, 0.0}
  end

  test "tapping ? shows the hints until tapped again", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)

    DT.send_key(ctx, :"?")
    assert DT.screen_text(ctx) =~ "Esc  lobby"
    assert DT.screen_text(ctx) =~ "d, mouse right  right"
    assert DT.screen_text(ctx) =~ "x="

    DT.send_key(ctx, :"?")
    refute DT.screen_text(ctx) =~ "Esc  lobby"
    assert DT.screen_text(ctx) =~ "x="
  end

  test "a hud with a left column stands beside the world, its bottom rows under both", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)

    lines = DT.screen_lines(ctx)
    side = Enum.find_index(lines, &String.contains?(&1, "SIDE"))
    x = Enum.find_index(lines, &String.contains?(&1, "x="))
    under = Enum.find_index(lines, &String.contains?(&1, "under the world"))
    assert side == 0
    assert x == 1
    assert under >= 20, "the world fills the height above the bottom rows, got row #{under}"
    assert lines |> Enum.at(side) |> String.trim_leading() |> String.starts_with?("SIDE")
  end

  defmodule PlainHud do
    @moduledoc false
    def atlas, do: :dots
    def actions, do: []
    def scene(_view), do: %{focus: {0.0, 0.0}, bounds: {1, 1}, cell: fn _ -> nil end, movers: []}
    def hud(_view), do: [["a"]]
  end

  defmodule ColumnHud do
    @moduledoc false
    def atlas, do: :dots
    def actions, do: []
    def scene(_view), do: %{focus: {0.0, 0.0}, bounds: {1, 1}, cell: fn _ -> nil end, movers: []}
    def hud(_view), do: %{left: [["s"]], width: 14, bottom: [[{"b", {1, 2, 3}}]]}
  end

  defmodule ManyWorlds do
    @moduledoc false
    def title, do: %{name: "MANY", tagline: ""}

    def worlds(_props),
      do:
        for(
          n <- 1..40,
          do: %{
            id: n,
            name: "world #{String.pad_leading(Integer.to_string(n), 2, "0")}",
            world: :none,
            players: 0,
            map: "m"
          }
        )
  end

  defp labels(tree),
    do:
      tree
      |> flatten_tree()
      |> Enum.flat_map(fn
        {:label, text, _} when is_binary(text) -> [text]
        {:label, runs, _} when is_list(runs) -> [Enum.map_join(runs, "", &elem(&1, 0))]
        _ -> []
      end)

  defp flatten_tree({:layout, _, children, _}), do: Enum.flat_map(children, &flatten_tree/1)
  defp flatten_tree(other), do: [other]

  defp page_button?({:button, _text, opts}), do: match?({:page, _}, opts[:on_click])
  defp page_button?(_node), do: false

  defp chat_delivered(ctx, room) do
    Cauldron.Chat.history(room)
    DT.sync(ctx)
  end

  defmodule KindsOfWorld do
    @moduledoc false
    def title, do: %{name: "KINDS", tagline: ""}

    def worlds(_props) do
      [
        %{
          id: :flag,
          name: "flag",
          world: :none,
          players: 2,
          map: "Four Flags",
          note: "300×300, 4 bots",
          teams: [1, 2, 3, 4],
          kind: {"capture the flag", {111, 227, 154}}
        },
        %{
          id: :ring,
          name: "ring",
          world: :none,
          players: 0,
          map: "The Ring",
          note: "80×80, 2 bots",
          teams: [],
          kind: {"free for all", {255, 184, 77}}
        },
        %{
          id: :odd,
          name: "odd",
          world: :none,
          players: 0,
          map: "Odd",
          note: nil,
          teams: [],
          kind: "king of the hill"
        }
      ]
    end
  end

  test "the lobby lists worlds in columns — name, kind, who is flying, map — and describes the chosen one beside them" do
    lobby = fn selected ->
      labels(
        Screens.lobby(%{
          game: KindsOfWorld,
          username: "alice",
          keys: Client.default_keys(),
          chat?: true,
          lobby: %{selected: selected, messages: [], team: nil}
        })
      )
    end

    first = lobby.(0)
    assert Enum.any?(first, &(&1 =~ ~r/Worlds\s+Kind\s+Players\s+Map/))
    assert Enum.any?(first, &(&1 =~ ~r/▶ flag\s+capture the flag\s+2 players\s+Four Flags/))
    assert Enum.any?(first, &(&1 =~ ~r/  ring\s+free for all\s+nobody\s+The Ring/))
    assert Enum.any?(first, &(&1 =~ ~r/  odd\s+king of the hill\s+nobody\s+Odd\s*$/))
    assert Enum.any?(first, &(&1 =~ "teams 1, 2, 3, 4"))
    assert Enum.any?(first, &(&1 =~ "capture the flag"))

    second = lobby.(1)
    assert Enum.any?(second, &(&1 =~ "▶ ring"))
    refute Enum.any?(second, &(&1 =~ "teams 1"))
  end

  test "the lobby shows a window of the worlds around the selection, saying how many more lie either side" do
    lobby = fn selected ->
      labels(
        Screens.lobby(%{
          game: ManyWorlds,
          username: "alice",
          keys: Client.default_keys(),
          chat?: true,
          lobby: %{selected: selected, messages: [], team: nil}
        })
      )
    end

    top = lobby.(0)
    assert Enum.any?(top, &(&1 =~ "▶ world 01"))
    refute Enum.any?(top, &(&1 =~ "world 20"))
    assert Enum.any?(top, &(&1 =~ ~r/▼ \d+ more/))
    refute Enum.any?(top, &(&1 =~ "▲"))

    middle = lobby.(20)
    assert Enum.any?(middle, &(&1 =~ "▶ world 21"))
    assert Enum.any?(middle, &(&1 =~ ~r/▲ \d+ more/))
    assert Enum.any?(middle, &(&1 =~ ~r/▼ \d+ more/))

    last = lobby.(39)
    assert Enum.any?(last, &(&1 =~ "▶ world 40"))
    refute Enum.any?(last, &(&1 =~ "▼"))
  end

  test "the world screen lays a plain hud under the world and a column hud beside it" do
    state = fn game ->
      %{
        game: game,
        view: %{},
        settings: Settings.new(DotsClient),
        talk: [],
        talking?: false,
        help?: false,
        local_world: nil,
        picture: []
      }
    end

    assert {:layout, :vertical, [{:cauldron_surface, _}, {:label, [{"a", %{}}], _}], _} =
             Screens.play(state.(PlainHud))

    assert {:layout, :vertical,
            [
              {:layout, :horizontal,
               [
                 {:layout, :vertical, [{:label, [{"s", %{}}], _}], column},
                 {:cauldron_surface, _}
               ], _},
              {:label, [{"b", %{fg: {1, 2, 3}}}], _}
            ], _} =
             Screens.play(state.(ColumnHud))

    assert column[:width] == 14
  end

  test "the fps key shows the frames a second from the world, and hides them again", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    refute DT.screen_text(ctx) =~ "frames/s"

    DT.send_key(ctx, :i)
    assert DT.screen_text(ctx) =~ "frames/s from the world"

    DT.send_key(ctx, :"?")
    assert DT.screen_text(ctx) =~ "i  frames/s"

    DT.send_key(ctx, :i)
    refute DT.screen_text(ctx) =~ "frames/s from the world"
  end

  test "escape walks back to the title and out", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]

    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"
    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "little dots"
    app = ctx.app_monitor
    HeadlessDriver.inject_event({:key, :escape})
    assert_receive {:DOWN, ^app, :process, _pid, _reason}
  end

  test "^Q leaves the world for the lobby, and the lobby for the title", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]

    DT.send_key(ctx, :q)
    DT.sync(ctx)
    assert World.players(world) == ["alice"]

    DT.send_key(ctx, :q, [:ctrl])
    assert World.players(world) == []
    assert DT.screen_text(ctx) =~ "Worlds"

    DT.send_key(ctx, :q, [:ctrl])
    assert DT.screen_text(ctx) =~ "little dots"
  end

  test "held keys move the player and escape returns to the lobby", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]

    HeadlessDriver.inject_event({:key_release_support, true})
    HeadlessDriver.inject_event({:key_down, :d, []})
    DT.sync(ctx)
    :ok = World.step(world, 10)
    %{players: %{"alice" => %{pos: {x, _}}}} = World.snapshot(world)
    assert x > 5.0

    HeadlessDriver.inject_event({:key_up, :d, []})
    DT.sync(ctx)
    :ok = World.step(world, 1)
    %{players: %{"alice" => %{pos: {settled, _}}}} = World.snapshot(world)
    :ok = World.step(world, 10)
    %{players: %{"alice" => %{pos: {still, _}}}} = World.snapshot(world)
    assert_in_delta settled, still, 0.001

    DT.send_key(ctx, :escape)
    assert World.players(world) == []
    assert DT.screen_text(ctx) =~ "Worlds"
  end

  test "the pointer steers only when pointer steering is on", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    HeadlessDriver.inject_event({:mouse, %{type: :move, x: 30, y: 3, button: nil, modifiers: []}})

    DT.sync(ctx)
    :ok = World.step(world, 1)
    assert %{players: %{"alice" => %{aim: nil}}} = World.snapshot(world)

    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "Pointer steering   off"
    for _ <- 1..3, do: DT.send_key(ctx, :down)
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Pointer steering   on"
    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"
    DT.send_key(ctx, :enter)
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    HeadlessDriver.inject_event({:mouse, %{type: :move, x: 30, y: 3, button: nil, modifiers: []}})

    DT.sync(ctx)
    :ok = World.step(world, 1)
    assert %{players: %{"alice" => %{aim: {_, _}}}} = World.snapshot(world)
  end

  test "settings rebind a key with Enter and are saved to the account and to disk", %{
    ctx: ctx,
    accounts: accounts,
    config_dir: config_dir
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "Controls"
    assert DT.screen_text(ctx) =~ "[wasd]"
    assert DT.screen_text(ctx) =~ "left: a"

    DT.send_key(ctx, :enter)
    refute DT.screen_text(ctx) =~ "press a key", "Enter on the preset row rebinds nothing"
    DT.send_key(ctx, :down)
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "press a key"
    DT.send_key(ctx, :h)
    assert DT.screen_text(ctx) =~ "left: a, h"
    DT.send_key(ctx, :backspace)
    assert DT.screen_text(ctx) =~ "left: a\n"
    DT.send_key(ctx, :backspace)
    assert DT.screen_text(ctx) =~ ~r/left: *\n/
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :h)
    assert DT.screen_text(ctx) =~ "left: h\n"

    DT.send_key(ctx, :up)
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "[arrows]"
    assert DT.screen_text(ctx) =~ "left: left"
    DT.send_key(ctx, :left)
    assert DT.screen_text(ctx) =~ "[wasd]"
    DT.send_key(ctx, :down)
    DT.send_key(ctx, :backspace)
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :h)
    assert DT.screen_text(ctx) =~ "left: h\n"

    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"

    assert {:ok, %{props: %{settings: %{bindings: %{left: [:h]}}}}} =
             Drafter.Accounts.fetch(accounts, "alice")

    assert File.exists?(Path.join([config_dir, "dots", "alice.settings"]))

    assert %{bindings: %{left: [:h]}} =
             Settings.load(DotsClient, "alice") |> Map.from_struct()

    alias Cauldron2D.Drafter.Client.Settings
    desktop = Settings.load(DotsClient, "alice", %{}, kind: :desktop)
    assert desktop.bindings.left == [:a]

    :ok =
      Settings.save(Settings.nudge(desktop, :sfx, -0.5), DotsClient, "alice", accounts,
        kind: :desktop
      )

    assert File.exists?(Path.join([config_dir, "dots", "alice.desktop.settings"]))

    assert {:ok, %{props: %{settings_desktop: %{sfx: sfx}, settings: %{bindings: %{left: [:h]}}}}} =
             Drafter.Accounts.fetch(accounts, "alice")

    assert sfx < 0.5
    assert Settings.load(DotsClient, "alice", %{}, kind: :desktop).sfx == sfx
    assert Settings.load(DotsClient, "alice").sfx > 0.5
  end

  test "under the kitty protocol Enter starts a rebind without binding itself, and Escape cancels",
       %{ctx: ctx} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "left: a"
    DT.send_key(ctx, :down)

    HeadlessDriver.inject_event({:key_release_support, true})

    for event <- [{:key, :enter}, {:key_down, :enter, []}, {:key_up, :enter, []}],
        do: HeadlessDriver.inject_event(event)

    DT.sync(ctx)
    assert DT.screen_text(ctx) =~ "press a key"

    for event <- [{:key, :escape}, {:key_down, :escape, []}, {:key_up, :escape, []}],
        do: HeadlessDriver.inject_event(event)

    DT.sync(ctx)
    assert DT.screen_text(ctx) =~ "left: a"
    refute DT.screen_text(ctx) =~ "press a key"

    for event <- [
          {:key, :enter},
          {:key_down, :enter, []},
          {:key_up, :enter, []},
          {:key, :h},
          {:key_down, :h, []},
          {:key_up, :h, []}
        ],
        do: HeadlessDriver.inject_event(event)

    DT.sync(ctx)
    assert DT.screen_text(ctx) =~ "left: a, h"
  end

  test "settings open from the title and return to it", %{ctx: ctx} do
    assert DT.screen_text(ctx) =~ "s  settings"
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "Controls"
    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "little dots"
  end

  test "settings open over the world with Tab, keep the player in the world, and return", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]

    DT.send_key(ctx, :tab)
    assert DT.screen_text(ctx) =~ "Controls"
    assert World.players(world) == ["alice"]
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "[arrows]"

    DT.send_key(ctx, :escape)
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="
    assert World.players(world) == ["alice"]

    HeadlessDriver.inject_event({:key_release_support, true})
    HeadlessDriver.inject_event({:key_down, :right, []})
    DT.sync(ctx)
    :ok = World.step(world, 10)
    %{players: %{"alice" => %{pos: {x, _}}}} = World.snapshot(world)
    assert x > 5.0, "the new preset's keys steer after returning from settings"
  end

  test "chat reaches the lobby", %{ctx: ctx} do
    :ok = Cauldron.Chat.join(:lobby)
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :c)
    for key <- [:h, :i], do: DT.send_key(ctx, key)
    DT.send_key(ctx, :enter)
    assert_receive {:chat, :lobby, %{from: "red-fox-12", text: "hi"}}
    chat_delivered(ctx, :lobby)
    assert DT.screen_text(ctx) =~ "red-fox-12: hi"
  end

  test "the lobby's chat box keeps the newest line in view", %{ctx: ctx} do
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "▶ Main"
    tag = System.unique_integer([:positive])
    for n <- 1..6, do: Cauldron.Chat.say(:lobby, "bob", "line #{tag}-#{n}")
    chat_delivered(ctx, :lobby)
    assert DT.screen_text(ctx) =~ "bob: line #{tag}-6"
  end

  test "every settings item is reachable with the cursor and changed with the arrows", %{ctx: ctx} do
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "Controls"
    assert DT.screen_text(ctx) =~ "↑ ↓  choose"

    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "[arrows]"
    for _ <- 1..3, do: DT.send_key(ctx, :down)
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Pointer steering   on"
    DT.send_key(ctx, :down)
    DT.send_key(ctx, :left)
    assert DT.screen_text(ctx) =~ "75%"
    DT.send_key(ctx, :down)
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "45%"
    DT.send_key(ctx, :down)
    DT.send_key(ctx, :left)
    assert DT.screen_text(ctx) =~ "▶ Voices"
    assert DT.screen_text(ctx) =~ "90%"

    DT.send_key(ctx, :down)
    DT.send_key(ctx, :left)
    assert DT.screen_text(ctx) =~ "▶ Ambience"
    assert DT.screen_text(ctx) =~ "60%"

    DT.send_key(ctx, :down)
    assert DT.screen_text(ctx) =~ "▶ Display   glyphs"
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Display   pixels where the terminal has them"

    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Display   braille"
    DT.send_key(ctx, :down)

    if Code.ensure_loaded?(CauldronGPU.Host) do
      assert DT.screen_text(ctx) =~ "▶ Drawing   graphics card if there is one"
      DT.send_key(ctx, :right)
      assert DT.screen_text(ctx) =~ "Drawing   software only"
      DT.send_key(ctx, :down)
    end

    app = ctx.app_pid
    :erlang.trace(app, true, [:receive])
    assert DT.screen_text(ctx) =~ "▶ Frame rate   auto"
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Frame rate   15 fps"
    assert_received {:trace, ^app, :receive, {:set_refresh_rate, "15fps"}}
    DT.send_key(ctx, :left)
    assert DT.screen_text(ctx) =~ "Frame rate   auto"
    assert_received {:trace, ^app, :receive, {:set_refresh_rate, "30fps"}}
    DT.send_key(ctx, :down)
    assert DT.screen_text(ctx) =~ "▶ Controls"
  end

  test "braille is a display choice the world draws with", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :s)
    for _ <- 1..8, do: DT.send_key(ctx, :down)
    DT.send_key(ctx, :right)
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Display   braille"
    DT.send_key(ctx, :escape)
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ ~r/[\x{2801}-\x{28FF}]/u
  end

  test "a bound mouse button holds its action from press to release", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    HeadlessDriver.inject_event(
      {:mouse, %{type: :mouse_down, button: :right, x: 10, y: 3, modifiers: []}}
    )

    DT.sync(ctx)
    :ok = World.step(world, 10)
    %{players: %{"alice" => %{pos: {x, _}}}} = World.snapshot(world)
    assert x > 5.0

    HeadlessDriver.inject_event(
      {:mouse, %{type: :mouse_up, button: :right, x: 10, y: 3, modifiers: []}}
    )

    DT.sync(ctx)
    :ok = World.step(world, 1)
    %{players: %{"alice" => %{pos: {settled, _}}}} = World.snapshot(world)
    :ok = World.step(world, 10)
    %{players: %{"alice" => %{pos: {still, _}}}} = World.snapshot(world)
    assert_in_delta settled, still, 0.001
  end

  test "a binding can be rebound to a mouse button", %{ctx: ctx} do
    DT.send_key(ctx, :s)
    assert DT.screen_text(ctx) =~ "left: a"
    DT.send_key(ctx, :down)
    DT.send_key(ctx, :enter)
    assert DT.screen_text(ctx) =~ "press a key"

    HeadlessDriver.inject_event(
      {:mouse, %{type: :mouse_down, button: :left, x: 1, y: 1, modifiers: []}}
    )

    DT.sync(ctx)
    assert DT.screen_text(ctx) =~ "left: a, mouse left"
  end

  test "when the game says it is over, the summary shows and Enter returns to the lobby", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]

    HeadlessDriver.inject_event({:key_release_support, true})
    HeadlessDriver.inject_event({:key_down, :d, []})
    DT.sync(ctx)
    DT.step(ctx, world, 20)

    assert DT.screen_text(ctx) =~ "Far enough"
    assert DT.screen_text(ctx) =~ "you reached"
    assert DT.screen_text(ctx) =~ "Enter  Main again"
    assert World.players(world) == []

    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    DT.send_key(ctx, :escape)
    assert DT.screen_text(ctx) =~ "Worlds"
  end

  test "a steering key takes the aim away from the pointer until it moves again", %{
    ctx: ctx,
    world: world
  } do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :s)
    for _ <- 1..3, do: DT.send_key(ctx, :down)
    DT.send_key(ctx, :right)
    assert DT.screen_text(ctx) =~ "Pointer steering   on"
    DT.send_key(ctx, :escape)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    HeadlessDriver.inject_event({:mouse, %{type: :move, x: 30, y: 3, modifiers: []}})
    DT.sync(ctx)
    :ok = World.step(world, 1)
    assert %{players: %{"alice" => %{aim: {_, _}}}} = World.snapshot(world)

    DT.send_key(ctx, :a)
    :ok = World.step(world, 1)
    assert %{players: %{"alice" => %{aim: nil}}} = World.snapshot(world)

    HeadlessDriver.inject_event({:mouse, %{type: :move, x: 31, y: 3, modifiers: []}})
    DT.sync(ctx)
    :ok = World.step(world, 1)
    assert %{players: %{"alice" => %{aim: {_, _}}}} = World.snapshot(world)
  end

  test "t opens a talk line in the world; what is said reaches everyone in it and keys do not steer meanwhile",
       %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    DT.send_key(ctx, :t)
    assert DT.screen_text(ctx) =~ "say:"
    for key <- [:d, :d, :d], do: DT.send_key(ctx, key)
    :ok = World.step(world, 10)
    %{players: %{"alice" => %{pos: {x, _}}}} = World.snapshot(world)
    assert_in_delta x, 5.0, 0.001
    :ok = Cauldron.Chat.join({:world, "main"})
    DT.send_key(ctx, :enter)
    assert_receive {:chat, {:world, "main"}, %{from: "red-fox-12", text: "ddd"}}
    chat_delivered(ctx, {:world, "main"})
    assert DT.screen_text(ctx) =~ "red-fox-12: ddd"
    refute DT.screen_text(ctx) =~ "say:"
  end
end

defmodule Cauldron2D.Drafter.ClientControllerTest do
  @moduledoc """
  A game controller's events steer the world through the client's pad.
  """

  use ExUnit.Case, async: false

  alias Cauldron.World
  alias Cauldron2D.Atlas
  alias Cauldron2D.Drafter.Client
  alias Cauldron2D.Drafter.ClientTest.DotsClient
  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.TestGames.Dots
  alias Drafter.Test.HeadlessDriver
  alias Drafter.Widget.Registry
  alias FrenchCurve.Raster

  setup_all do
    Atlas.new(:dots, tile: 8)
    |> Atlas.put(:floor, Raster.new(8, 8, background: {20, 20, 30, 255}),
      glyph: "· ",
      color: {60, 60, 80}
    )
    |> Atlas.put(:dot, Raster.new(8, 8, background: {250, 250, 250, 255}),
      glyph: "@ ",
      color: {250, 250, 250}
    )
    |> Atlas.install()

    Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
    Registry.register(Cauldron2D.Drafter.Surface)
    :ok
  end

  setup do
    {:ok, world} = World.start_link(game: Dots, hz: 50, name: :dots_world)
    :ok = World.pause(world)

    dir = Path.join(System.tmp_dir!(), "client_pad_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    previous_config = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", Path.join(dir, "config"))

    ctx =
      DT.start(
        %{
          game: DotsClient,
          username: "alice",
          sink: TuningFork.Sink.Silent,
          settings: %{display: :glyphs, pointer: false}
        },
        size: {80, 24}
      )

    on_exit(fn ->
      DT.stop(ctx)
      if Process.alive?(world), do: GenServer.stop(world)
      File.rm_rf!(dir)

      if previous_config,
        do: System.put_env("XDG_CONFIG_HOME", previous_config),
        else: System.delete_env("XDG_CONFIG_HOME")
    end)

    {:ok, ctx: ctx, world: world}
  end

  defp pad(ctx, event) do
    HeadlessDriver.inject_event({:controller, event})
    DT.sync(ctx)
  end

  test "the left stick and the d-pad hold the game's steering actions, at the stick's strength",
       %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    pad(ctx, %{type: :connected, device: 0, name: "Pad"})
    pad(ctx, %{type: :axis, device: 0, axis: :left_x, value: 0.75})

    assert %{held: held, strength: %{right: 0.75}} = DT.get_state(ctx).last_input
    assert MapSet.to_list(held) == [:right]

    pad(ctx, %{type: :axis, device: 0, axis: :left_x, value: 0.0})
    pad(ctx, %{type: :button, device: 0, button: :dpad_left, pressed: true})

    assert %{held: held} = DT.get_state(ctx).last_input
    assert MapSet.to_list(held) == [:left]
    refute Map.has_key?(DT.get_state(ctx).last_input, :strength)

    pad(ctx, %{type: :disconnected, device: 0})
    assert MapSet.size(DT.get_state(ctx).last_input.held) == 0
  end

  test "a stick bound to aim aims a fixed way ahead of the focus in the direction it is pushed, and lets go when centered",
       %{ctx: plain, world: world} do
    DT.stop(plain)

    ctx =
      DT.start(
        %{
          game: Cauldron2D.Drafter.ClientTest.AimingDotsClient,
          username: "bob",
          sink: TuningFork.Sink.Silent,
          settings: %{display: :glyphs, pointer: true}
        },
        size: {80, 24}
      )

    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert "bob" in World.players(world)
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    pad(ctx, %{type: :connected, device: 0, name: "Pad"})
    pad(ctx, %{type: :axis, device: 0, axis: :left_x, value: 0.0})
    pad(ctx, %{type: :axis, device: 0, axis: :left_y, value: -1.0})

    state = DT.get_state(ctx)
    {fx, fy} = Client.focus(state, Client.scene(state))
    assert %{held: held, aim: {ax, ay}} = state.last_input
    assert MapSet.size(held) == 0
    assert_in_delta ax, fx, 0.01
    assert_in_delta ay, fy - 8.0, 0.01

    pad(ctx, %{type: :axis, device: 0, axis: :left_y, value: 0.0})
    assert DT.get_state(ctx).last_input.aim == nil

    pad(ctx, %{type: :button, device: 0, button: :dpad_left, pressed: true})
    assert MapSet.to_list(DT.get_state(ctx).last_input.held) == [:left]
    DT.stop(ctx)
  end

  test "in the lobby the d-pad moves the selection and A joins", %{ctx: ctx, world: world} do
    DT.send_key(ctx, :enter)
    assert DT.get_state(ctx).screen == :lobby

    pad(ctx, %{type: :button, device: 0, button: :dpad_down, pressed: true})
    pad(ctx, %{type: :button, device: 0, button: :dpad_down, pressed: false})
    assert DT.get_state(ctx).lobby.selected == 1

    pad(ctx, %{type: :button, device: 0, button: :dpad_up, pressed: true})
    pad(ctx, %{type: :button, device: 0, button: :dpad_up, pressed: false})
    assert DT.get_state(ctx).lobby.selected == 0

    pad(ctx, %{type: :button, device: 0, button: :a, pressed: true})
    assert World.players(world) == ["alice"]
  end
end

defmodule Cauldron2D.Drafter.Client.SettingsDisplayTest do
  use ExUnit.Case, async: true

  alias Cauldron2D.Drafter.Client.Settings

  test "the display choices run auto, braille, the glyph sets, glyphs, and wrap" do
    settings = Settings.new(Cauldron2D.Drafter.ClientTest.DotsClient, %{})

    displays =
      Enum.scan(1..7, settings, fn _, acc -> Settings.step_display(acc, 1) end)
      |> Enum.map(& &1.display)

    assert displays == [:braille, :half, :quad, :sextant, :octant, :glyphs, :auto]
  end

  test "a glyph set is the surface mode of its name" do
    settings = Settings.new(Cauldron2D.Drafter.ClientTest.DotsClient, %{display: :octant})

    assert Settings.surface_mode(settings) == :octant
    assert Settings.surface_mode(%{settings | display: :glyphs}) == :text
  end
end

defmodule Cauldron2D.Drafter.ClientProjectionTest do
  @moduledoc """
  The world's projection, turned and tilted from the keys and the pad.
  """

  use ExUnit.Case, async: false

  alias Cauldron.World
  alias Cauldron2D.Atlas
  alias Cauldron2D.Drafter.Client
  alias Cauldron2D.Drafter.ClientTest.DotsClient
  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.TestGames.Dots
  alias Drafter.Test.HeadlessDriver
  alias Drafter.Widget.Registry
  alias FrenchCurve.Raster

  setup_all do
    Atlas.new(:dots, tile: 8)
    |> Atlas.put(:floor, Raster.new(8, 8, background: {20, 20, 30, 255}),
      glyph: "· ",
      color: {60, 60, 80}
    )
    |> Atlas.put(:dot, Raster.new(8, 8, background: {250, 250, 250, 255}),
      glyph: "@ ",
      color: {250, 250, 250}
    )
    |> Atlas.install()

    Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
    Registry.register(Cauldron2D.Drafter.Surface)
    :ok
  end

  setup do
    {:ok, world} = World.start_link(game: Dots, hz: 50, name: :dots_world)
    :ok = World.pause(world)
    dir = Path.join(System.tmp_dir!(), "client_look_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    previous_config = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", Path.join(dir, "config"))

    ctx =
      DT.start(
        %{
          game: DotsClient,
          username: "alice",
          sink: TuningFork.Sink.Silent,
          settings: %{display: :octant, pointer: false}
        },
        size: {80, 24}
      )

    on_exit(fn ->
      DT.stop(ctx)
      if Process.alive?(world), do: GenServer.stop(world)
      File.rm_rf!(dir)

      if previous_config,
        do: System.put_env("XDG_CONFIG_HOME", previous_config),
        else: System.delete_env("XDG_CONFIG_HOME")
    end)

    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="

    {:ok, ctx: ctx, world: world}
  end

  defp pad(ctx, event) do
    HeadlessDriver.inject_event({:controller, event})
    DT.sync(ctx)
  end

  test "v cycles the projection through top, isometric and first person, shown under the world",
       %{ctx: ctx} do
    assert DT.get_state(ctx).look.projection == :top

    DT.send_key(ctx, :v)
    DT.sync(ctx)
    assert DT.get_state(ctx).look.projection == :iso
    assert DT.screen_text(ctx) =~ "isometric"

    DT.send_key(ctx, :v)
    DT.sync(ctx)
    assert DT.get_state(ctx).look.projection == :first_person
    assert DT.screen_text(ctx) =~ "first person"

    DT.send_key(ctx, :v)
    DT.sync(ctx)
    assert DT.get_state(ctx).look.projection == :top
  end

  test "the brackets turn the isometric view and the quotes tilt it", %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :"]")
    DT.sync(ctx)
    assert DT.get_state(ctx).look.facing == 1

    DT.send_key(ctx, :"[")
    DT.send_key(ctx, :"[")
    DT.sync(ctx)
    assert DT.get_state(ctx).look.facing == 3

    DT.send_key(ctx, :"'")
    DT.sync(ctx)
    assert DT.get_state(ctx).look.tilt > 1.0
  end

  test "in first person the brackets turn the eye and the quotes pitch it", %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :"]")
    assert DT.get_state(ctx).look.heading > 0.0

    DT.send_key(ctx, :";")
    assert DT.get_state(ctx).look.pitch < 0.0
  end

  test "in first person a drag turns and pitches the eye, and the pointer alone does not",
       %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :v)
    DT.sync(ctx)
    assert DT.get_state(ctx).look.projection == :first_person

    DT.send_mouse(ctx, %{type: :move, x: 20, y: 10, modifiers: []})
    DT.sync(ctx)
    before = DT.get_state(ctx).look

    DT.send_mouse(ctx, %{type: :move, x: 30, y: 14, modifiers: []})
    DT.sync(ctx)
    assert DT.get_state(ctx).look.heading == before.heading, "a bare move must not steer"

    DT.send_mouse(ctx, %{type: :mouse_down, button: :left, x: 30, y: 14, modifiers: []})
    DT.send_mouse(ctx, %{type: :drag, button: :left, x: 40, y: 18, modifiers: []})
    DT.sync(ctx)
    dragged = DT.get_state(ctx).look

    assert dragged.heading > before.heading
    assert dragged.pitch < before.pitch

    DT.send_mouse(ctx, %{type: :drag, button: :left, x: 20, y: 10, modifiers: []})
    DT.sync(ctx)
    back = DT.get_state(ctx).look

    assert back.heading < dragged.heading
    assert back.pitch > dragged.pitch
  end

  test "start cycles the projection and the bumpers turn, as the game's client_pad may rebind",
       %{ctx: ctx} do
    pad(ctx, %{type: :button, device: 0, button: :start, pressed: true})
    assert DT.get_state(ctx).look.projection == :iso

    pad(ctx, %{type: :button, device: 0, button: :right_bumper, pressed: true})
    assert DT.get_state(ctx).look.facing == 1
  end

  test "in the isometric view the right stick nudges the aim a tile at a time, turned with the facing",
       %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :"]")
    DT.sync(ctx)

    pad(ctx, %{type: :axis, device: 0, axis: :right_x, value: 1.0})
    {fx, fy} = DT.get_state(ctx).view.me.pos
    assert %{aim: {ax, ay}} = DT.get_state(ctx).last_input
    assert_in_delta ax, fx, 0.001
    assert_in_delta ay, fy + 1, 0.001

    DT.send_mouse(ctx, %{type: :move, x: 10, y: 5, modifiers: []})
    DT.sync(ctx)
    assert DT.get_state(ctx).party.controls.aim == nil
  end

  test "mouse look turns the eye with the pointer in first person once switched on",
       %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :v)
    DT.sync(ctx)
    before = DT.get_state(ctx).look.heading

    DT.send_mouse(ctx, %{type: :move, x: 10, y: 5, modifiers: []})
    DT.send_mouse(ctx, %{type: :move, x: 20, y: 5, modifiers: []})
    DT.sync(ctx)
    assert DT.get_state(ctx).look.heading == before

    DT.send_key(ctx, :m)
    DT.send_mouse(ctx, %{type: :move, x: 30, y: 8, modifiers: []})
    DT.sync(ctx)
    assert DT.get_state(ctx).look.heading > before
    assert DT.get_state(ctx).look.pitch < 0.0
  end

  test "the display keys toggle pictures against glyph sets and cycle the sets", %{ctx: ctx} do
    assert DT.get_state(ctx).settings.display == :octant

    DT.send_key(ctx, :b)
    DT.sync(ctx)
    assert DT.get_state(ctx).settings.display == :half

    DT.send_key(ctx, :g)
    DT.sync(ctx)
    assert DT.get_state(ctx).settings.display == :auto

    DT.send_key(ctx, :g)
    DT.sync(ctx)
    assert DT.get_state(ctx).settings.display == :half
  end
end

defmodule Cauldron2D.Drafter.ClientSteeringTest do
  @moduledoc """
  The four direction actions are steered for the projection in use before they reach
  the world: turned with the isometric view, and along the eye in first person.
  """

  use ExUnit.Case, async: false

  alias Cauldron.World
  alias Cauldron2D.Atlas
  alias Cauldron2D.Drafter.Client
  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.TestGames.Dots
  alias Drafter.Test.HeadlessDriver
  alias Drafter.Widget.Registry
  alias FrenchCurve.Raster

  defmodule FourWays do
    @moduledoc false
    use Cauldron2D.Client.Game

    def title, do: %{name: "FOUR", tagline: "ways"}
    def atlas, do: :dots
    def actions, do: [:left, :right, :up, :down]

    def keymaps,
      do: [arrows: %{left: [:left], right: [:right], up: [:up], down: [:down]}]

    def toggles, do: []

    def worlds(_props),
      do: [%{id: :main, name: "Main", world: :dots_world, players: 0, humans: [], map: "flat"}]

    def scene(view),
      do: %{
        focus: view.me.pos,
        bounds: {view.width, view.height},
        cell: fn _ -> {:floor, [], nil} end,
        movers: view.movers
      }

    def hud(_view), do: [["x="]]
    def listener(view), do: view.me.pos
    def sounds, do: fn _ -> nil end
    def music, do: []
    def cue(_view, _screen), do: nil
  end

  setup_all do
    Atlas.new(:dots, tile: 8)
    |> Atlas.put(:floor, Raster.new(8, 8, background: {20, 20, 30, 255}), glyph: "· ")
    |> Atlas.put(:dot, Raster.new(8, 8, background: {250, 250, 250, 255}), glyph: "@ ")
    |> Atlas.install()

    Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
    Registry.register(Cauldron2D.Drafter.Surface)
    :ok
  end

  setup do
    {:ok, world} = World.start_link(game: Dots, hz: 50, name: :dots_world)
    :ok = World.pause(world)
    dir = Path.join(System.tmp_dir!(), "client_steer_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    previous_config = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", Path.join(dir, "config"))

    ctx =
      DT.start(
        %{
          game: FourWays,
          username: "alice",
          sink: TuningFork.Sink.Silent,
          settings: %{display: :glyphs, pointer: false}
        },
        size: {80, 24}
      )

    on_exit(fn ->
      DT.stop(ctx)
      if Process.alive?(world), do: GenServer.stop(world)
      File.rm_rf!(dir)

      if previous_config,
        do: System.put_env("XDG_CONFIG_HOME", previous_config),
        else: System.delete_env("XDG_CONFIG_HOME")
    end)

    DT.send_key(ctx, :enter)
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    DT.step(ctx, world)
    assert DT.screen_text(ctx) =~ "x="
    {:ok, ctx: ctx}
  end

  defp held(ctx),
    do: ctx |> DT.get_state() |> Map.fetch!(:last_input) |> Map.fetch!(:held) |> MapSet.to_list()

  test "top down, a direction is sent as pressed", %{ctx: ctx} do
    DT.send_key(ctx, :left)
    DT.sync(ctx)
    assert held(ctx) == [:left]
  end

  test "isometric, a direction is turned with the view", %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :"]")
    DT.sync(ctx)
    assert DT.get_state(ctx).look == %{DT.get_state(ctx).look | projection: :iso, facing: 1}

    DT.send_key(ctx, :left)
    DT.sync(ctx)
    assert held(ctx) == [:up]
  end

  test "first person, the directions go as held with the eye's heading beside them", %{ctx: ctx} do
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :v)
    DT.send_key(ctx, :"]")
    DT.sync(ctx)

    DT.send_key(ctx, :up)
    DT.sync(ctx)
    assert held(ctx) == [:up]
    assert_in_delta DT.get_state(ctx).last_input.heading, :math.pi() / 12, 1.0e-9
  end
end

defmodule Cauldron2D.Drafter.ClientFlowTest do
  @moduledoc """
  Where the client starts and where back goes, as the game's `start/0` or the mount
  prop says: the lobby flow with or without a title, straight into a world, or a
  function of the game's own.
  """

  use ExUnit.Case, async: false

  alias Cauldron.World
  alias Cauldron2D.Atlas
  alias Cauldron2D.Drafter.Client
  alias Cauldron2D.Drafter.ClientTest.DotsClient
  alias Cauldron2D.Drafter.Test, as: DT
  alias Cauldron2D.TestGames.Dots
  alias Drafter.Test.HeadlessDriver
  alias Drafter.Widget.Registry
  alias FrenchCurve.Raster

  defmodule Direct do
    @moduledoc false
    use Cauldron2D.Client.Game

    defdelegate title, to: DotsClient
    defdelegate atlas, to: DotsClient
    defdelegate actions, to: DotsClient
    defdelegate keymaps, to: DotsClient
    defdelegate toggles, to: DotsClient
    defdelegate worlds(props), to: DotsClient
    defdelegate scene(view), to: DotsClient
    defdelegate hud(view), to: DotsClient
    defdelegate listener(view), to: DotsClient
    defdelegate sounds, to: DotsClient
    defdelegate music, to: DotsClient
    defdelegate cue(view, screen), to: DotsClient
    def start, do: {:play, :other}
  end

  defmodule Plain do
    @moduledoc false
    use Cauldron2D.Client.Game

    defdelegate title, to: DotsClient
    defdelegate atlas, to: DotsClient
    defdelegate actions, to: DotsClient
    defdelegate keymaps, to: DotsClient
    defdelegate toggles, to: DotsClient
    defdelegate worlds(props), to: DotsClient
    defdelegate scene(view), to: DotsClient
    defdelegate hud(view), to: DotsClient
    defdelegate listener(view), to: DotsClient
    defdelegate sounds, to: DotsClient
    defdelegate music, to: DotsClient
    defdelegate cue(view, screen), to: DotsClient
  end

  defmodule Custom do
    @moduledoc false
    use Cauldron2D.Client.Game

    defdelegate title, to: DotsClient
    defdelegate atlas, to: DotsClient
    defdelegate actions, to: DotsClient
    defdelegate keymaps, to: DotsClient
    defdelegate toggles, to: DotsClient
    defdelegate worlds(props), to: DotsClient
    defdelegate scene(view), to: DotsClient
    defdelegate hud(view), to: DotsClient
    defdelegate listener(view), to: DotsClient
    defdelegate sounds, to: DotsClient
    defdelegate music, to: DotsClient
    defdelegate cue(view, screen), to: DotsClient
    defdelegate guide, to: DotsClient
    def start, do: &Client.to_guide/1
  end

  setup_all do
    Atlas.new(:dots, tile: 8)
    |> Atlas.put(:floor, Raster.new(8, 8, background: {20, 20, 30, 255}), glyph: "· ")
    |> Atlas.put(:dot, Raster.new(8, 8, background: {250, 250, 250, 255}), glyph: "@ ")
    |> Atlas.install()

    Code.ensure_loaded!(Cauldron2D.Drafter.Surface)
    Registry.register(Cauldron2D.Drafter.Surface)
    :ok
  end

  setup do
    {:ok, world} = World.start_link(game: Dots, hz: 50, name: :dots_world)
    :ok = World.pause(world)
    dir = Path.join(System.tmp_dir!(), "client_flow_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    previous_config = System.get_env("XDG_CONFIG_HOME")
    System.put_env("XDG_CONFIG_HOME", Path.join(dir, "config"))

    on_exit(fn ->
      if Process.alive?(world), do: GenServer.stop(world)
      File.rm_rf!(dir)

      if previous_config,
        do: System.put_env("XDG_CONFIG_HOME", previous_config),
        else: System.delete_env("XDG_CONFIG_HOME")
    end)

    {:ok, world: world}
  end

  defp start(game, props \\ %{}) do
    ctx =
      DT.start(
        Map.merge(
          %{
            game: game,
            username: "alice",
            sink: TuningFork.Sink.Silent,
            settings: %{display: :glyphs, pointer: false}
          },
          props
        ),
        size: {80, 24}
      )

    on_exit(fn -> DT.stop(ctx) end)
    ctx
  end

  test "a game that names no start opens on its title, plays its first world, and back returns to the title",
       %{world: world} do
    ctx = start(Plain)
    assert DT.get_state(ctx).screen == :title

    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    assert DT.get_state(ctx).screen == :play

    DT.send_key(ctx, :escape)
    assert DT.get_state(ctx).screen == :title
  end

  test "the lobby flow is the title, then the lobby, then the world, and back retraces it",
       %{world: world} do
    ctx = start(DotsClient)
    assert DT.get_state(ctx).screen == :title

    DT.send_key(ctx, :enter)
    assert DT.get_state(ctx).screen == :lobby
    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    assert DT.get_state(ctx).screen == :play

    DT.send_key(ctx, :escape)
    assert DT.get_state(ctx).screen == :lobby
    DT.send_key(ctx, :escape)
    assert DT.get_state(ctx).screen == :title
  end

  test "the lobby flow without a title opens on the lobby and stops on back from it" do
    ctx = start(DotsClient, %{start: {:lobby, title: false}})
    assert DT.get_state(ctx).screen == :lobby

    app = ctx.app_monitor
    HeadlessDriver.inject_event({:key, :escape})
    assert_receive {:DOWN, ^app, :process, _pid, _reason}
  end

  test "a game that starts in a world is in it at once, with no title or lobby, and stops when the player leaves",
       %{world: world} do
    ctx = start(Direct)
    assert World.players(world) == ["alice"]
    assert DT.get_state(ctx).screen == :play
    assert DT.get_state(ctx).joined.id == :other

    app = ctx.app_monitor
    HeadlessDriver.inject_event({:key, :escape})
    assert_receive {:DOWN, ^app, :process, _pid, _reason}
  end

  test "a game that starts in a world but keeps the title goes title, world, title", %{
    world: world
  } do
    ctx = start(Direct, %{start: {:play, :main, title: true}})
    assert DT.get_state(ctx).screen == :title

    DT.send_key(ctx, :enter)
    assert World.players(world) == ["alice"]
    assert DT.get_state(ctx).joined.id == :main

    DT.send_key(ctx, :escape)
    assert DT.get_state(ctx).screen == :title
  end

  test "a function is the game's own entry point, given the client's state" do
    ctx = start(Custom)
    assert DT.get_state(ctx).screen == :guide
  end

  test "the mount prop wins over the game's start" do
    ctx = start(Direct, %{start: :lobby})
    assert DT.get_state(ctx).screen == :title
  end
end
