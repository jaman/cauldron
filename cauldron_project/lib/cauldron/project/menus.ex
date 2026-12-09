defmodule Cauldron.Project.Menus do
  @moduledoc """
  A screen's `menu` element at work (`Cauldron.Screen`): while one is shown, the
  project's dialogue keys move its selection and pick an item, which raises
  `signal(item)` for the rules and closes the menu; the actions of its `close:` close it
  with nothing picked; and those keys and actions fire no other rule.
  """

  alias Cauldron.Project.{ScreenView, World}
  alias Cauldron.Rules.Actions

  @doc "The shown menu element of the scene's screen, or `nil`."
  @spec open(World.t()) :: map() | nil
  def open(%World{scene: nil}), do: nil

  def open(world) do
    case world.scene.__cauldron__(:screen) do
      nil ->
        nil

      screen ->
        Enum.find(
          screen.__cauldron__(:elements),
          &(&1.kind == :menu and ScreenView.shown?(world, &1.name))
        )
    end
  end

  @doc "`world` after `pressed` moved or picked in `menu`."
  @spec keys(World.t(), map(), MapSet.t(atom())) :: World.t()
  def keys(world, menu, pressed) do
    keys = world.project.__cauldron__(:project).dialogue
    items = Map.get(menu.opts, :items, [])
    selected = Map.get(world.camera, {:menu, menu.name}, 1)

    cond do
      Enum.any?(closing(menu), &MapSet.member?(pressed, &1)) -> close(world, menu)
      MapSet.member?(pressed, keys.up) -> select(world, menu, max(1, selected - 1))
      MapSet.member?(pressed, keys.down) -> select(world, menu, min(length(items), selected + 1))
      MapSet.member?(pressed, keys.advance) -> pick(world, menu, Enum.at(items, selected - 1))
      true -> world
    end
  end

  @doc "The actions shown `menu` takes for itself: the dialogue keys and its `close:` actions."
  @spec taken(World.t(), map()) :: [atom()]
  def taken(world, menu) do
    keys = world.project.__cauldron__(:project).dialogue
    [keys.up, keys.down, keys.advance | closing(menu)]
  end

  defp closing(menu), do: List.wrap(Map.get(menu.opts, :close, []))

  defp select(world, menu, n), do: %{world | camera: Map.put(world.camera, {:menu, menu.name}, n)}

  defp pick(world, _menu, nil), do: world

  defp pick(world, menu, {item, _label}),
    do: %{close(world, menu) | signals: world.signals ++ [item]}

  defp close(world, menu) do
    world = Actions.hide_element(world, menu.name)
    %{world | camera: Map.put(world.camera, {:menu, menu.name}, 1)}
  end
end
