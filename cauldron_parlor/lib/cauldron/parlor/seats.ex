defmodule Cauldron.Parlor.Seats do
  @moduledoc """
  Pure seat, role, PIN, and reconnection registry for a Parlor session.

  Tracks numbered player seats (`1..max_seats`), sticky player resume tokens (so a refreshed
  browser or waking phone reclaims its exact seat), bot-filled seats, GM slots, and spectators.
  """

  alias Cauldron.Rng

  @type role :: :table | :seat | :gm | :spectator
  @type occupant ::
          %{
            token: String.t(),
            name: String.t(),
            kind: :human | :bot,
            connected?: boolean(),
            client_kind: atom()
          }

  @type t :: %__MODULE__{
          min_seats: pos_integer(),
          max_seats: pos_integer(),
          pin: String.t(),
          seats: %{pos_integer() => occupant()},
          spectators: %{String.t() => occupant()},
          requests: %{String.t() => pos_integer()},
          gm: occupant() | nil
        }

  @pin_alphabet ~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
  @pin_length 4

  @enforce_keys [:min_seats, :max_seats, :pin]
  defstruct [:min_seats, :max_seats, :pin, seats: %{}, spectators: %{}, requests: %{}, gm: nil]

  @doc "Creates a seat registry with `min_seats..max_seats` and a generated or supplied `:pin`."
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    min_seats = Keyword.get(opts, :min_seats, 2)
    max_seats = Keyword.get(opts, :max_seats, 4)
    pin = opts |> Keyword.get_lazy(:pin, &generate_pin/0) |> String.upcase()
    %__MODULE__{min_seats: min_seats, max_seats: max_seats, pin: pin}
  end

  @doc "Generates a 4-character human-friendly room PIN omitting ambiguous glyphs."
  @spec generate_pin() :: String.t()
  def generate_pin do
    for _ <- 1..@pin_length, into: "" do
      <<idx>> = :crypto.strong_rand_bytes(1)
      <<Enum.at(@pin_alphabet, rem(idx, length(@pin_alphabet)))>>
    end
  end

  @doc "Generates a random resume token for a connecting device."
  @spec generate_token() :: String.t()
  def generate_token, do: Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)

  @doc "Whether `pin` matches the room PIN (case-insensitive)."
  @spec valid_pin?(t(), String.t()) :: boolean()
  def valid_pin?(%__MODULE__{pin: expected}, pin) when is_binary(pin),
    do: String.upcase(String.trim(pin)) == expected

  def valid_pin?(_seats, _pin), do: false

  @doc """
  Claims a seat for `token` and `name`—or resumes the existing seat already bound to `token`.
  Returns `{:ok, {:seat, n}, seats}` or `{:error, :full}`.
  """
  @spec claim_seat(t(), String.t(), String.t(), keyword()) ::
          {:ok, {:seat, pos_integer()}, t()} | {:error, :full}
  def claim_seat(%__MODULE__{} = registry, token, name, opts \\ []) do
    client_kind = Keyword.get(opts, :client_kind, :web)

    case find_seat_by_token(registry, token) do
      {:ok, seat_num, occupant} ->
        updated = %{occupant | name: name, connected?: true, client_kind: client_kind}
        {:ok, {:seat, seat_num}, %{registry | seats: Map.put(registry.seats, seat_num, updated)}}

      :error ->
        assign_free_seat(registry, token, name, client_kind)
    end
  end

  @doc "Adds or resumes `token` as a spectator."
  @spec join_spectator(t(), String.t(), String.t(), keyword()) :: {:ok, :spectator, t()}
  def join_spectator(%__MODULE__{} = registry, token, name, opts \\ []) do
    occupant = %{
      token: token,
      name: name,
      kind: :human,
      connected?: true,
      client_kind: Keyword.get(opts, :client_kind, :web)
    }

    {:ok, :spectator, %{registry | spectators: Map.put(registry.spectators, token, occupant)}}
  end

  @doc "Marks the occupant owning `token` as disconnected while preserving their seat for resumption."
  @spec disconnect(t(), String.t()) :: t()
  def disconnect(%__MODULE__{} = registry, token) do
    case find_seat_by_token(registry, token) do
      {:ok, seat_num, occupant} ->
        updated = %{occupant | connected?: false}
        %{registry | seats: Map.put(registry.seats, seat_num, updated)}

      :error ->
        %{registry | spectators: Map.delete(registry.spectators, token)}
    end
  end

  @doc "Permanently vacates `seat_num`."
  @spec vacate(t(), pos_integer()) :: t()
  def vacate(%__MODULE__{} = registry, seat_num),
    do: %{registry | seats: Map.delete(registry.seats, seat_num)}

  @doc "Fills remaining open seats (up to `target_count`, default `min_seats`) with bots."
  @spec fill_bots(t(), pos_integer() | nil) :: t()
  def fill_bots(%__MODULE__{} = registry, target_count \\ nil) do
    target = min(target_count || registry.min_seats, registry.max_seats)
    open = free_seats(registry)
    needed = max(0, target - map_size(registry.seats))

    seats =
      open
      |> Enum.take(needed)
      |> Enum.reduce(registry.seats, fn seat_num, acc ->
        Map.put(acc, seat_num, %{
          token: "bot-#{seat_num}",
          name: "Bot #{seat_num}",
          kind: :bot,
          connected?: true,
          client_kind: :bot
        })
      end)

    %{registry | seats: seats}
  end

  @doc "Removes all bot occupants."
  @spec clear_bots(t()) :: t()
  def clear_bots(%__MODULE__{seats: seats} = registry) do
    kept =
      seats
      |> Enum.reject(fn {_n, occ} -> occ.kind == :bot end)
      |> Map.new()

    %{registry | seats: kept}
  end

  @doc """
  Re-seats existing human players and spectators for a new game's `min_seats..max_seats` bounds.

  Clears bots from the previous game, keeps every seated human in their seat when it still fits
  within `1..max_seats`, compacts any out-of-range seated humans and human spectators into open
  slots, and moves any remaining overflow beyond `max_seats` into `spectators`.
  """
  @spec reseat(t(), pos_integer(), pos_integer()) :: t()
  def reseat(%__MODULE__{} = registry, min_seats, max_seats) do
    cleaned = clear_bots(registry)

    {fitting, overflow} =
      cleaned.seats
      |> Enum.sort_by(fn {seat_num, occ} -> {if(occ.connected?, do: 0, else: 1), seat_num} end)
      |> Enum.split_with(fn {seat_num, _occ} -> seat_num <= max_seats end)

    base = %__MODULE__{
      min_seats: min_seats,
      max_seats: max_seats,
      pin: cleaned.pin,
      seats: Map.new(fitting),
      spectators: %{},
      gm: cleaned.gm
    }

    waiting =
      Enum.map(overflow, fn {_n, occ} -> occ end) ++
        (cleaned.spectators
         |> Map.values()
         |> Enum.sort_by(&{if(&1.connected?, do: 0, else: 1), &1.name}))

    Enum.reduce(waiting, base, &seat_or_spectate/2)
  end

  @doc "Looks up the current role (`{:seat, n}` or `:spectator`) for `token`, or `nil`."
  @spec role_for_token(t(), String.t()) :: {:seat, pos_integer()} | :spectator | nil
  def role_for_token(%__MODULE__{} = registry, token) do
    case find_seat_by_token(registry, token) do
      {:ok, seat_num, _occ} -> {:seat, seat_num}
      :error -> if Map.has_key?(registry.spectators, token), do: :spectator, else: nil
    end
  end

  @doc """
  Moves the human player owning `token` into `target_seat`, or registers a seat request when
  another human already occupies `target_seat`.

  Open (or bot-occupied) seats are taken immediately. Contested seats show all challengers in
  `roster/1` and are resolved when the match starts via `resolve_requests/2`.
  """
  @spec move_seat(t(), String.t(), pos_integer()) ::
          {:ok, {:seat, pos_integer()} | :spectator, t()} | {:error, :invalid_seat | :not_found}
  def move_seat(%__MODULE__{max_seats: max_seats}, _token, target_seat)
      when not is_integer(target_seat) or target_seat < 1 or target_seat > max_seats do
    {:error, :invalid_seat}
  end

  def move_seat(%__MODULE__{} = registry, token, target_seat) do
    case extract_human(registry, token) do
      {:ok, ^target_seat, _occ, _cleaned} ->
        {:ok, {:seat, target_seat}, %{registry | requests: Map.delete(registry.requests, token)}}

      {:ok, prev, occupant, cleaned} ->
        cleaned = %{cleaned | requests: Map.delete(cleaned.requests, token)}
        assign_or_request_target(registry, cleaned, prev, occupant, target_seat)

      :error ->
        {:error, :not_found}
    end
  end

  @doc """
  Resolves any contested pre-game seat requests randomly at game start.

  Every contested seat picks one contender at random; displaced players are automatically
  placed into remaining open seats (never dropped) before bots fill empty seats.
  """
  @spec resolve_requests(t(), integer() | nil) :: t()
  def resolve_requests(registry, seed \\ nil)

  def resolve_requests(%__MODULE__{requests: reqs} = registry, _seed)
      when map_size(reqs) == 0,
      do: registry

  def resolve_requests(%__MODULE__{} = registry, seed) do
    rng_seed = seed || :erlang.unique_integer([:positive])
    rng = Rng.new(rng_seed)
    cleaned = clear_bots(registry)

    humans_by_token = collect_humans(cleaned)
    grouped = group_contenders(cleaned)

    {resolved_seats, assigned_tokens, _rng} =
      grouped
      |> Enum.sort_by(fn {seat_num, _tokens} -> seat_num end)
      |> Enum.reduce({%{}, MapSet.new(), rng}, fn {seat_num, tokens}, {s_acc, used, r_acc} ->
        eligible = Enum.reject(tokens, &MapSet.member?(used, &1))
        pick_seat_winner(seat_num, eligible, humans_by_token, s_acc, used, r_acc)
      end)

    leftover =
      cleaned.seats
      |> Enum.sort_by(fn {n, _occ} -> n end)
      |> Enum.map(fn {_n, occ} -> occ end)
      |> Kernel.++(Map.values(cleaned.spectators))
      |> Enum.reject(&MapSet.member?(assigned_tokens, &1.token))

    base = %{cleaned | seats: resolved_seats, spectators: %{}, requests: %{}}
    Enum.reduce(leftover, base, &seat_or_spectate/2)
  end

  @doc "Whether enough seats are filled to start a match."
  @spec ready?(t()) :: boolean()
  def ready?(%__MODULE__{min_seats: min_seats, seats: seats}), do: map_size(seats) >= min_seats

  @doc "Unoccupied seat numbers, lowest first."
  @spec free_seats(t()) :: [pos_integer()]
  def free_seats(%__MODULE__{max_seats: max_seats, seats: seats}) do
    Enum.reject(1..max_seats, &Map.has_key?(seats, &1))
  end

  @doc "Public roster list suitable for displaying on the Table and Seat screens."
  @spec roster(t()) :: [map()]
  def roster(%__MODULE__{max_seats: max_seats, seats: seats} = registry) do
    humans_by_token = collect_humans(registry)

    Enum.map(1..max_seats, fn seat_num ->
      challengers =
        for {tok, target} <- registry.requests,
            target == seat_num,
            occ = Map.get(humans_by_token, tok),
            occ != nil do
          occ.name
        end

      case Map.get(seats, seat_num) do
        nil ->
          %{seat: seat_num, status: :open, name: nil, kind: nil, challengers: challengers}

        occ ->
          %{
            seat: seat_num,
            status: if(occ.connected?, do: :connected, else: :away),
            name: occ.name,
            kind: occ.kind,
            challengers: challengers
          }
      end
    end)
  end

  defp find_seat_by_token(%__MODULE__{seats: seats}, token) do
    case Enum.find(seats, fn {_n, occ} -> occ.token == token end) do
      {seat_num, occ} -> {:ok, seat_num, occ}
      nil -> :error
    end
  end

  defp assign_free_seat(registry, token, name, client_kind) do
    case free_seats(registry) do
      [] ->
        {:error, :full}

      [seat_num | _rest] ->
        occupant = %{
          token: token,
          name: name,
          kind: :human,
          connected?: true,
          client_kind: client_kind
        }

        {:ok, {:seat, seat_num}, %{registry | seats: Map.put(registry.seats, seat_num, occupant)}}
    end
  end

  defp seat_or_spectate(occupant, registry) do
    case free_seats(registry) do
      [seat_num | _rest] ->
        %{registry | seats: Map.put(registry.seats, seat_num, occupant)}

      [] ->
        %{registry | spectators: Map.put(registry.spectators, occupant.token, occupant)}
    end
  end

  defp extract_human(registry, token) do
    case find_seat_by_token(registry, token) do
      {:ok, seat_num, %{kind: :human} = occ} ->
        {:ok, seat_num, occ, %{registry | seats: Map.delete(registry.seats, seat_num)}}

      _other ->
        case Map.pop(registry.spectators, token) do
          {nil, _specs} -> :error
          {occ, specs} -> {:ok, :spectator, occ, %{registry | spectators: specs}}
        end
    end
  end

  defp assign_or_request_target(original, cleaned, prev, occupant, target_seat) do
    case Map.get(cleaned.seats, target_seat) do
      nil ->
        {:ok, {:seat, target_seat},
         %{cleaned | seats: Map.put(cleaned.seats, target_seat, occupant)}}

      %{kind: :bot} ->
        {:ok, {:seat, target_seat},
         %{cleaned | seats: Map.put(cleaned.seats, target_seat, occupant)}}

      %{kind: :human} ->
        role = if is_integer(prev), do: {:seat, prev}, else: :spectator

        {:ok, role,
         %{original | requests: Map.put(original.requests, occupant.token, target_seat)}}
    end
  end

  defp collect_humans(%__MODULE__{seats: seats, spectators: spectators}) do
    seated =
      for {_n, %{kind: :human} = occ} <- seats, into: %{} do
        {occ.token, occ}
      end

    Map.merge(spectators, seated)
  end

  defp group_contenders(%__MODULE__{seats: seats, requests: requests}) do
    base =
      for {seat_num, %{kind: :human, token: tok}} <- seats,
          not Map.has_key?(requests, tok),
          into: %{} do
        {seat_num, [tok]}
      end

    Enum.reduce(requests, base, fn {tok, target_seat}, acc ->
      Map.update(acc, target_seat, [tok], &(&1 ++ [tok]))
    end)
  end

  defp pick_seat_winner(_seat_num, [], _humans, seats_acc, used, rng),
    do: {seats_acc, used, rng}

  defp pick_seat_winner(seat_num, [only], humans, seats_acc, used, rng) do
    {Map.put(seats_acc, seat_num, Map.fetch!(humans, only)), MapSet.put(used, only), rng}
  end

  defp pick_seat_winner(seat_num, contenders, humans, seats_acc, used, rng) do
    {idx, next_rng} = Rng.roll(rng, length(contenders))
    winner = Enum.at(contenders, idx - 1)
    {Map.put(seats_acc, seat_num, Map.fetch!(humans, winner)), MapSet.put(used, winner), next_rng}
  end
end
