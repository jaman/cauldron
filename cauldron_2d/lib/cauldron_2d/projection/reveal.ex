defmodule Cauldron2D.Projection.Reveal do
  @moduledoc """
  Keeps a mover in sight when something stands between it and the viewer: the isometric
  and oblique views take one as their `:reveal` option.

      Cauldron2D.Projection.Iso.compose(:my_game,
        focus: focus,
        cell: &MyGame.cell/1,
        size: {320, 200},
        movers: [{:hero, at, heading, %{reveal: true}}, {:guard, guard_at, 0.0}],
        reveal: [style: :silhouette, color: {236, 240, 255}, opacity: 0.55]
      )

  A mover is revealed when its fourth element, a map, has `reveal: true`, or every mover
  with `movers: :all`. What hides it is whatever the view paints over it after it:
  standing arts (`:walls`), and with `:sprites` in `:hidden_by` also other movers and
  standing overlays of no height. The part that is hidden is found exactly, from the runs
  of what is painted over it.

  `:style` says how a hidden mover shows:

    * `:silhouette` — the hidden part in one `:color`, mixed in over what hides it by
      `:opacity`, drawn after the picture is lit so it reads at night
    * `:ghost` — the hidden part in its own colors, mixed in over what hides it by
      `:opacity`, lit as what hides it
    * `:fade` — whatever hides the mover is drawn see-through, `:opacity` of it over what
      lies behind, and lit as what lies behind; overlapping things fade as one, each mixed
      with what was there before any of them
    * `:cutaway` — whatever hides the mover is left out

  Every field takes its default from `config :cauldron_2d, Cauldron2D.Projection.Reveal`
  where that sets it, and else from `settings/0`.
  """

  alias Cauldron2D.Projection.Canvas
  alias Cauldron2D.Projection.Lighting.Where

  @settings [
    style: [default: :silhouette, doc: "`:silhouette`, `:ghost`, `:fade` or `:cutaway`"],
    color: [default: {236, 240, 255}, doc: "a silhouette's color"],
    opacity: [
      default: 0.5,
      limits: {0.0, 1.0},
      doc: "how much of a silhouette or ghost shows, or of what hides the mover under `:fade`"
    ],
    movers: [default: :marked, doc: "`:marked`, those with `reveal: true`, or `:all`"],
    hidden_by: [default: [:walls], doc: "what hides a mover: `:walls`, and `:sprites`"]
  ]

  @styles [:silhouette, :ghost, :fade, :cutaway]

  @enforce_keys Keyword.keys(@settings)
  defstruct Keyword.keys(@settings)

  @type kind :: :floor | :wall | :sprite | :revealed
  @type t :: %__MODULE__{
          style: :silhouette | :ghost | :fade | :cutaway,
          color: {byte(), byte(), byte()},
          opacity: float(),
          movers: :marked | :all,
          hidden_by: [:walls | :sprites]
        }

  @doc "Every field a reveal has, each with its default, its limits where it has them and what it means."
  @spec settings() :: keyword(keyword())
  def settings, do: @settings

  @doc """
  A reveal from its fields, a map or a keyword list; a reveal passed back in is returned
  as it is, and `nil` stays `nil`. Raises `ArgumentError` for a field out of its range.
  """
  @spec new(t() | keyword() | map() | nil) :: t() | nil
  def new(nil), do: nil
  def new(%__MODULE__{} = reveal), do: reveal

  def new(fields) do
    given = Map.new(fields)
    configured = Map.new(Application.get_env(:cauldron_2d, __MODULE__, []))

    @settings
    |> Map.new(fn {key, spec} ->
      {key, Map.get(given, key, Map.get(configured, key, Keyword.fetch!(spec, :default)))}
    end)
    |> then(&struct!(__MODULE__, &1))
    |> checked()
  end

  defp checked(%__MODULE__{} = reveal) do
    cond do
      reveal.style not in @styles ->
        raise ArgumentError,
              ":style must be one of #{inspect(@styles)}, got #{inspect(reveal.style)}"

      not (is_number(reveal.opacity) and reveal.opacity >= 0 and reveal.opacity <= 1) ->
        raise ArgumentError, ":opacity must be 0.0 to 1.0, got #{inspect(reveal.opacity)}"

      reveal.movers not in [:marked, :all] ->
        raise ArgumentError, ":movers must be :marked or :all, got #{inspect(reveal.movers)}"

      not Enum.all?(reveal.hidden_by, &(&1 in [:walls, :sprites])) ->
        raise ArgumentError,
              ":hidden_by must list :walls and :sprites, got #{inspect(reveal.hidden_by)}"

      true ->
        %{reveal | opacity: reveal.opacity / 1}
    end
  end

  @doc """
  The kind a mover with `opts` is painted as: `:revealed` when the reveal keeps it in
  sight, else `:sprite`.
  """
  @spec kind(t() | nil, map()) :: :revealed | :sprite
  def kind(nil, _opts), do: :sprite
  def kind(%__MODULE__{movers: :all}, _opts), do: :revealed
  def kind(%__MODULE__{}, %{reveal: true}), do: :revealed
  def kind(%__MODULE__{}, _opts), do: :sprite

  @doc "`canvas` made to keep revealed movers in sight as `reveal` asks, or as it is for `nil`."
  @spec held(Canvas.t(), t() | nil) :: Canvas.t()
  def held(canvas, nil), do: canvas

  def held(canvas, %__MODULE__{} = reveal),
    do: Map.put(canvas, :reveal, %{rules: reveal, shown: []})

  @doc """
  `stamp` painted at `at`, and `where`, its where-stamp or `nil`, into the canvas's
  where-canvas, as a thing of `kind`. A `:revealed` mover is remembered; a `:wall` or
  `:sprite` painted over one, where the reveal counts it as hiding, is drawn as the style
  asks or has the part it hides remembered.
  """
  @spec paint(Canvas.t(), kind(), Canvas.stamp(), {integer(), integer()}, Canvas.stamp() | nil) ::
          Canvas.t()
  def paint(canvas, kind, stamp, at, where \\ nil)

  def paint(%{reveal: state} = canvas, :revealed, stamp, at, where) do
    shown = %{
      runs: absolute(stamp.runs, at),
      where: where && absolute(where.runs, at),
      box: box(stamp, at),
      hidden: []
    }

    canvas
    |> plain(stamp, at, where, 1.0)
    |> Map.put(:reveal, %{state | shown: [shown | state.shown]})
  end

  def paint(%{reveal: state} = canvas, kind, stamp, at, where) when kind in [:wall, :sprite] do
    hides? = hiding(kind) in state.rules.hidden_by
    box = box(stamp, at)
    under = if hides?, do: Enum.filter(state.shown, &overlap?(&1.box, box)), else: []
    hidden_by(canvas, state, under, {stamp, at, where})
  end

  def paint(canvas, _kind, stamp, at, where), do: plain(canvas, stamp, at, where, 1.0)

  @doc """
  Whether a `kind` of thing filling `box`, `{left, top, right, bottom}` in canvas pixels,
  would hide part of a revealed mover painted before it, as the reveal counts hiding.
  """
  @spec covers?(Canvas.t(), :wall | :sprite, {integer(), integer(), integer(), integer()}) ::
          boolean()
  def covers?(%{reveal: state}, kind, box),
    do: hiding(kind) in state.rules.hidden_by and Enum.any?(state.shown, &overlap?(&1.box, box))

  def covers?(_canvas, _kind, _box), do: false

  defp hiding(:wall), do: :walls
  defp hiding(:sprite), do: :sprites

  defp hidden_by(canvas, _state, [], {stamp, at, where}), do: plain(canvas, stamp, at, where, 1.0)

  defp hidden_by(canvas, %{rules: %{style: :fade} = rules}, _under, {stamp, at, _where}),
    do: Canvas.paint(canvas, stamp, at, {:veil, rules.opacity})

  defp hidden_by(canvas, %{rules: %{style: :cutaway}}, _under, _painted), do: canvas

  defp hidden_by(canvas, state, under, {stamp, at, where}) do
    runs = absolute(stamp.runs, at)

    shown =
      Enum.map(state.shown, fn mover ->
        if mover in under,
          do: %{mover | hidden: covered(mover.runs, runs) ++ mover.hidden},
          else: mover
      end)

    canvas
    |> plain(stamp, at, where, 1.0)
    |> Map.put(:reveal, %{state | shown: shown})
  end

  defp plain(canvas, stamp, at, where, opacity),
    do: canvas |> Canvas.paint(stamp, at, opacity) |> where_painted(where, at)

  defp where_painted(canvas, nil, _at), do: canvas
  defp where_painted(canvas, where, at), do: Where.paint(canvas, where, at)

  defp absolute(runs, {x0, y0}),
    do: for({y, x, pixels} <- runs, do: {y0 + y, x0 + x, pixels})

  defp box(%{width: width, height: height}, {x0, y0}), do: {x0, y0, x0 + width, y0 + height}

  defp overlap?({left, top, right, bottom}, {other_left, other_top, other_right, other_bottom}),
    do: left < other_right and other_left < right and top < other_bottom and other_top < bottom

  defp covered(mover_runs, runs) do
    by_row = Enum.group_by(runs, &elem(&1, 0))

    for {y, x, pixels} <- mover_runs,
        {_row, over_x, over} <- Map.get(by_row, y, []),
        from = max(x, over_x),
        to = min(x + div(byte_size(pixels), 4), over_x + div(byte_size(over), 4)),
        to > from,
        do: {y, from, to}
  end

  @doc """
  `canvas` with the hidden part of every revealed mover drawn in its own colors, under
  `:ghost`, lit as the mover rather than as what hides it; called before the picture is
  lit.
  """
  @spec ghosts(Canvas.t()) :: Canvas.t()
  def ghosts(%{reveal: %{rules: %{style: :ghost} = rules, shown: shown}} = canvas) do
    Enum.reduce(shown, canvas, fn mover, acc ->
      acc
      |> overlay(mover, rules.opacity, fn {y, from, to} -> own(mover.runs, y, from, to) end)
      |> lit_as_mover(mover)
    end)
  end

  def ghosts(canvas), do: canvas

  @doc """
  `canvas` with the hidden part of every revealed mover drawn in the silhouette color,
  under `:silhouette`; called after the picture is lit.
  """
  @spec silhouettes(Canvas.t()) :: Canvas.t()
  def silhouettes(%{reveal: %{rules: %{style: :silhouette} = rules, shown: shown}} = canvas) do
    {red, green, blue} = rules.color

    Enum.reduce(shown, canvas, fn mover, acc ->
      overlay(acc, mover, rules.opacity, fn {_y, from, to} ->
        :binary.copy(<<red, green, blue, 255>>, to - from)
      end)
    end)
  end

  def silhouettes(canvas), do: canvas

  defp lit_as_mover(
         %{where: where} = canvas,
         %{where: [_ | _] = shown_where, hidden: [_ | _]} = mover
       ) do
    runs = for {y, from, to} <- merged(mover.hidden), do: {y, from, own(shown_where, y, from, to)}
    stamp = %{width: canvas.width, height: canvas.height, runs: runs, packed: Canvas.packed(runs)}
    %{canvas | where: Canvas.paint(where, stamp, {0, 0})}
  end

  defp lit_as_mover(canvas, _mover), do: canvas

  defp overlay(canvas, %{hidden: []}, _opacity, _pixels), do: canvas

  defp overlay(canvas, mover, opacity, pixels) do
    runs = for {y, from, _to} = span <- merged(mover.hidden), do: {y, from, pixels.(span)}

    stamp = %{
      width: canvas.width,
      height: canvas.height,
      runs: runs,
      packed: Canvas.packed(runs)
    }

    Canvas.paint(canvas, stamp, {0, 0}, opacity)
  end

  defp merged(spans) do
    spans
    |> Enum.sort()
    |> Enum.reduce([], fn
      {y, from, to}, [{y, last_from, last_to} | rest] when from <= last_to ->
        [{y, last_from, max(to, last_to)} | rest]

      span, acc ->
        [span | acc]
    end)
    |> Enum.reverse()
  end

  defp own(runs, y, from, to) do
    {_y, x, pixels} =
      Enum.find(runs, fn {row, x, pixels} ->
        row == y and x <= from and from < x + div(byte_size(pixels), 4)
      end)

    binary_part(pixels, (from - x) * 4, (to - from) * 4)
  end
end
