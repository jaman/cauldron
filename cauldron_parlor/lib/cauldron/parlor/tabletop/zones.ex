defmodule Cauldron.Parlor.Tabletop.Zones do
  @moduledoc """
  Visibility-tagged item containers for tabletop games.

  Each named zone holds an ordered list of items and a visibility policy (`:public`,
  `{:owner, seat}`, `:hidden`, or `:gm`). Calling `project/3` for a viewer automatically
  redacts hidden or other players' private zones to `%{count: n}` so secret hands never leak.
  """

  @type visibility :: :public | {:owner, term()} | :hidden | :gm
  @type zone :: %{visibility: visibility(), items: [term()]}
  @type t :: %__MODULE__{zones: %{term() => zone()}}

  defstruct zones: %{}

  @doc "An empty collection of zones."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Declares or replaces a zone named `name` with `visibility` and initial `items`."
  @spec put(t(), term(), visibility(), [term()]) :: t()
  def put(%__MODULE__{zones: zones} = state, name, visibility, items \\ [])
      when is_list(items) do
    %{state | zones: Map.put(zones, name, %{visibility: visibility, items: items})}
  end

  @doc "Returns the full items list of `name` (for authoritative server logic)."
  @spec items(t(), term()) :: [term()]
  def items(%__MODULE__{zones: zones}, name) do
    case Map.get(zones, name) do
      %{items: list} -> list
      nil -> []
    end
  end

  @doc "Updates the items list of `name` using `fun`."
  @spec update(t(), term(), ([term()] -> [term()])) :: t()
  def update(%__MODULE__{zones: zones} = state, name, fun) when is_function(fun, 1) do
    zone = Map.fetch!(zones, name)
    %{state | zones: Map.put(zones, name, %{zone | items: fun.(zone.items)})}
  end

  @doc "Moves `item` from `from_zone` to the end of `to_zone`."
  @spec move(t(), term(), term(), term()) :: {:ok, t()} | {:error, :not_found}
  def move(%__MODULE__{} = state, from_zone, to_zone, item) do
    source = items(state, from_zone)

    if item in source do
      next =
        state
        |> update(from_zone, &List.delete(&1, item))
        |> update(to_zone, &(&1 ++ [item]))

      {:ok, next}
    else
      {:error, :not_found}
    end
  end

  @doc "Draws `count` items from the front of `from_zone` into `to_zone`."
  @spec deal(t(), term(), term(), non_neg_integer()) :: {[term()], t()}
  def deal(%__MODULE__{} = state, from_zone, to_zone, count) do
    {taken, rest} = Enum.split(items(state, from_zone), count)

    next =
      state
      |> update(from_zone, fn _ -> rest end)
      |> update(to_zone, &(&1 ++ taken))

    {taken, next}
  end

  @doc """
  Projects every zone for a viewer with `role` (`:table | :seat | :gm | :spectator`) and
  `viewer_id`. Visible zones return `%{visible: true, items: items, count: length}`;
  redacted zones return `%{visible: false, count: length}`.
  """
  @spec project(t(), atom(), term()) :: %{term() => map()}
  def project(%__MODULE__{zones: zones}, role, viewer_id) do
    Map.new(zones, fn {name, %{visibility: vis, items: list}} ->
      if visible?(vis, role, viewer_id) do
        {name, %{visible: true, items: list, count: length(list)}}
      else
        {name, %{visible: false, count: length(list)}}
      end
    end)
  end

  defp visible?(:public, _role, _viewer_id), do: true
  defp visible?(:gm, :gm, _viewer_id), do: true
  defp visible?({:owner, owner}, :gm, _viewer_id) when owner != nil, do: true
  defp visible?({:owner, owner}, _role, viewer_id), do: owner == viewer_id
  defp visible?(_vis, _role, _viewer_id), do: false
end
