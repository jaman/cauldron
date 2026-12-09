defmodule Cauldron.Wardrobe do
  @moduledoc """
  A renderer-agnostic catalog of character bodies, equipment slots, and equippable items
  for both 2D paper dolls (`Cauldron2D.PaperDoll`) and 3D modular characters
  (`Cauldron3D.Scene.Character`).

  Games keep only a `Cauldron.Wardrobe.Loadout` in world state and resolve it at render
  time with `resolve/2`:

      wardrobe =
        Cauldron.Wardrobe.new()
        |> Cauldron.Wardrobe.put_body(:human_a, regions: Cauldron.Wardrobe.standard_regions())
        |> Cauldron.Wardrobe.put_item(:tunic, slot: :chest, hides_regions: [:torso], asset: "tunic.glb")
        |> Cauldron.Wardrobe.put_item(:helm, slot: :head, kind: :socket, socket: "head", hides_slots: [:hair], asset: "helm.glb")

      loadout = Cauldron.Wardrobe.Loadout.new(:human_a)
      {:ok, loadout} = Cauldron.Wardrobe.equip(wardrobe, loadout, :tunic)
      resolved = Cauldron.Wardrobe.resolve(wardrobe, loadout)
  """

  alias Cauldron.Wardrobe.{Item, Loadout, Resolved}

  @standard_slots [
    :hair,
    :beard,
    :head,
    :neck,
    :shoulders,
    :back,
    :chest,
    :hands,
    :waist,
    :legs,
    :feet,
    :main_hand,
    :off_hand
  ]

  @standard_regions [
    :head,
    :neck,
    :torso,
    :upper_arms,
    :forearms,
    :hands,
    :pelvis,
    :thighs,
    :calves,
    :feet
  ]

  @type body_spec :: %{
          regions: [Item.region()],
          sockets: [atom() | String.t()],
          morph_names: [String.t()],
          meta: map()
        }

  @type t :: %__MODULE__{
          slots: [Item.slot()],
          bodies: %{optional(term()) => body_spec()},
          items: %{optional(Item.id()) => Item.t()}
        }

  defstruct slots: @standard_slots, bodies: %{}, items: %{}

  @doc "The default ordered equipment and customization slots."
  @spec standard_slots() :: [Item.slot()]
  def standard_slots, do: @standard_slots

  @doc "The canonical Golden Mannequin base body regions."
  @spec standard_regions() :: [Item.region()]
  def standard_regions, do: @standard_regions

  @doc """
  Starts an empty wardrobe catalog.

  ## Options

    * `:slots` — ordered list of allowed slot atoms (defaults to `standard_slots/0`)
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    %__MODULE__{slots: Keyword.get(opts, :slots, @standard_slots)}
  end

  @doc "Registers a body preset (e.g., `:human_a`, `:human_b`)."
  @spec put_body(t(), term(), keyword()) :: t()
  def put_body(%__MODULE__{} = wardrobe, body_id, opts \\ []) do
    spec = %{
      regions: Keyword.get(opts, :regions, @standard_regions),
      sockets: Keyword.get(opts, :sockets, []),
      morph_names: Keyword.get(opts, :morph_names, []),
      meta: Keyword.get(opts, :meta, %{})
    }

    %{wardrobe | bodies: Map.put(wardrobe.bodies, body_id, spec)}
  end

  @doc "Registers an equippable item or customization part from keyword options or an `Item` struct."
  @spec put_item(t(), Item.t()) :: t()
  def put_item(%__MODULE__{} = wardrobe, %Item{} = item) do
    %{wardrobe | items: Map.put(wardrobe.items, item.id, item)}
  end

  @spec put_item(t(), Item.id(), keyword()) :: t()
  def put_item(%__MODULE__{} = wardrobe, item_id, opts) when is_list(opts) do
    put_item(wardrobe, Item.new(item_id, opts))
  end

  @doc "Fetches an item definition by id."
  @spec fetch_item(t(), Item.id()) :: {:ok, Item.t()} | {:error, {:unknown_item, Item.id()}}
  def fetch_item(%__MODULE__{items: items}, item_id) do
    case Map.fetch(items, item_id) do
      {:ok, item} -> {:ok, item}
      :error -> {:error, {:unknown_item, item_id}}
    end
  end

  @doc """
  Equips `item_id` onto `loadout`, clearing any slots occupied by `item` and any previously
  equipped item that occupied `item.slot` (such as replacing a two-handed weapon when
  equipping a shield).
  """
  @spec equip(t(), Loadout.t(), Item.id()) ::
          {:ok, Loadout.t()} | {:error, {:unknown_item, Item.id()} | {:unknown_slot, Item.slot()}}
  def equip(%__MODULE__{} = wardrobe, %Loadout{} = loadout, item_id) do
    with {:ok, item} <- fetch_item(wardrobe, item_id),
         :ok <- check_slots(wardrobe, item.occupies) do
      claimed = MapSet.new(item.occupies)

      cleaned =
        loadout.equipped
        |> Enum.reject(fn {slot, existing_id} ->
          conflicts?(wardrobe, slot, existing_id, claimed)
        end)
        |> Map.new()

      {:ok, %{loadout | equipped: Map.put(cleaned, item.slot, item.id)}}
    end
  end

  @doc "Removes whatever item is equipped in `slot`."
  @spec unequip(Loadout.t(), Item.slot()) :: Loadout.t()
  def unequip(%Loadout{} = loadout, slot) do
    %{loadout | equipped: Map.delete(loadout.equipped, slot)}
  end

  @doc "Sets a color zone (e.g., `:skin`, `:hair`, `:primary`, `:secondary`, `:trim`)."
  @spec set_color(Loadout.t(), atom(), Loadout.color()) :: Loadout.t()
  def set_color(%Loadout{} = loadout, zone, color) when is_atom(zone) do
    %{loadout | colors: Map.put(loadout.colors, zone, color)}
  end

  @doc "Sets a named morph weight on `loadout`."
  @spec set_morph(Loadout.t(), String.t(), number()) :: Loadout.t()
  def set_morph(%Loadout{} = loadout, name, weight)
      when is_binary(name) and is_number(weight) do
    %{loadout | morphs: Map.put(loadout.morphs, name, weight * 1.0)}
  end

  @doc "Toggles whether `slot` is hidden (for example, hiding a helmet while keeping its stats)."
  @spec set_slot_hidden(Loadout.t(), Item.slot(), boolean()) :: Loadout.t()
  def set_slot_hidden(%Loadout{} = loadout, slot, true) when is_atom(slot) do
    %{loadout | hidden_slots: MapSet.put(loadout.hidden_slots, slot)}
  end

  def set_slot_hidden(%Loadout{} = loadout, slot, false) when is_atom(slot) do
    %{loadout | hidden_slots: MapSet.delete(loadout.hidden_slots, slot)}
  end

  @doc """
  Resolves `loadout` against `wardrobe` into visible items in catalog slot order,
  suppressed slots, covered body regions, colors, and morph weights.
  """
  @spec resolve(t(), Loadout.t()) :: Resolved.t()
  def resolve(%__MODULE__{} = wardrobe, %Loadout{} = loadout) do
    candidate_items = ordered_equipped_items(wardrobe, loadout)

    non_player_hidden =
      Enum.reject(candidate_items, &MapSet.member?(loadout.hidden_slots, &1.slot))

    suppressed_slots =
      Enum.reduce(non_player_hidden, loadout.hidden_slots, fn item, acc ->
        Enum.reduce(item.hides_slots, acc, &MapSet.put(&2, &1))
      end)

    visible_items =
      Enum.reject(candidate_items, &MapSet.member?(suppressed_slots, &1.slot))

    hidden_regions =
      Enum.reduce(visible_items, MapSet.new(), fn item, acc ->
        Enum.reduce(item.hides_regions, acc, &MapSet.put(&2, &1))
      end)

    %Resolved{
      body: loadout.body,
      visible_items: visible_items,
      hidden_regions: hidden_regions,
      colors: loadout.colors,
      morphs: loadout.morphs
    }
  end

  @doc "Resolves the asset reference of `item` for `body`."
  @spec asset_for(Item.t(), term()) :: term()
  def asset_for(%Item{} = item, body), do: Item.asset_for(item, body)

  defp check_slots(%__MODULE__{slots: slots}, occupies) do
    case Enum.find(occupies, &(&1 not in slots)) do
      nil -> :ok
      unknown -> {:error, {:unknown_slot, unknown}}
    end
  end

  defp conflicts?(wardrobe, slot, existing_id, claimed) do
    existing_occupies =
      case Map.fetch(wardrobe.items, existing_id) do
        {:ok, %Item{occupies: occupies}} -> occupies
        :error -> [slot]
      end

    MapSet.member?(claimed, slot) or Enum.any?(existing_occupies, &MapSet.member?(claimed, &1))
  end

  defp ordered_equipped_items(%__MODULE__{slots: slots, items: items}, %Loadout{
         equipped: equipped
       }) do
    slot_order =
      slots ++ Enum.reject(Map.keys(equipped), &(&1 in slots))

    for slot <- slot_order,
        {:ok, item_id} <- [Map.fetch(equipped, slot)],
        {:ok, item} <- [Map.fetch(items, item_id)] do
      item
    end
  end
end
