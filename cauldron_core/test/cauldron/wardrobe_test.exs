defmodule Cauldron.WardrobeTest do
  use ExUnit.Case, async: true

  alias Cauldron.Wardrobe
  alias Cauldron.Wardrobe.{Item, Loadout}

  defp sample_wardrobe do
    Wardrobe.new()
    |> Wardrobe.put_body(:human_a, regions: Wardrobe.standard_regions())
    |> Wardrobe.put_body(:human_b, regions: Wardrobe.standard_regions())
    |> Wardrobe.put_item(:braid,
      slot: :hair,
      kind: :skinned,
      asset: "hair/braid.glb"
    )
    |> Wardrobe.put_item(:iron_helm,
      slot: :head,
      kind: :socket,
      socket: "head",
      hides_slots: [:hair],
      asset: "gear/iron_helm.glb"
    )
    |> Wardrobe.put_item(:brigandine,
      slot: :chest,
      kind: :skinned,
      hides_regions: [:torso, :upper_arms],
      assets: %{human_a: "gear/brigandine_a.glb", human_b: "gear/brigandine_b.glb"}
    )
    |> Wardrobe.put_item(:boots,
      slot: :feet,
      kind: :skinned,
      hides_regions: [:feet, :calves],
      asset: "gear/boots.glb"
    )
    |> Wardrobe.put_item(:longsword,
      slot: :main_hand,
      kind: :socket,
      socket: "rightHand",
      asset: "gear/longsword.glb"
    )
    |> Wardrobe.put_item(:shield,
      slot: :off_hand,
      kind: :socket,
      socket: "leftHand",
      asset: "gear/shield.glb"
    )
    |> Wardrobe.put_item(:greatsword,
      slot: :main_hand,
      kind: :socket,
      socket: "rightHand",
      occupies: [:main_hand, :off_hand],
      asset: "gear/greatsword.glb"
    )
  end

  test "equip, resolve, hides_slots, hidden_slots, and hidden_regions" do
    wardrobe = sample_wardrobe()

    loadout =
      Loadout.new(:human_a)
      |> Wardrobe.set_color(:primary, {180, 40, 40})
      |> Wardrobe.set_morph("jaw_width", 0.4)

    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :braid)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :brigandine)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :boots)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :iron_helm)

    resolved = Wardrobe.resolve(wardrobe, loadout)
    ids = Enum.map(resolved.visible_items, & &1.id)

    assert ids == [:iron_helm, :brigandine, :boots]
    assert resolved.hidden_regions == MapSet.new([:torso, :upper_arms, :feet, :calves])
    assert resolved.colors == %{primary: {180, 40, 40}}
    assert resolved.morphs == %{"jaw_width" => 0.4}

    helm_hidden = Wardrobe.set_slot_hidden(loadout, :head, true)
    resolved_no_helm = Wardrobe.resolve(wardrobe, helm_hidden)
    assert Enum.map(resolved_no_helm.visible_items, & &1.id) == [:braid, :brigandine, :boots]
  end

  test "two-handed weapons clear off_hand and equipping off_hand clears two-handed weapons" do
    wardrobe = sample_wardrobe()
    loadout = Loadout.new(:human_a)

    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :longsword)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :shield)
    assert loadout.equipped == %{main_hand: :longsword, off_hand: :shield}

    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :greatsword)
    assert loadout.equipped == %{main_hand: :greatsword}

    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :shield)
    assert loadout.equipped == %{off_hand: :shield}

    loadout = Wardrobe.unequip(loadout, :off_hand)
    assert loadout.equipped == %{}
  end

  test "resolves body-specific variants and unisex fallback" do
    wardrobe = sample_wardrobe()
    {:ok, brigandine} = Wardrobe.fetch_item(wardrobe, :brigandine)
    {:ok, helm} = Wardrobe.fetch_item(wardrobe, :iron_helm)

    assert Wardrobe.asset_for(brigandine, :human_a) == "gear/brigandine_a.glb"
    assert Wardrobe.asset_for(brigandine, :human_b) == "gear/brigandine_b.glb"
    assert Wardrobe.asset_for(helm, :human_b) == "gear/iron_helm.glb"
  end

  test "returns errors on unknown items or slots" do
    wardrobe = Wardrobe.new(slots: [:head]) |> Wardrobe.put_item(:ring, slot: :finger)
    loadout = Loadout.new(:human_a)

    assert {:error, {:unknown_item, :missing}} = Wardrobe.equip(wardrobe, loadout, :missing)
    assert {:error, {:unknown_slot, :finger}} = Wardrobe.equip(wardrobe, loadout, :ring)
    assert_raise ArgumentError, fn -> Item.new(:bad, slot: :head, kind: :magic) end
  end
end
