defmodule Cauldron3D.Scene.CharacterTest do
  use ExUnit.Case, async: true

  alias Cauldron.Wardrobe
  alias Cauldron.Wardrobe.Loadout
  alias Cauldron2D.Raster
  alias Cauldron3D.Formats.{Gltf, Mannequin}
  alias Cauldron3D.Formats.Gltf.Clip

  alias Cauldron3D.Scene.{
    Capabilities,
    Character,
    Handle,
    Instance,
    Pose,
    Quat,
    Texture,
    Transform
  }

  alias Cauldron3D.Scene.Character.{Baker, Dye}

  @identity {1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0}

  defmodule FakeTarget do
    defstruct [:pid, :counter]

    def new(pid), do: %__MODULE__{pid: pid, counter: :atomics.new(1, signed: false)}

    defimpl Cauldron3D.Scene.Target do
      def submit(%{pid: pid}, changes) do
        send(pid, {:submit, changes})
        :ok
      end

      def mesh(t, mesh), do: alloc(t, :mesh, mesh)
      def texture(t, tex), do: alloc(t, :texture, tex)
      def canvas(t, canvas), do: alloc(t, :texture, canvas)
      def material(t, mat), do: alloc(t, :material, mat)
      def scatter(t, scatter), do: alloc(t, :scatter, scatter)

      def release(%{pid: pid}, handle) do
        send(pid, {:release, handle})
        :ok
      end

      def capabilities(_t), do: %Capabilities{}

      defp alloc(%{pid: pid, counter: counter}, kind, value) do
        id = :atomics.add_get(counter, 1, 1)
        handle = %Handle{kind: kind, id: id, ref: make_ref()}
        send(pid, {:upload, kind, handle, value})
        handle
      end
    end
  end

  defp material(name, base_color) do
    %{
      name: name,
      base_color: base_color,
      base_texture: nil,
      metallic: 0.0,
      roughness: 0.8,
      metallic_roughness_texture: nil,
      emissive: {0.0, 0.0, 0.0},
      emissive_strength: 1.0,
      emissive_texture: nil,
      normal_texture: nil,
      normal_scale: 1.0,
      occlusion_texture: nil,
      alpha_mode: :opaque,
      alpha_cutoff: 0.5,
      double_sided: false,
      unlit: false
    }
  end

  defp box_primitive(cx, cy, cz, sx, sy, sz, opts \\ []) do
    {hx, hy, hz} = {sx / 2, sy / 2, sz / 2}

    verts = [
      {cx - hx, cy - hy, cz - hz},
      {cx + hx, cy - hy, cz - hz},
      {cx + hx, cy + hy, cz - hz},
      {cx - hx, cy + hy, cz - hz},
      {cx - hx, cy - hy, cz + hz},
      {cx + hx, cy - hy, cz + hz},
      {cx + hx, cy + hy, cz + hz},
      {cx - hx, cy + hy, cz + hz}
    ]

    indices_list = [
      0,
      2,
      1,
      0,
      3,
      2,
      4,
      5,
      6,
      4,
      6,
      7,
      0,
      1,
      5,
      0,
      5,
      4,
      2,
      3,
      7,
      2,
      7,
      6,
      0,
      4,
      7,
      0,
      7,
      3,
      1,
      2,
      6,
      1,
      6,
      5
    ]

    positions =
      for {x, y, z} <- verts,
          into: <<>>,
          do: <<x::float-little-32, y::float-little-32, z::float-little-32>>

    normals =
      for _ <- verts,
          into: <<>>,
          do: <<0.0::float-little-32, 0.0::float-little-32, -1.0::float-little-32>>

    uvs = for _ <- verts, into: <<>>, do: <<0.5::float-little-32, 0.5::float-little-32>>
    indices = for idx <- indices_list, into: <<>>, do: <<idx::little-32>>

    {joints, weights} = skin_buffers(verts, Keyword.get(opts, :joint))
    targets = morph_targets(verts, Keyword.get(opts, :morph_deltas, []))

    %{
      positions: positions,
      normals: normals,
      uvs: uvs,
      uvs1: nil,
      colors: nil,
      joints: joints,
      weights: weights,
      indices: indices,
      material: Keyword.get(opts, :material, 0),
      targets: targets
    }
  end

  defp skin_buffers(_verts, nil), do: {nil, nil}

  defp skin_buffers(verts, joint) do
    joints =
      for _ <- verts,
          into: <<>>,
          do: <<joint::little-32, 0::little-32, 0::little-32, 0::little-32>>

    weights =
      for _ <- verts,
          into: <<>>,
          do:
            <<1.0::little-float-32, 0.0::little-float-32, 0.0::little-float-32,
              0.0::little-float-32>>

    {joints, weights}
  end

  defp morph_targets(verts, deltas) do
    Enum.map(deltas, fn {dx, dy, dz} ->
      %{
        positions:
          for(
            _ <- verts,
            into: <<>>,
            do: <<dx::float-little-32, dy::float-little-32, dz::float-little-32>>
          ),
        normals: nil
      }
    end)
  end

  defp node(name, parent, children, opts \\ []) do
    %{
      name: name,
      parent: parent,
      children: children,
      mesh: Keyword.get(opts, :mesh),
      skin: Keyword.get(opts, :skin),
      translation: Keyword.get(opts, :translation, {0.0, 0.0, 0.0}),
      rotation: Keyword.get(opts, :rotation, {0.0, 0.0, 0.0, 1.0}),
      scale: Keyword.get(opts, :scale, {1.0, 1.0, 1.0})
    }
  end

  defp golden_mannequin do
    bones = [
      {"hips", nil, [1, 13, 16], {0.0, 0.9, 0.0}},
      {"spine", 0, [2], {0.0, 0.15, 0.0}},
      {"chest", 1, [3, 5, 9], {0.0, 0.2, 0.0}},
      {"neck", 2, [4], {0.0, 0.2, 0.0}},
      {"head", 3, [], {0.0, 0.15, 0.0}},
      {"leftShoulder", 2, [6], {-0.15, 0.15, 0.0}},
      {"leftUpperArm", 5, [7], {-0.1, 0.0, 0.0}},
      {"leftLowerArm", 6, [8], {-0.2, -0.2, 0.0}},
      {"leftHand", 7, [], {-0.15, -0.2, 0.0}},
      {"rightShoulder", 2, [10], {0.15, 0.15, 0.0}},
      {"rightUpperArm", 9, [11], {0.1, 0.0, 0.0}},
      {"rightLowerArm", 10, [12], {0.2, -0.2, 0.0}},
      {"rightHand", 11, [], {0.15, -0.2, 0.0}},
      {"leftUpperLeg", 0, [14], {-0.12, -0.05, 0.0}},
      {"leftLowerLeg", 13, [15], {0.0, -0.4, 0.0}},
      {"leftFoot", 14, [], {0.0, -0.45, 0.0}},
      {"rightUpperLeg", 0, [17], {0.12, -0.05, 0.0}},
      {"rightLowerLeg", 16, [18], {0.0, -0.4, 0.0}},
      {"rightFoot", 17, [], {0.0, -0.45, 0.0}}
    ]

    bone_nodes =
      Enum.map(bones, fn {name, parent, children, translation} ->
        node(name, parent, children, translation: translation)
      end)

    mesh_base = length(bone_nodes)

    mesh_nodes = [
      node("region:head", nil, [], mesh: 0, skin: 0),
      node("region:torso", nil, [], mesh: 1, skin: 0),
      node("region:feet", nil, [], mesh: 2, skin: 0)
    ]

    %Gltf{
      nodes: bone_nodes ++ mesh_nodes,
      materials: [material("skin", {0.9, 0.8, 0.7, 1.0})],
      meshes: [
        %{
          name: "region:head",
          primitives: [
            box_primitive(0.0, 1.6, 0.0, 0.25, 0.28, 0.25,
              joint: 4,
              morph_deltas: [{0.05, 0.0, 0.0}, {0.0, 0.03, 0.0}]
            )
          ],
          weights: [0.0, 0.0],
          target_names: ["jaw_width", "smile"]
        },
        %{
          name: "region:torso",
          primitives: [box_primitive(0.0, 1.15, 0.0, 0.42, 0.55, 0.24, joint: 2)],
          weights: [],
          target_names: []
        },
        %{
          name: "region:feet",
          primitives: [box_primitive(0.0, 0.12, 0.0, 0.36, 0.24, 0.26, joint: 15)],
          weights: [],
          target_names: []
        }
      ],
      skins: [
        %{
          name: "mannequin_skin",
          joints: Enum.to_list(0..(mesh_base - 1)),
          inverse_binds: List.duplicate(@identity, mesh_base),
          skeleton: 0
        }
      ],
      instances: [
        %{mesh: 0, node: mesh_base, skin: 0, name: "region:head", matrix: @identity},
        %{mesh: 1, node: mesh_base + 1, skin: 0, name: "region:torso", matrix: @identity},
        %{mesh: 2, node: mesh_base + 2, skin: 0, name: "region:feet", matrix: @identity}
      ]
    }
  end

  defp fitted_tunic do
    %Gltf{
      nodes: [
        node("hips", nil, [1]),
        node("spine", 0, [2]),
        node("chest", 1, []),
        node("tunic_mesh", nil, [], mesh: 0, skin: 0)
      ],
      materials: [material("dye_primary", {1.0, 1.0, 1.0, 1.0})],
      meshes: [
        %{
          name: "tunic_mesh",
          primitives: [
            box_primitive(0.0, 1.15, 0.0, 0.48, 0.6, 0.28,
              joint: 2,
              morph_deltas: [{0.04, 0.0, 0.0}]
            )
          ],
          weights: [0.0],
          target_names: ["chest_bulk"]
        }
      ],
      skins: [
        %{
          name: "tunic_skin",
          joints: [0, 1, 2],
          inverse_binds: [@identity, @identity, @identity],
          skeleton: 0
        }
      ],
      instances: [%{mesh: 0, node: 3, skin: 0, name: "tunic_mesh", matrix: @identity}]
    }
  end

  defp fitted_boots do
    %Gltf{
      nodes: [
        node("leftFoot", nil, []),
        node("rightFoot", nil, []),
        node("boots_mesh", nil, [], mesh: 0, skin: 0)
      ],
      materials: [material("dye_secondary", {1.0, 1.0, 1.0, 1.0})],
      meshes: [
        %{
          name: "boots_mesh",
          primitives: [box_primitive(0.0, 0.14, 0.0, 0.4, 0.28, 0.3, joint: 0)],
          weights: [],
          target_names: []
        }
      ],
      skins: [
        %{
          name: "boots_skin",
          joints: [0, 1],
          inverse_binds: [@identity, @identity],
          skeleton: 0
        }
      ],
      instances: [%{mesh: 0, node: 2, skin: 0, name: "boots_mesh", matrix: @identity}]
    }
  end

  defp rigid_prop(name, sx, sy, sz, mat_name, color) do
    %Gltf{
      nodes: [node(name, nil, [], mesh: 0)],
      materials: [material(mat_name, color)],
      meshes: [
        %{
          name: name,
          primitives: [box_primitive(0.0, sy / 2, 0.0, sx, sy, sz)],
          weights: [],
          target_names: []
        }
      ],
      skins: [],
      instances: [%{mesh: 0, node: 0, skin: nil, name: name, matrix: @identity}]
    }
  end

  defp swing_clip do
    %{
      name: "Swing",
      duration: 1.0,
      channels: [
        %{
          node: 10,
          path: :rotation,
          interpolation: :linear,
          times: {0.0, 1.0},
          values: {Quat.identity(), Quat.axis_angle({1.0, 0.0, 0.0}, :math.pi() / 2)}
        }
      ]
    }
  end

  defp sample_wardrobe do
    Wardrobe.new()
    |> Wardrobe.put_body(:human_a, regions: Wardrobe.standard_regions())
    |> Wardrobe.put_item(:tunic,
      slot: :chest,
      kind: :skinned,
      hides_regions: [:torso],
      asset: :tunic
    )
    |> Wardrobe.put_item(:boots,
      slot: :feet,
      kind: :skinned,
      hides_regions: [:feet],
      asset: :boots
    )
    |> Wardrobe.put_item(:iron_helm,
      slot: :head,
      kind: :socket,
      socket: "head",
      offset: Transform.new(position: {0.0, 0.05, 0.0}),
      asset: :iron_helm
    )
    |> Wardrobe.put_item(:longsword,
      slot: :main_hand,
      kind: :socket,
      socket: "rightHand",
      offset: Transform.new(position: {0.0, 0.04, 0.0}),
      asset: :longsword
    )
  end

  defp asset_loader do
    assets = %{
      tunic: fitted_tunic(),
      boots: fitted_boots(),
      iron_helm: rigid_prop("iron_helm", 0.3, 0.3, 0.3, "dye_trim", {0.8, 0.8, 0.85, 1.0}),
      longsword: rigid_prop("longsword", 0.08, 0.9, 0.08, "steel", {0.85, 0.85, 0.9, 1.0})
    }

    fn key -> {:ok, Map.fetch!(assets, key)} end
  end

  test "equips skinned and socketed gear via Wardrobe, hides covered regions, tints dyes, and poses in lockstep" do
    base = golden_mannequin()
    loader = asset_loader()

    assert {:ok, _report} = Mannequin.validate_base(base, require_regions: true)
    assert {:ok, _} = Mannequin.validate_gear(base, fitted_tunic(), kind: :skinned)
    assert {:ok, _} = Mannequin.validate_gear(base, fitted_boots(), kind: :skinned)

    target = FakeTarget.new(self())
    {:ok, character, init_changes} = Character.upload(target, base, first_id: 10)
    assert length(init_changes) == 3

    wardrobe = sample_wardrobe()

    loadout =
      Loadout.new(:human_a)
      |> Wardrobe.set_color(:primary, {204, 51, 51})
      |> Wardrobe.set_morph("jaw_width", 0.6)
      |> Wardrobe.set_morph("chest_bulk", 0.5)

    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :tunic)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :boots)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :iron_helm)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :longsword)

    {:ok, character, equip_changes} =
      Character.apply_wardrobe(character, target, wardrobe, loadout, loader)

    assert Character.hidden_regions(character) == MapSet.new([:torso, :feet])
    refute character.base_instances[10].hidden
    assert character.base_instances[11].hidden
    assert character.base_instances[12].hidden

    assert Enum.any?(equip_changes, fn
             {:instance, 11, %Instance{hidden: true}} -> true
             _ -> false
           end)

    assert_receive {:upload, :material, _handle, %{base_color: {r, g, b, 1.0}}}
                   when abs(r - 0.8) < 0.02 and abs(g - 0.2) < 0.02 and abs(b - 0.2) < 0.02

    {:ok, same_char, no_changes} =
      Character.apply_wardrobe(character, target, wardrobe, loadout, loader)

    assert no_changes == []
    assert same_char.next_id == character.next_id

    sample = Clip.sample(swing_clip(), 1.0)
    moved_place = Transform.new(position: {2.0, 0.0, -1.0})
    pose_changes = Character.pose(character, sample, moved_place)

    head_pose = Enum.find(pose_changes, &match?({:pose, 10, _}, &1))
    assert {:pose, 10, %Pose{bones: head_bones, weights: [jaw_w, smile_w]}} = head_pose
    assert_in_delta jaw_w, 0.6, 1.0e-5
    assert_in_delta smile_w, 0.0, 1.0e-5
    assert length(head_bones) == 19

    refute Enum.any?(pose_changes, &match?({:pose, 11, _}, &1))
    refute Enum.any?(pose_changes, &match?({:pose, 12, _}, &1))

    tunic_id = character.slots[:chest].instances |> Map.keys() |> hd()

    assert {:pose, ^tunic_id, %Pose{bones: tunic_bones, weights: [0.5]}} =
             Enum.find(pose_changes, &match?({:pose, ^tunic_id, _}, &1))

    assert length(tunic_bones) == 3

    sword_id = character.slots[:main_hand].instances |> Map.keys() |> hd()

    assert {:instance, ^sword_id, %Instance{transform: sword_transform}} =
             Enum.find(pose_changes, &match?({:instance, ^sword_id, _}, &1))

    {sx, sy, sz} = sword_transform.position
    assert_in_delta sx, 2.6, 0.05
    assert sy > 1.0
    assert sz < -1.2

    {character, unequip_changes} = Character.unequip(character, target, :chest)
    refute character.base_instances[11].hidden
    assert {:remove, tunic_id} in unequip_changes
    assert Enum.any?(unequip_changes, &match?({:instance, 11, %Instance{hidden: false}}, &1))

    assert :ok = Character.release(character, target)
    assert_received {:release, _handle}
  end

  test "Dye.bake_dyed_texture dyes masked RGB channels and leaves unmasked pixels untouched" do
    base = %Texture{
      width: 2,
      height: 2,
      pixels: <<200, 200, 200, 255, 200, 200, 200, 255, 200, 200, 200, 255, 100, 120, 140, 255>>
    }

    mask = %Texture{
      width: 2,
      height: 2,
      pixels: <<255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 0, 0, 0, 255>>
    }

    colors = %{primary: {255, 0, 0}, secondary: {0, 255, 0}, trim: {0, 0, 255}}
    assert {:ok, dyed} = Dye.bake_dyed_texture(base, mask, colors)

    assert <<200, 0, 0, 255, 0, 200, 0, 255, 0, 0, 200, 255, 100, 120, 140, 255>> == dyed.pixels
  end

  test "Baker renders an equipped 3D Golden Mannequin into Cauldron2D rasters across facings" do
    base = golden_mannequin()
    wardrobe = sample_wardrobe()
    loader = asset_loader()

    {:ok, loadout} = Wardrobe.equip(wardrobe, Loadout.new(:human_a), :tunic)
    {:ok, loadout} = Wardrobe.equip(wardrobe, loadout, :longsword)
    loadout = Wardrobe.set_color(loadout, :primary, {220, 60, 60})

    {:ok, baked} =
      Baker.bake(base,
        size: {24, 32},
        poses: [:front, :side, :back],
        clip: swing_clip(),
        times: [0.0, 0.5],
        setup: fn character, target ->
          Character.apply_wardrobe(character, target, wardrobe, loadout, loader)
        end
      )

    assert length(baked.frames) == 2
    assert Map.keys(baked.poses) |> Enum.sort() == [:back, :front, :side]
    assert length(baked.poses.front) == 2
    assert Raster.dimensions(hd(baked.poses.front)) == {24, 32}

    front_bytes = Raster.to_rgba_binary(hd(baked.poses.front))
    assert byte_size(front_bytes) == 24 * 32 * 4
    assert front_bytes != :binary.copy(<<0, 0, 0, 255>>, 24 * 32)
  end
end
