defmodule Cauldron3D.Formats.MannequinTest do
  use ExUnit.Case, async: true

  alias Cauldron3D.Formats.{Gltf, Mannequin}
  alias Cauldron3D.Formats.Gltf.Rig
  alias Cauldron3D.{Quat, Skeleton}

  @identity {1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0}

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

  defp dummy_mesh(name) do
    %{name: name, primitives: [%{targets: []}], weights: [], target_names: []}
  end

  defp base_mannequin do
    bones = Mannequin.required_bones()

    bone_nodes =
      bones
      |> Enum.with_index()
      |> Enum.map(fn {name, idx} ->
        parent = if idx == 0, do: nil, else: 0
        children = if idx == 0, do: Enum.to_list(1..(length(bones) - 1)), else: []
        y = if name == "rightHand", do: 1.0, else: 0.0
        node(name, parent, children, translation: {0.0, y, 0.0})
      end)

    mesh_base = length(bone_nodes)

    mesh_nodes = [
      node("region:torso", nil, [], mesh: 0, skin: 0),
      node("region:feet", nil, [], mesh: 1, skin: 0)
    ]

    %Gltf{
      nodes: bone_nodes ++ mesh_nodes,
      meshes: [dummy_mesh("region:torso"), dummy_mesh("region:feet")],
      skins: [
        %{
          name: "base_skin",
          joints: Enum.to_list(0..(length(bones) - 1)),
          inverse_binds: List.duplicate(@identity, length(bones)),
          skeleton: 0
        }
      ],
      instances: [
        %{mesh: 0, node: mesh_base, skin: 0, name: "region:torso", matrix: @identity},
        %{mesh: 1, node: mesh_base + 1, skin: 0, name: "region:feet", matrix: @identity}
      ]
    }
  end

  test "validates a Golden Mannequin base and detects regions and bone map" do
    base = base_mannequin()
    assert {:ok, report} = Mannequin.validate_base(base, require_regions: true)
    assert report.regions == %{torso: [0], feet: [1]}
    assert report.bones["rightHand"] == "rightHand"
    assert report.max_morphs == 0
  end

  test "rejects missing bones and non-unit rest scale" do
    bad = %Gltf{
      nodes: [node("hips", nil, [], scale: {2.0, 2.0, 2.0})],
      meshes: [],
      skins: [],
      instances: []
    }

    assert {:error, issues} = Mannequin.validate_base(bad, require_regions: true)
    assert Enum.any?(issues, &match?({:missing_bones, _}, &1))
    assert :missing_regions in issues
    assert Enum.any?(issues, &match?({:non_unit_scale, [{"hips", {2.0, 2.0, 2.0}}]}, &1))
  end

  test "binds skinned gear onto a master rig and evaluates bound bone matrices" do
    base = base_mannequin()
    master_rig = Rig.new(base)

    gear = %Gltf{
      nodes: [
        node("hips", nil, [1]),
        node("spine", 0, []),
        node("tunic_mesh", nil, [], mesh: 0, skin: 0)
      ],
      meshes: [dummy_mesh("tunic_mesh")],
      skins: [
        %{
          name: "tunic_skin",
          joints: [0, 1],
          inverse_binds: [@identity, @identity],
          skeleton: 0
        }
      ],
      instances: [%{mesh: 0, node: 2, skin: 0, name: "tunic_mesh", matrix: @identity}]
    }

    assert {:ok, %{kind: :skinned, skins: 1}} =
             Mannequin.validate_gear(base, gear, kind: :skinned)

    assert {:ok, binding} = Rig.bind_skin(master_rig, gear, 0)

    {:ok, spine_bone} = Rig.bone_by_name(master_rig, "spine")
    turn = Quat.axis_angle({0.0, 1.0, 0.0}, :math.pi() / 2)
    transforms = Rig.pose(master_rig, %{spine_bone => turn})

    [hips_mat, spine_mat] = Rig.bound_bones(binding, transforms)
    assert length(hips_mat) == 12
    assert length(spine_mat) == 12
    assert_in_delta Enum.at(spine_mat, 0), 0.0, 1.0e-5
    assert_in_delta Enum.at(spine_mat, 2), 1.0, 1.0e-5

    assert {:ok, right_hand} = Rig.world_transform(master_rig, transforms, "rightHand")
    assert Skeleton.origin(right_hand) == {0.0, 1.0, 0.0}
  end

  test "validates rigid socket gear and catches unmapped skinned joints" do
    base = base_mannequin()

    sword = %Gltf{
      nodes: [node("sword", nil, [], mesh: 0)],
      meshes: [dummy_mesh("sword")],
      skins: [],
      instances: [%{mesh: 0, node: 0, skin: nil, name: "sword", matrix: @identity}]
    }

    assert {:ok, %{kind: :socket, bone: "rightHand"}} =
             Mannequin.validate_gear(base, sword, kind: :socket, socket: "rightHand")

    assert {:error, [{:unknown_socket, "tail"}]} =
             Mannequin.validate_gear(base, sword, kind: :socket, socket: "tail")

    bad_gear = %Gltf{
      nodes: [node("weird_bone", nil, [])],
      meshes: [dummy_mesh("bad")],
      skins: [%{name: "bad", joints: [0], inverse_binds: [@identity], skeleton: 0}],
      instances: []
    }

    assert {:error, [{:skin_binding, 0, {:unmapped_joints, ["weird_bone"]}}]} =
             Mannequin.validate_gear(base, bad_gear, kind: :skinned)
  end
end
