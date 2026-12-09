defmodule Cauldron.Parlor.Game do
  @moduledoc """
  Behaviour implemented by a game hosted on Parlor.

  Parlor never prescribes how a table or a seat ("hand") looks. Each game supplies its
  `Cauldron.Game` world spec and chooses whichever `Cauldron.Net.Drawer` (2D, 3D, native UI,
  or custom) renders each role (`:table`, `:seat`, `:gm`, `:spectator`).

  A game registers itself by declaring `@behaviour Cauldron.Parlor.Game` in an application
  that depends on `:cauldron_parlor`. `discover/0` finds it there, so adding the game's
  application to a project is all a host needs to offer it.

      defmodule MyGame do
        @behaviour Cauldron.Parlor.Game

        @impl true
        def meta, do: %{id: :my_game, name: "My Game", seats: 2..4}
      end
  """

  @type role :: :table | :seat | :gm | :spectator

  @type meta :: %{
          required(:id) => atom(),
          required(:name) => String.t(),
          required(:seats) => Range.t() | pos_integer(),
          optional(:tagline) => String.t(),
          optional(:tags) => [atom()],
          optional(:theme) => atom()
        }

  @doc "Metadata displayed in pickers and host lobbies."
  @callback meta() :: meta()

  @doc "Returns `{game_module, world_opts}` used to start `Cauldron.World`."
  @callback world_spec(keyword()) :: {module(), keyword()}

  @doc "Returns the `Cauldron.Net.Drawer` spec for connections joining as `role`."
  @callback drawer_for(role(), keyword()) :: Cauldron.Net.Drawer.spec() | :json

  @doc "Optional configurable rules schema shown in the lobby."
  @callback rules_schema() :: [map()]

  @doc "Optional deterministic bot answer for an open decision when a seat is bot-controlled."
  @callback bot_answer(view :: term(), decision :: map()) :: term()

  @doc """
  Optional. How many milliseconds a bot seat waits before answering the open decision in
  `view`, given the host's `delay_ms`. A game without it waits `delay_ms`. The host skips
  the call when `delay_ms` is `0`.
  """
  @callback bot_pause_ms(view :: term(), delay_ms :: pos_integer()) :: non_neg_integer()

  @optional_callbacks rules_schema: 0, bot_answer: 2, bot_pause_ms: 2

  @doc "Normalizes `seats` in `meta/0` to `{min_seats, max_seats}`."
  @spec seat_bounds(module()) :: {pos_integer(), pos_integer()}
  def seat_bounds(game_module) do
    case game_module.meta().seats do
      %Range{first: first, last: last} -> {first, last}
      count when is_integer(count) and count > 0 -> {count, count}
    end
  end

  @doc """
  Every game in the loaded applications that depend on `:cauldron_parlor`, ordered by the
  `:name` in its `meta/0`.
  """
  @spec discover() :: [module()]
  def discover do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.filter(&parlor_application?/1)
    |> Enum.flat_map(&(Application.spec(&1, :modules) || []))
    |> Enum.filter(&game?/1)
    |> Enum.sort_by(& &1.meta().name)
  end

  @doc "Whether `module` declares `@behaviour Cauldron.Parlor.Game`."
  @spec game?(module()) :: boolean()
  def game?(module) do
    Code.ensure_loaded?(module) and
      __MODULE__ in List.flatten(Keyword.get_values(module.module_info(:attributes), :behaviour))
  end

  @doc """
  How long a bot seat playing `game_module` waits before answering in `view`: the game's
  `bot_pause_ms/2` when it has one, otherwise `delay_ms`.
  """
  @spec bot_pause_ms(module(), term(), non_neg_integer()) :: non_neg_integer()
  def bot_pause_ms(_game_module, _view, 0), do: 0

  def bot_pause_ms(game_module, view, delay_ms) do
    if function_exported?(game_module, :bot_pause_ms, 2),
      do: game_module.bot_pause_ms(view, delay_ms),
      else: delay_ms
  end

  defp parlor_application?(app),
    do: :cauldron_parlor in (Application.spec(app, :applications) || [])
end
