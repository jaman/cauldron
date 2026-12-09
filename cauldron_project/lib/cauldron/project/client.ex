defmodule Cauldron.Project.Client do
  @moduledoc """
  A project's client: `use Cauldron.Project.Client, project: Emberwick` makes the module
  a `Cauldron2D.Client.Game` that every 2D front end runs — the terminal, ssh, the
  browser and the desktop window.

      defmodule Emberwick.Client do
        use Cauldron.Project.Client, project: Emberwick
      end

  It names the project's actions and keys, installs its atlas, opens straight into a
  world of the project, draws each view (`Cauldron.Project.View`) as a scene in the
  look's projection, plays the project's sounds and music, and shows the round's end.
  The world is the one `Cauldron.Project.Worlds.register/1` registered, when there is
  one, so several players share it; otherwise each player starts a world of their own.

  A project whose `players` take more than one seat has the player option
  `players_here`, how many play on this machine; seat 2 and on play with the keys the
  project's `seat` declarations give them (`local_seats/1`).

  Its keys over the client's own: `Ctrl+Q` leaves, the projection key (`v`) changes the
  view among the scene's views, `o` outlines every shape, `?` shows the hints. Keys the
  project's actions use are taken from the client's own.

  Write any `Cauldron.Client.Game` callback in the module and yours is used.
  """

  alias Cauldron.Client.Keys
  alias Cauldron.Project.Assets
  alias Cauldron.Project.Client.Music
  alias Cauldron.Project.Client.Scene
  alias Cauldron.Project.Declare
  alias Cauldron.Project.Worlds

  defmacro __using__(opts) do
    project = Keyword.fetch!(opts, :project)

    quote do
      use Cauldron2D.Client.Game

      alias Cauldron.Project.Client, as: ProjectClient

      @cauldron_project unquote(project)

      @doc false
      def __cauldron__(:role), do: :client
      def __cauldron__(:project), do: @cauldron_project

      @impl true
      def title, do: ProjectClient.title(@cauldron_project)

      @impl true
      def atlas, do: unquote(Assets).install(@cauldron_project)

      @impl true
      def actions, do: ProjectClient.actions(@cauldron_project)

      @impl true
      def keymaps, do: ProjectClient.keymaps(@cauldron_project)

      @impl true
      def holds, do: ProjectClient.holds(@cauldron_project)

      @impl true
      def options, do: ProjectClient.options(@cauldron_project)

      @impl true
      def local_seats(props), do: ProjectClient.local_seats(@cauldron_project, props)

      @impl true
      def options_offered, do: ProjectClient.options_offered(@cauldron_project)

      @impl true
      def pages(_props), do: ProjectClient.pages(@cauldron_project)

      @impl true
      def worlds(props), do: ProjectClient.worlds(@cauldron_project, props)

      @impl true
      def start, do: {:play, :first}

      @impl true
      def look, do: ProjectClient.look(@cauldron_project)

      @impl true
      def chat?, do: false

      @impl true
      def client_keys, do: ProjectClient.client_keys(@cauldron_project)

      @impl true
      def scene(view, look), do: unquote(Scene).build(view, look)

      @impl true
      def listener(%{me: %{at: at}}) when at != nil, do: at
      def listener(%{focus: focus}), do: focus

      @impl true
      def sounds, do: ProjectClient.sounds(@cauldron_project)

      @impl true
      def music, do: ProjectClient.music(@cauldron_project)

      @impl true
      def cue(view, screen), do: ProjectClient.cue(@cauldron_project, view, screen)

      @impl true
      def outcome(%{outcome: outcome}), do: outcome
      def outcome(_view), do: nil

      @impl true
      def home, do: unquote(Declare).short_name(@cauldron_project)

      defoverridable title: 0,
                     atlas: 0,
                     actions: 0,
                     keymaps: 0,
                     holds: 0,
                     options: 0,
                     local_seats: 1,
                     options_offered: 0,
                     worlds: 1,
                     start: 0,
                     look: 0,
                     chat?: 0,
                     client_keys: 0,
                     scene: 2,
                     listener: 1,
                     sounds: 0,
                     music: 0,
                     cue: 2,
                     outcome: 1,
                     home: 0
    end
  end

  @doc "The title screen's name and tagline."
  @spec title(module()) :: map()
  def title(project),
    do: %{name: project.__cauldron__(:project).name |> String.upcase(), tagline: ""}

  @doc "The project's action names."
  @spec actions(module()) :: [atom()]
  def actions(project), do: Enum.map(project.__cauldron__(:project).actions, & &1.name)

  @doc "One keymap of the project's actions and their keys."
  @spec keymaps(module()) :: keyword()
  def keymaps(project),
    do: [keys: Map.new(project.__cauldron__(:project).actions, &{&1.name, &1.keys})]

  @doc "The player options a project's client has: `players_here` when its players take more than one seat."
  @spec options(module()) :: map()
  def options(project) do
    if project.__cauldron__(:project).players.seats > 1, do: %{players_here: 1}, else: %{}
  end

  @doc "The pages from the title: the credits, when the project names a credits module."
  @spec pages(module()) :: [map()]
  def pages(project) do
    case project.__cauldron__(:project).credits do
      nil ->
        []

      credits ->
        [
          %{
            key: "c",
            hint: "credits",
            title: "Credits",
            render: fn -> Cauldron.Credits.rows(credits) end
          }
        ]
    end
  end

  @doc "What settings screens offer: how many play on this machine, from one to the project's seats."
  @spec options_offered(module()) :: [map()]
  def options_offered(project) do
    case project.__cauldron__(:project).players.seats do
      1 ->
        []

      seats ->
        [
          %{
            key: :players_here,
            label: "Players here",
            choices: for(n <- 1..seats, do: {n, Integer.to_string(n)})
          }
        ]
    end
  end

  @doc """
  The keymaps of the further seats playing on this machine: seats 2 up to the player's
  `players_here` option, each one the project declares keys for.
  """
  @spec local_seats(module(), map()) :: [map()]
  def local_seats(project, props) do
    declared = project.__cauldron__(:project)
    here = props |> Map.get(:settings, %{}) |> Map.get(:options, %{}) |> Map.get(:players_here, 1)

    for number <- 2..min(here, declared.players.seats)//1,
        keymap = Map.get(declared.seat_keys, number),
        keymap != nil,
        do: keymap
  end

  @doc "Every action held through a terminal's key-repeat delay, as a terminal without key releases needs."
  @spec holds(module()) :: keyword()
  def holds(project), do: Enum.map(actions(project), &{&1, 400})

  @doc "The world a player joins: the registered shared world, or one of their own."
  @spec worlds(module(), map()) :: [map()]
  def worlds(project, _props) do
    declared = project.__cauldron__(:project)
    hz = declared.tick_rate
    tick = if declared.tick == :on_input, do: [tick: :on_input], else: []

    case Worlds.registered(project) do
      nil ->
        [
          %{
            id: :own,
            name: declared.name,
            world: {project, [hz: hz] ++ tick},
            players: 0,
            humans: []
          }
        ]

      world ->
        [world]
    end
  end

  @doc "The look a client opens in: the start scene's view and views."
  @spec look(module()) :: map()
  def look(project) do
    start = project.__cauldron__(:project).start

    %{
      projection: start.__cauldron__(:view),
      projections: start.__cauldron__(:views),
      shapes?: false
    }
  end

  @doc "The client's keys: Ctrl+Q leaves, `o` outlines shapes, `Q` and `E` turn the view as well as `[` and `]`, `F2` switches a terminal between pictures and text cells and `F3` steps through the cell sets, each where the project leaves it free; keys the project uses taken from the client's own."
  @spec client_keys(module()) :: map()
  def client_keys(project) do
    used = project.__cauldron__(:project).actions |> Enum.flat_map(& &1.keys) |> MapSet.new()

    Keys.defaults()
    |> Enum.filter(fn {_action, keys} ->
      keys |> List.wrap() |> Enum.any?(&MapSet.member?(used, &1))
    end)
    |> Map.new(fn {action, _keys} -> {action, nil} end)
    |> Map.merge(%{
      {:look, :shapes?} => :o,
      title: {:q, [:ctrl]},
      leave_world: {:q, [:ctrl]},
      chat: nil,
      talk: nil,
      team: nil,
      watch: nil
    })
    |> Map.merge(%{
      turn_left: free_keys([:q, :"["], used),
      turn_right: free_keys([:e, :"]"], used),
      display: free_keys([:f2], used),
      glyphs: free_keys([:f3], used)
    })
  end

  defp free_keys(keys, used) do
    case Enum.reject(keys, &MapSet.member?(used, &1)) do
      [] -> nil
      free -> free
    end
  end

  @doc "The voice of each sound event, from the project's sounds (`Cauldron.Sounds`); none without them."
  @spec sounds(module()) :: (term() -> term())
  def sounds(project) do
    case project.__cauldron__(:project).sounds do
      nil ->
        fn _event -> nil end

      module ->
        bussed(
          module |> Cauldron.Sounds.bank() |> Cauldron.SFX.sounds(),
          Cauldron.Sounds.buses(module)
        )
    end
  end

  defp bussed(table, buses) when map_size(buses) == 0, do: table

  defp bussed(table, buses) do
    fn name ->
      case {table.(name), Map.get(buses, name)} do
        {nil, _bus} -> nil
        {sound, nil} -> sound
        {sound, bus} -> {bus, sound}
      end
    end
  end

  @doc "The project's music pieces, as `Cauldron.Audio.Music.piece/3` takes them."
  @spec music(module()) :: [{String.t(), map()}]
  def music(project) do
    case project.__cauldron__(:project).soundtrack do
      nil -> []
      soundtrack -> Music.pieces(soundtrack)
    end
  end

  @doc "What music the client plays for `view` on `screen`."
  @spec cue(module(), map(), term()) :: map() | nil
  def cue(project, view, screen) do
    case project.__cauldron__(:project).soundtrack do
      nil -> nil
      soundtrack -> Music.cue(soundtrack, view, screen)
    end
  end
end
