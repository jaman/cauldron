defmodule Cauldron3D.Formats.Gltf.Rig do
  @moduledoc """
  A glTF document's nodes as one skeleton (`Cauldron3D.Skeleton`), for posing skinned
  meshes. Nodes are put in an order with every parent before its children; `bone/2`
  gives a node's place in that order, and `names`, `parents` and `rest` are in it too,
  ready for `Cauldron3D.Skeleton.pose/3`, and as a `Sinew.Skeleton` from `skeleton/1`.
  Node scale is not applied at rest. A bone's name is its node's, or `"node_<index>"` for
  a node without one; a name two nodes share has `"#<index>"` added for the later node.

      rig = Cauldron3D.Formats.Gltf.Rig.new(document)
      neck = Cauldron3D.Formats.Gltf.Rig.bone(rig, 12)
      transforms = Cauldron3D.Formats.Gltf.Rig.pose(rig, %{neck => turn}, root)
      bones = Cauldron3D.Formats.Gltf.Rig.bones(rig, transforms, 0, unroot)

  `bones/4` gives the matrices a skin's vertices are moved by, in the order of the skin's
  joints, each 12 numbers row by row (`Cauldron3D.Scene.Pose`).
  """

  alias Cauldron3D.Formats.Gltf
  alias Cauldron3D.{Quat, Skeleton, Vec}

  @type skin_binding :: %{
          joints: [non_neg_integer() | nil],
          inverse_binds: [Skeleton.transform()]
        }

  @type t :: %__MODULE__{
          nodes: tuple(),
          names: [String.t()],
          bones: %{non_neg_integer() => non_neg_integer()},
          parents: tuple(),
          rest: [{Vec.t(), Quat.t()}],
          skins: [%{joints: [non_neg_integer()], inverse_binds: [Skeleton.transform()]}]
        }

  @enforce_keys [:nodes, :names, :bones, :parents, :rest, :skins]
  defstruct [:nodes, :names, :bones, :parents, :rest, :skins]

  @doc "The rig of every node in `document`."
  @spec new(Gltf.t()) :: t()
  def new(%Gltf{nodes: nodes, skins: skins}) do
    tree = List.to_tuple(nodes)

    order =
      nodes
      |> Enum.with_index()
      |> Enum.filter(&is_nil(elem(&1, 0).parent))
      |> Enum.flat_map(&below(tree, elem(&1, 1)))

    bones = order |> Enum.with_index() |> Map.new()

    %__MODULE__{
      nodes: List.to_tuple(order),
      names: names(tree, order),
      bones: bones,
      parents: List.to_tuple(Enum.map(order, &parent_bone(tree, bones, &1))),
      rest: Enum.map(order, &{elem(tree, &1).translation, elem(tree, &1).rotation}),
      skins:
        Enum.map(skins, fn skin ->
          %{
            joints: Enum.map(skin.joints, &Map.fetch!(bones, &1)),
            inverse_binds: Enum.map(skin.inverse_binds, &rows/1)
          }
        end)
    }
  end

  @doc "The bone of node `node`."
  @spec bone(t(), non_neg_integer()) :: non_neg_integer()
  def bone(%__MODULE__{bones: bones}, node), do: Map.fetch!(bones, node)

  @doc "The bone index with `name`, or `:error` when absent."
  @spec bone_by_name(t(), String.t()) :: {:ok, non_neg_integer()} | :error
  def bone_by_name(%__MODULE__{names: names}, name) when is_binary(name) do
    case Enum.find_index(names, &(&1 == name)) do
      nil -> :error
      index -> {:ok, index}
    end
  end

  @doc """
  The posed transform (`Cauldron3D.Skeleton.transform()`) of `bone` (a bone index or name)
  from `transforms` (as `pose/3` or `pose_sample/3` returns them).
  """
  @spec world_transform(t(), tuple(), non_neg_integer() | String.t()) ::
          {:ok, Skeleton.transform()} | :error
  def world_transform(%__MODULE__{}, transforms, bone)
      when is_integer(bone) and bone >= 0 and bone < tuple_size(transforms) do
    {:ok, elem(transforms, bone)}
  end

  def world_transform(%__MODULE__{} = rig, transforms, name) when is_binary(name) do
    with {:ok, bone} <- bone_by_name(rig, name),
         do: world_transform(rig, transforms, bone)
  end

  def world_transform(%__MODULE__{}, _transforms, _bone), do: :error

  @doc """
  Binds skin `skin_index` from another glTF document (`gear_document`) onto `master_rig`
  so that `bound_bones/3` can deform the gear mesh using `master_rig`'s posed transforms.

  Joints are matched by node name, optionally translated first through `:aliases`
  (`%{gear_node_name => master_bone_name}`, such as a VRM humanoid mapping).

  ## Options

    * `:aliases` — map translating gear joint names to `master_rig` bone names. Default `%{}`
    * `:strict` — when `true` (default), returns `{:error, {:unmapped_joints, names}}` if any
      joint cannot be found on `master_rig`; when `false`, unmapped joints receive the identity
      matrix in `bound_bones/3`
  """
  @spec bind_skin(t(), Gltf.t(), non_neg_integer(), keyword()) ::
          {:ok, skin_binding()}
          | {:error, {:unknown_skin, non_neg_integer()} | {:unmapped_joints, [String.t()]}}
  def bind_skin(%__MODULE__{} = master_rig, %Gltf{} = gear_document, skin_index, opts \\ []) do
    aliases = Keyword.get(opts, :aliases, %{})
    strict? = Keyword.get(opts, :strict, true)

    case Enum.at(gear_document.skins, skin_index) do
      nil ->
        {:error, {:unknown_skin, skin_index}}

      skin ->
        master_by_name = master_rig.names |> Enum.with_index() |> Map.new()
        gear_nodes = List.to_tuple(gear_document.nodes)

        {joints, missing} =
          Enum.map_reduce(
            skin.joints,
            [],
            &resolve_joint(&1, &2, gear_nodes, master_by_name, aliases)
          )

        finish_binding(joints, Enum.reverse(missing), skin.inverse_binds, strict?)
    end
  end

  @doc """
  The flattened 3×4 bone matrices for a cross-document `binding` (from `bind_skin/4`),
  evaluated from the master rig's posed `transforms`.
  """
  @spec bound_bones(skin_binding(), tuple(), Skeleton.transform()) :: [[float()]]
  def bound_bones(
        %{joints: joints, inverse_binds: inverse_binds},
        transforms,
        unroot \\ Skeleton.identity()
      ) do
    Enum.zip_with(joints, inverse_binds, fn
      nil, _inverse_bind ->
        flatten(Skeleton.identity())

      bone, inverse_bind ->
        unroot
        |> Skeleton.concat(elem(transforms, bone))
        |> Skeleton.concat(inverse_bind)
        |> flatten()
    end)
  end

  @doc "The rest pose with the bones in `turns` (bone => rotation) given those rotations instead."
  @spec locals(t(), %{non_neg_integer() => Quat.t()}) :: [{Vec.t(), Quat.t()}]
  def locals(%__MODULE__{rest: rest}, turns) do
    rest
    |> Enum.with_index()
    |> Enum.map(fn {{position, rotation}, bone} -> {position, Map.get(turns, bone, rotation)} end)
  end

  @doc "Every bone's transform, the bones in `turns` turned, the whole placed by `root`."
  @spec pose(t(), %{non_neg_integer() => Quat.t()}, Skeleton.transform()) :: tuple()
  def pose(%__MODULE__{} = rig, turns, root \\ Skeleton.identity()),
    do: Skeleton.pose(rig.parents, locals(rig, turns), root)

  @doc """
  Every bone's transform with the translations and rotations of `sample`
  (`Cauldron3D.Formats.Gltf.Clip.sample/3`, keyed by node) in place of the rest pose's, the
  whole placed by `root`. Bones the sample does not move keep their rest pose.
  """
  @spec pose_sample(t(), map(), Skeleton.transform()) :: tuple()
  def pose_sample(%__MODULE__{} = rig, sample, root \\ Skeleton.identity()) do
    locals =
      rig
      |> sample_locals(sample)
      |> Enum.map(fn {position, rotation, _scale} -> {position, rotation} end)

    Skeleton.pose(rig.parents, locals, root)
  end

  @doc """
  Every bone's `{position, rotation, scale}` relative to its parent, with the
  translations, rotations and scales of `sample` (`Cauldron3D.Formats.Gltf.Clip.sample/3`,
  keyed by node) in place of the rest pose's, as `Sinew.step/4` takes them.
  """
  @spec sample_locals(t(), map()) :: [{Vec.t(), Quat.t(), Vec.t()}]
  def sample_locals(%__MODULE__{} = rig, sample) do
    rig.rest
    |> Enum.with_index()
    |> Enum.map(fn {{position, rotation}, bone} ->
      node = elem(rig.nodes, bone)

      {Map.get(sample.translations, node, position), Map.get(sample.rotations, node, rotation),
       Map.get(sample.scales, node, {1.0, 1.0, 1.0})}
    end)
  end

  @doc "The rig's bones at rest as a `Sinew.Skeleton`, named as `names`."
  @spec skeleton(t()) :: Sinew.Skeleton.t()
  def skeleton(%__MODULE__{} = rig), do: Sinew.Skeleton.new!(rig.names, rig.parents, rig.rest)

  @doc """
  The matrices posing skin `skin` from `transforms` (as `pose/3` gives them), each joint's
  transform taken back through `unroot` first, so the result is in the space `root` placed
  the rig in.
  """
  @spec bones(t(), tuple(), non_neg_integer(), Skeleton.transform()) :: [[float()]]
  def bones(%__MODULE__{skins: skins}, transforms, skin, unroot \\ Skeleton.identity()) do
    %{joints: joints, inverse_binds: inverse_binds} = Enum.at(skins, skin)

    Enum.zip_with(joints, inverse_binds, fn bone, inverse_bind ->
      unroot
      |> Skeleton.concat(elem(transforms, bone))
      |> Skeleton.concat(inverse_bind)
      |> flatten()
    end)
  end

  @doc "The transform undoing `transform`, which turns and moves but does not scale."
  @spec invert(Skeleton.transform()) :: Skeleton.transform()
  def invert({{a, b, c, tx}, {d, e, f, ty}, {g, h, i, tz}}) do
    {{a, d, g, -(a * tx + d * ty + g * tz)}, {b, e, h, -(b * tx + e * ty + h * tz)},
     {c, f, i, -(c * tx + f * ty + i * tz)}}
  end

  defp resolve_joint(node_index, missing, gear_nodes, master_by_name, aliases) do
    raw_name = elem(gear_nodes, node_index).name || "node_#{node_index}"
    target_name = Map.get(aliases, raw_name, raw_name)

    case Map.fetch(master_by_name, target_name) do
      {:ok, bone_index} -> {bone_index, missing}
      :error -> {nil, [raw_name | missing]}
    end
  end

  defp finish_binding(_joints, [_ | _] = missing, _inverse_binds, true),
    do: {:error, {:unmapped_joints, Enum.uniq(missing)}}

  defp finish_binding(joints, _missing, inverse_binds, _strict?) do
    {:ok, %{joints: joints, inverse_binds: Enum.map(inverse_binds, &rows/1)}}
  end

  defp names(tree, order) do
    {names, _taken} =
      Enum.map_reduce(order, MapSet.new(), fn node, taken ->
        name = elem(tree, node).name || "node_#{node}"
        name = if MapSet.member?(taken, name), do: "#{name}##{node}", else: name
        {name, MapSet.put(taken, name)}
      end)

    names
  end

  defp below(tree, node), do: [node | Enum.flat_map(elem(tree, node).children, &below(tree, &1))]

  defp parent_bone(tree, bones, node) do
    case elem(tree, node).parent do
      nil -> -1
      parent -> Map.fetch!(bones, parent)
    end
  end

  defp rows(m) do
    {{elem(m, 0), elem(m, 4), elem(m, 8), elem(m, 12)},
     {elem(m, 1), elem(m, 5), elem(m, 9), elem(m, 13)},
     {elem(m, 2), elem(m, 6), elem(m, 10), elem(m, 14)}}
  end

  defp flatten({{a, b, c, d}, {e, f, g, h}, {i, j, k, l}}),
    do: [a, b, c, d, e, f, g, h, i, j, k, l]
end
