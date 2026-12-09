defmodule Cauldron.Parlor.Game do
  @moduledoc """
  Behaviour implemented by a game hosted on Parlor.

  Parlor never prescribes how a table or a seat ("hand") looks. Each game supplies its
  `Cauldron.Game` world spec and chooses whichever `Cauldron.Net.Drawer` (2D, 3D, native UI,
  or custom) renders each role (`:table`, `:seat`, `:gm`, `:spectator`).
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

  @optional_callbacks rules_schema: 0, bot_answer: 2

  @doc "Normalizes `seats` in `meta/0` to `{min_seats, max_seats}`."
  @spec seat_bounds(module()) :: {pos_integer(), pos_integer()}
  def seat_bounds(game_module) do
    case game_module.meta().seats do
      %Range{first: first, last: last} -> {first, last}
      count when is_integer(count) and count > 0 -> {count, count}
    end
  end
end
