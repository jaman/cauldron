defmodule Cauldron.Motion do
  @moduledoc """
  A motion: tracks of values over time, with signals, sounds, moods and stingers at
  given times.

      defmodule Emberwick.Sky do
        use Cauldron.Motion

        track :ambient do
          key 0.0, "#fff2dc"
          key 6.0, "#e8955a", ease: :in_out_quad
          key 12.0, "#2e3a66", ease: :in_out_quad
        end

        signal 8.0, :lanterns_on
        sound 12.0, :owl
        mood 6.0, :dusk
      end

  Played on a thing (`play_motion Emberwick.Sway, lantern`), a track keys that thing's
  property or runtime key of the same name. Played on the scene, a track keys a value of
  the view: `:ambient` (the light the scene is drawn in, a color), `:tint` (a color
  laid over the view), `:zoom` and `:focus`.

  Keys are `key seconds, value, ease: curve`, the value a number, a point, a color
  (`"#rrggbb"`) or an `{r, g, b}`, eased from the key before along a `Cauldron.Ease`
  curve (default `:linear`). Before the first key a track holds the first value; after
  the last, the last.

  ## Options

    * `:loop` — start again after the last key or event. Default `false`
    * `:length` — the seconds the motion lasts. Default: its last key or event
  """

  alias Cauldron.Project.Declare
  alias Cauldron.Project.Effects

  defmacro __using__(opts) do
    quote do
      import Cauldron.Motion,
        only: [track: 2, key: 2, key: 3, signal: 2, sound: 2, mood: 2, stinger: 2]

      Module.register_attribute(__MODULE__, :cauldron_tracks, accumulate: true)
      Module.register_attribute(__MODULE__, :cauldron_events, accumulate: true)
      @cauldron_options unquote(opts)
      @cauldron_keys nil
      @before_compile Cauldron.Motion
    end
  end

  @doc false
  defmacro __before_compile__(_env) do
    quote do
      @doc false
      def __cauldron__(:role), do: :motion
      def __cauldron__(:tracks), do: Enum.reverse(@cauldron_tracks)

      def __cauldron__(:events),
        do: @cauldron_events |> Enum.reverse() |> Enum.sort_by(&elem(&1, 0))

      def __cauldron__(:loop), do: Keyword.get(@cauldron_options, :loop, false)

      def __cauldron__(:length) do
        Keyword.get_lazy(@cauldron_options, :length, fn ->
          keys = for {_name, keys} <- __cauldron__(:tracks), {at, _value, _ease} <- keys, do: at
          events = for {at, _event} <- __cauldron__(:events), do: at
          Enum.max(keys ++ events, fn -> 0.0 end)
        end)
      end
    end
  end

  @doc "A track of keys for the value `name`."
  defmacro track(name, do: block) do
    line = __CALLER__.line

    quote do
      @cauldron_keys []
      unquote(block)

      unquote(Declare).check!(
        @cauldron_keys != [],
        {__ENV__.file, unquote(line)},
        "track #{inspect(unquote(name))} has no keys"
      )

      @cauldron_tracks {unquote(name),
                        @cauldron_keys |> Enum.reverse() |> Enum.sort_by(&elem(&1, 0))}
      @cauldron_keys nil
    end
  end

  @doc "A key of the track around it."
  defmacro key(seconds, value, opts \\ []) do
    line = __CALLER__.line

    quote do
      unquote(Declare).check!(
        @cauldron_keys != nil,
        {__ENV__.file, unquote(line)},
        "a key goes inside a track"
      )

      @cauldron_keys [
        {unquote(seconds) / 1, Cauldron.Motion.value(unquote(value)),
         Keyword.get(unquote(opts), :ease, :linear)}
        | @cauldron_keys
      ]
    end
  end

  @doc "Raises `signal(name)` at `seconds`."
  defmacro signal(seconds, name),
    do: quote(do: @cauldron_events({unquote(seconds) / 1, {:signal, unquote(name)}}))

  @doc "Plays sound `name` at `seconds`."
  defmacro sound(seconds, name),
    do: quote(do: @cauldron_events({unquote(seconds) / 1, {:sound, unquote(name)}}))

  @doc "Changes the music to mood `name` at `seconds`."
  defmacro mood(seconds, name),
    do: quote(do: @cauldron_events({unquote(seconds) / 1, {:mood, unquote(name)}}))

  @doc "Plays the stinger `name` at `seconds`."
  defmacro stinger(seconds, name),
    do: quote(do: @cauldron_events({unquote(seconds) / 1, {:stinger, unquote(name)}}))

  @doc "A key's value as a track keeps it: a color as `{r, g, b}`, anything else as it is."
  @spec value(term()) :: term()
  def value("#" <> _hex = color), do: Effects.color(color)
  def value(value), do: value

  @doc "The value of `keys` at `seconds`."
  @spec at([{float(), term(), atom()}], number()) :: term()
  def at([{_at, value, _ease} | _rest], seconds) when seconds <= 0, do: value

  def at(keys, seconds) do
    case Enum.split_while(keys, fn {at, _value, _ease} -> at <= seconds end) do
      {[], [{_at, value, _ease} | _]} -> value
      {before, []} -> before |> List.last() |> elem(1)
      {before, [{to_at, to, ease} | _]} -> between(List.last(before), {to_at, to, ease}, seconds)
    end
  end

  defp between({from_at, from, _}, {to_at, to, ease}, seconds) do
    share = Cauldron.Ease.apply(ease, (seconds - from_at) / max(to_at - from_at, 1.0e-9))
    mix(from, to, share)
  end

  defp mix(from, to, share) when is_number(from) and is_number(to), do: from + (to - from) * share

  defp mix(from, to, share)
       when is_tuple(from) and is_tuple(to) and tuple_size(from) == tuple_size(to) do
    from
    |> Tuple.to_list()
    |> Enum.zip(Tuple.to_list(to))
    |> Enum.map(fn {a, b} -> rounded(a, b, a + (b - a) * share) end)
    |> List.to_tuple()
  end

  defp mix(from, _to, share) when share < 1, do: from
  defp mix(_from, to, _share), do: to

  defp rounded(a, b, value) when is_integer(a) and is_integer(b), do: round(value)
  defp rounded(_a, _b, value), do: value

  @doc false
  def __check__(at, condition, message), do: Declare.check!(condition, at, message)
end
