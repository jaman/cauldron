defmodule Cauldron3D.Scene.WardrobeStarterKitTest do
  use ExUnit.Case, async: true

  alias Cauldron.Wardrobe
  alias Cauldron.Wardrobe.Loadout
  alias Cauldron2D.{Atlas, Raster}
  alias Cauldron3D.Formats.{Gltf, Mannequin}
  alias Cauldron3D.Formats.Gltf.Clip
  alias Cauldron3D.Scene.{Capabilities, Character, Handle, Instance, Pose, Transform}
  alias Cauldron3D.Scene.Character.Baker

  @assets_root Path.expand("../../../../assets/wardrobe", __DIR__)

  defmodule CountingTarget do
    defstruct [:counter]

    def new, do: %__MODULE__{counter: :atomics.new(1, signed: false)}

    defimpl Cauldron3D.Scene.Target do
      def submit(_t, _changes), do: :ok
      def mesh(t, _mesh), do: alloc(t, :mesh)
      def texture(t, _tex), do: alloc(t, :texture)
      def canvas(t, _canvas), do: alloc(t, :texture)
      def material(t, _mat), do: alloc(t, :material)
      def scatter(t, _scatter), do: alloc(t, :scatter)
      def release(_t, _handle), do: :ok
      def capabilities(_t), do: %Capabilities{}

      defp alloc(%{counter: counter}, kind) do
        %Handle{kind: kind, id: :atomics.add_get(counter, 1, 1), ref: make_ref()}
      end
    end
  end

  defp load_glb!(rel_path) do
    {:ok, doc} = Gltf.read(Path.join(@assets_root, rel_path))
    doc
  end

  defp starter_wardrobe do
    Wardrobe.new()
    |> Wardrobe.put_body(:human_a, regions: Wardrobe.standard_regions())
    |> Wardrobe.put_body(:human_b, regions: Wardrobe.standard_regions())
    |> Wardrobe.put_item(:tunic,
      slot: :chest,
      kind: :skinned,
      hides_regions: [:torso, :upper_arms],
      assets: %{human_a: "fitted/tunic_a.glb", human_b: "fitted/tunic_b.glb"}
    )
    |> Wardrobe.put_item(:cuirass,
      slot: :chest,
      kind: :skinned,
      hides_regions: [:torso],
      assets: %{human_a: "fitted/cuirass_a.glb", human_b: "fitted/cuirass_b.glb"}
    )
    |> Wardrobe.put_item(:robe,
      slot: :chest,
      kind: :skinned,
      hides_regions: [:torso, :pelvis, :thighs],
      assets: %{human_a: "fitted/robe_a.glb", human_b: "fitted/robe_b.glb"}
    )
    |> Wardrobe.put_item(:trousers,
      slot: :legs,
      kind: :skinned,
      hides_regions: [:pelvis, :thighs, :calves],
      assets: %{human_a: "fitted/trousers_a.glb", human_b: "fitted/trousers_b.glb"}
    )
    |> Wardrobe.put_item(:boots,
      slot: :feet,
      kind: :skinned,
      hides_regions: [:feet, :calves],
      assets: %{human_a: "fitted/boots_a.glb", human_b: "fitted/boots_b.glb"}
    )
    |> Wardrobe.put_item(:gloves,
      slot: :hands,
      kind: :skinned,
      hides_regions: [:hands, :forearms],
      assets: %{human_a: "fitted/gloves_a.glb", human_b: "fitted/gloves_b.glb"}
    )
    |> Wardrobe.put_item(:cloak,
      slot: :back,
      kind: :skinned,
      assets: %{human_a: "fitted/cloak_a.glb", human_b: "fitted/cloak_b.glb"}
    )
    |> Wardrobe.put_item(:hair_short,
      slot: :hair,
      kind: :skinned,
      asset: "fitted/hair_short.glb"
    )
    |> Wardrobe.put_item(:hair_ponytail,
      slot: :hair,
      kind: :skinned,
      asset: "fitted/hair_ponytail.glb"
    )
    |> Wardrobe.put_item(:iron_helm,
      slot: :head,
      kind: :socket,
      socket: "socket:head",
      hides_slots: [:hair],
      asset: "props/iron_helm.glb"
    )
    |> Wardrobe.put_item(:wizard_hat,
      slot: :head,
      kind: :socket,
      socket: "socket:head",
      asset: "props/wizard_hat.glb"
    )
    |> Wardrobe.put_item(:longsword,
      slot: :main_hand,
      kind: :socket,
      socket: "socket:main_hand",
      asset: "props/longsword.glb"
    )
    |> Wardrobe.put_item(:staff,
      slot: :main_hand,
      kind: :socket,
      socket: "socket:main_hand",
      asset: "props/staff.glb"
    )
    |> Wardrobe.put_item(:kite_shield,
      slot: :off_hand,
      kind: :socket,
      socket: "socket:off_hand",
      asset: "props/kite_shield.glb"
    )
  end

  test "validates every Blender-exported starter kit GLB against both Golden Mannequins" do
    manifest = Path.join(@assets_root, "manifest.json") |> File.read!() |> JSON.decode!()

    bases =
      Map.new(manifest["bases"], fn {body_id, spec} ->
        doc = load_glb!(spec["asset"])
        assert {:ok, report} = Mannequin.validate_base(doc, require_regions: true)
        assert map_size(report.regions) == 10
        assert Enum.sort(Enum.map(doc.animations, & &1.name)) == ["Idle", "Swing", "Walk"]
        {body_id, doc}
      end)

    for {_item_id, spec} <- manifest["items"] do
      kind = if spec["kind"] == "skinned", do: :skinned, else: :socket
      opts = if spec["socket"], do: [kind: kind, socket: spec["socket"]], else: [kind: kind]

      case spec do
        %{"assets" => assets} ->
          for {body_id, rel} <- assets do
            assert {:ok, _} = Mannequin.validate_gear(bases[body_id], load_glb!(rel), opts)
          end

        %{"asset" => rel} ->
          for {_body_id, base_doc} <- bases do
            assert {:ok, _} = Mannequin.validate_gear(base_doc, load_glb!(rel), opts)
          end
      end
    end
  end

  test "equips full knight and mage loadouts on real Blender GLBs and animates Walk & Swing clips" do
    wardrobe = starter_wardrobe()
    loader = fn rel -> Gltf.read(Path.join(@assets_root, rel)) end
    target = CountingTarget.new()

    human_a = load_glb!("bases/human_a.glb")
    {:ok, knight, _init} = Character.upload(target, human_a, first_id: 100)

    knight_loadout =
      Loadout.new(:human_a)
      |> Wardrobe.set_color(:primary, {180, 35, 35})
      |> Wardrobe.set_morph("jaw_width", 0.5)
      |> Wardrobe.set_morph("smile", 0.25)

    knight_loadout =
      Enum.reduce(
        [
          :hair_ponytail,
          :iron_helm,
          :tunic,
          :trousers,
          :boots,
          :gloves,
          :cloak,
          :longsword,
          :kite_shield
        ],
        knight_loadout,
        fn item_id, acc ->
          {:ok, next} = Wardrobe.equip(wardrobe, acc, item_id)
          next
        end
      )

    {:ok, knight, _changes} =
      Character.apply_wardrobe(knight, target, wardrobe, knight_loadout, loader)

    refute Map.has_key?(knight.slots, :hair)
    assert Map.has_key?(knight.slots, :head)
    assert Map.has_key?(knight.slots, :chest)
    assert Map.has_key?(knight.slots, :main_hand)
    assert Map.has_key?(knight.slots, :off_hand)

    assert Character.hidden_regions(knight) ==
             MapSet.new([
               :torso,
               :upper_arms,
               :pelvis,
               :thighs,
               :calves,
               :feet,
               :hands,
               :forearms
             ])

    swing = Enum.find(human_a.animations, &(&1.name == "Swing"))
    t0_changes = Character.pose(knight, Clip.sample(swing, 0.0), Transform.new())
    t1_changes = Character.pose(knight, Clip.sample(swing, 0.3), Transform.new())

    sword_id = knight.slots[:main_hand].instances |> Map.keys() |> hd()

    {:instance, ^sword_id, %Instance{transform: sword_t0}} =
      Enum.find(t0_changes, &match?({:instance, ^sword_id, _}, &1))

    {:instance, ^sword_id, %Instance{transform: sword_t1}} =
      Enum.find(t1_changes, &match?({:instance, ^sword_id, _}, &1))

    refute sword_t0.position == sword_t1.position

    head_id = hd(knight.regions[:head])

    {:pose, ^head_id, %Pose{weights: weights}} =
      Enum.find(t0_changes, &match?({:pose, ^head_id, _}, &1))

    assert length(weights) == 4
    assert Enum.any?(weights, &(&1 > 0.4))

    human_b = load_glb!("bases/human_b.glb")
    {:ok, mage, _} = Character.upload(target, human_b, first_id: 500)

    mage_loadout =
      Enum.reduce(
        [:hair_short, :wizard_hat, :robe, :boots, :staff],
        Loadout.new(:human_b),
        fn item_id, acc ->
          {:ok, next} = Wardrobe.equip(wardrobe, acc, item_id)
          next
        end
      )

    {:ok, mage, _} = Character.apply_wardrobe(mage, target, wardrobe, mage_loadout, loader)
    assert Map.has_key?(mage.slots, :hair)
    assert Map.has_key?(mage.slots, :head)
    walk = Enum.find(human_b.animations, &(&1.name == "Walk"))
    assert length(Character.pose(mage, Clip.sample(walk, 0.25, loop: true))) >= 6
  end

  test "bakes real Blender Golden Mannequin knight loadout into a multi-pose Cauldron2D.Atlas entry" do
    wardrobe = starter_wardrobe()
    loader = fn rel -> Gltf.read(Path.join(@assets_root, rel)) end
    human_a = load_glb!("bases/human_a.glb")
    walk = Enum.find(human_a.animations, &(&1.name == "Walk"))

    loadout =
      Enum.reduce(
        [:iron_helm, :tunic, :trousers, :boots, :longsword, :kite_shield],
        Loadout.new(:human_a) |> Wardrobe.set_color(:primary, {200, 45, 45}),
        fn item_id, acc ->
          {:ok, next} = Wardrobe.equip(wardrobe, acc, item_id)
          next
        end
      )

    {:ok, baked} =
      Baker.bake(human_a,
        size: {24, 32},
        poses: [:front, :side, :back],
        clip: walk,
        times: [0.0, 0.5],
        setup: fn character, target ->
          Character.apply_wardrobe(character, target, wardrobe, loadout, loader)
        end
      )

    atlas =
      Atlas.new(:baked_knight_test, tile: 16)
      |> Atlas.put(:knight, baked.frames, poses: baked.poses, fps: 6, glyph: "K ")

    entry = Atlas.entry(atlas, :knight)
    assert entry.size == {24, 32}
    assert length(entry.frames) == 2
    assert Map.keys(entry.poses) |> Enum.sort() == [:back, :front, :side]

    front_px = Raster.to_rgba_binary(hd(baked.poses.front))
    side_px = Raster.to_rgba_binary(hd(baked.poses.side))
    assert front_px != side_px
  end
end
