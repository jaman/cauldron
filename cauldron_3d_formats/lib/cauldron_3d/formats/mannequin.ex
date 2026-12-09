defmodule Cauldron3D.Formats.Mannequin do
  @moduledoc """
  Golden Mannequin and modular gear inspection and validation for glTF 2.0 / VRM 0.x
  character documents (`Cauldron3D.Formats.Gltf`).

  Implements the contract specified in `WARDROBE.md`:

    * Canonical VRM humanoid bone lookup (`bone_map/1`) — works whether the document
      carries a VRM 0.x extension or names its glTF bone nodes directly (`"hips"`,
      `"spine"`, `"rightHand"`, …)
    * Body-region detection (`regions/1`) — maps `"region:<name>"` node or mesh names to
      their placed instance indices so `Cauldron3D.Scene.Character` can hide covered skin
    * Asset QA validation (`validate_base/2`, `validate_gear/3`) — verifies bone
      completeness, GPU skin/morph budgets (≤ 255 joints, ≤ 64 morph targets), rest-pose
      unit scale, and cross-document skin/socket compatibility before assets enter a game
      or batch pipeline
  """

  alias Cauldron3D.Formats.{Gltf, Vrm}
  alias Cauldron3D.Formats.Gltf.Rig

  @max_joints 255
  @max_morphs 64
  @scale_epsilon 1.0e-3

  @required_bones [
    "hips",
    "spine",
    "chest",
    "neck",
    "head",
    "leftShoulder",
    "leftUpperArm",
    "leftLowerArm",
    "leftHand",
    "rightShoulder",
    "rightUpperArm",
    "rightLowerArm",
    "rightHand",
    "leftUpperLeg",
    "leftLowerLeg",
    "leftFoot",
    "rightUpperLeg",
    "rightLowerLeg",
    "rightFoot"
  ]

  @region_names %{
    "head" => :head,
    "neck" => :neck,
    "torso" => :torso,
    "upper_arms" => :upper_arms,
    "forearms" => :forearms,
    "hands" => :hands,
    "pelvis" => :pelvis,
    "thighs" => :thighs,
    "calves" => :calves,
    "feet" => :feet
  }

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

  @type region ::
          :head
          | :neck
          | :torso
          | :upper_arms
          | :forearms
          | :hands
          | :pelvis
          | :thighs
          | :calves
          | :feet

  @type report :: %{
          bones: %{String.t() => String.t()},
          regions: %{optional(region()) => [non_neg_integer()]},
          joint_counts: [non_neg_integer()],
          max_morphs: non_neg_integer()
        }

  @doc "The canonical core humanoid bone names required on a Golden Mannequin."
  @spec required_bones() :: [String.t()]
  def required_bones, do: @required_bones

  @doc "The standard hideable base body region atoms."
  @spec standard_regions() :: [region()]
  def standard_regions, do: @standard_regions

  @doc """
  Maps canonical humanoid bone names (e.g. `"rightHand"`, `"head"`) and socket node names
  (e.g. `"socket:main_hand"`) to the document's raw rig bone names.
  """
  @spec bone_map(Gltf.t()) :: %{String.t() => String.t()}
  def bone_map(%Gltf{} = document) do
    rig = Rig.new(document)
    direct = Map.new(rig.names, &{&1, &1})

    case Vrm.read(document) do
      {:ok, %Vrm{humanoid: humanoid}} ->
        vrm_aliases =
          Map.new(humanoid, fn {canonical, node_index} ->
            bone_index = Rig.bone(rig, node_index)
            {canonical, Enum.at(rig.names, bone_index)}
          end)

        Map.merge(direct, vrm_aliases)

      {:error, :not_vrm} ->
        direct
    end
  end

  @doc """
  Builds a joint-name alias map translating `gear_document`'s raw joint names to
  `base_document`'s raw bone names via their canonical humanoid mappings.
  """
  @spec joint_aliases(Gltf.t(), Gltf.t()) :: %{String.t() => String.t()}
  def joint_aliases(%Gltf{} = base_document, %Gltf{} = gear_document) do
    base_map = bone_map(base_document)
    gear_map = bone_map(gear_document)

    for {canonical, gear_raw} <- gear_map,
        {:ok, base_raw} <- [Map.fetch(base_map, canonical)],
        into: %{} do
      {gear_raw, base_raw}
    end
  end

  @doc """
  Detects base body regions from `"region:<name>"` node or mesh names, returning
  `%{region_atom => [placed_instance_index]}`.
  """
  @spec regions(Gltf.t()) :: %{optional(region()) => [non_neg_integer()]}
  def regions(%Gltf{instances: instances, meshes: meshes}) do
    instances
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {placed, index}, acc ->
      mesh_name =
        case Enum.at(meshes, placed.mesh) do
          %{name: name} -> name
          _missing -> nil
        end

      case parse_region(placed.name) || parse_region(mesh_name) do
        nil -> acc
        region -> Map.update(acc, region, [index], &(&1 ++ [index]))
      end
    end)
  end

  @doc """
  Validates a base Golden Mannequin glTF document.

  ## Options

    * `:required_bones` — bone names that must be present (default `required_bones/0`)
    * `:require_regions` — when `true`, fails if no `"region:<name>"` meshes are present
      (default `false`)
    * `:check_unit_scale` — when `true` (default), fails if any node carries non-unit rest scale
  """
  @spec validate_base(Gltf.t(), keyword()) :: {:ok, report()} | {:error, [term()]}
  def validate_base(%Gltf{} = document, opts \\ []) do
    required = Keyword.get(opts, :required_bones, @required_bones)
    require_regions? = Keyword.get(opts, :require_regions, false)
    check_scale? = Keyword.get(opts, :check_unit_scale, true)

    bones = bone_map(document)
    detected_regions = regions(document)
    joint_counts = Enum.map(document.skins, &length(&1.joints))
    max_morphs = max_morph_targets(document)

    issues =
      []
      |> check_missing_bones(bones, required)
      |> check_joint_limits(joint_counts)
      |> check_morph_limits(max_morphs)
      |> check_regions(detected_regions, require_regions?)
      |> check_rest_scales(document.nodes, check_scale?)

    case issues do
      [] ->
        {:ok,
         %{
           bones: bones,
           regions: detected_regions,
           joint_counts: joint_counts,
           max_morphs: max_morphs
         }}

      list ->
        {:error, Enum.reverse(list)}
    end
  end

  @doc """
  Validates a gear glTF document against `base_document`.

  ## Options

    * `:kind` — `:skinned` (default) or `:socket`
    * `:socket` — required target bone or socket name when `kind: :socket`
  """
  @spec validate_gear(Gltf.t(), Gltf.t(), keyword()) :: {:ok, map()} | {:error, [term()]}
  def validate_gear(%Gltf{} = base_document, %Gltf{} = gear_document, opts \\ []) do
    kind = Keyword.get(opts, :kind, :skinned)
    validate_gear_by_kind(kind, base_document, gear_document, opts)
  end

  defp validate_gear_by_kind(:skinned, base_document, gear_document, _opts) do
    master_rig = Rig.new(base_document)
    aliases = joint_aliases(base_document, gear_document)
    joint_counts = Enum.map(gear_document.skins, &length(&1.joints))
    max_morphs = max_morph_targets(gear_document)

    issues =
      []
      |> check_has_skins(gear_document.skins)
      |> check_joint_limits(joint_counts)
      |> check_morph_limits(max_morphs)
      |> check_skin_bindings(master_rig, gear_document, aliases)

    case issues do
      [] -> {:ok, %{kind: :skinned, skins: length(gear_document.skins), max_morphs: max_morphs}}
      list -> {:error, Enum.reverse(list)}
    end
  end

  defp validate_gear_by_kind(:socket, base_document, gear_document, opts) do
    socket = Keyword.get(opts, :socket)
    base_bones = bone_map(base_document)

    issues =
      []
      |> check_has_meshes(gear_document.instances)
      |> check_socket_bone(base_bones, socket)

    case issues do
      [] -> {:ok, %{kind: :socket, socket: socket, bone: Map.fetch!(base_bones, socket)}}
      list -> {:error, Enum.reverse(list)}
    end
  end

  defp validate_gear_by_kind(other, _base, _gear, _opts),
    do: {:error, [{:invalid_gear_kind, other}]}

  defp parse_region("region:" <> rest), do: Map.get(@region_names, rest)
  defp parse_region(_other), do: nil

  defp max_morph_targets(%Gltf{meshes: meshes}) do
    meshes
    |> Enum.flat_map(& &1.primitives)
    |> Enum.map(&length(&1.targets))
    |> Enum.max(fn -> 0 end)
  end

  defp check_missing_bones(issues, bones, required) do
    case Enum.reject(required, &Map.has_key?(bones, &1)) do
      [] -> issues
      missing -> [{:missing_bones, missing} | issues]
    end
  end

  defp check_joint_limits(issues, joint_counts) do
    case Enum.find(joint_counts, &(&1 > @max_joints)) do
      nil -> issues
      count -> [{:too_many_joints, count, @max_joints} | issues]
    end
  end

  defp check_morph_limits(issues, count) when count > @max_morphs,
    do: [{:too_many_morphs, count, @max_morphs} | issues]

  defp check_morph_limits(issues, _count), do: issues

  defp check_regions(issues, regions, true) when map_size(regions) == 0,
    do: [:missing_regions | issues]

  defp check_regions(issues, _regions, _require?), do: issues

  defp check_rest_scales(issues, _nodes, false), do: issues

  defp check_rest_scales(issues, nodes, true) do
    bad =
      nodes
      |> Enum.with_index()
      |> Enum.reject(fn {node, _idx} -> unit_scale?(node.scale) end)
      |> Enum.map(fn {node, idx} -> {node.name || "node_#{idx}", node.scale} end)

    case bad do
      [] -> issues
      list -> [{:non_unit_scale, list} | issues]
    end
  end

  defp unit_scale?({sx, sy, sz}) do
    abs(sx - 1.0) <= @scale_epsilon and abs(sy - 1.0) <= @scale_epsilon and
      abs(sz - 1.0) <= @scale_epsilon
  end

  defp check_has_skins(issues, []), do: [:missing_skin | issues]
  defp check_has_skins(issues, _skins), do: issues

  defp check_skin_bindings(issues, master_rig, gear_document, aliases) do
    gear_document.skins
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {_skin, index}, acc ->
      case Rig.bind_skin(master_rig, gear_document, index, aliases: aliases) do
        {:ok, _binding} -> acc
        {:error, reason} -> [{:skin_binding, index, reason} | acc]
      end
    end)
  end

  defp check_has_meshes(issues, []), do: [:missing_mesh | issues]
  defp check_has_meshes(issues, _instances), do: issues

  defp check_socket_bone(issues, _bones, nil), do: [:missing_socket_name | issues]

  defp check_socket_bone(issues, bones, socket) do
    if Map.has_key?(bones, socket), do: issues, else: [{:unknown_socket, socket} | issues]
  end
end
