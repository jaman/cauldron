defmodule Cauldron3D.Formats.Vrm do
  @moduledoc """
  The VRM 0.x avatar extension of a glTF document (`Cauldron3D.Formats.Gltf`, read from a
  `.vrm` file, which is a `.glb`):

    * `humanoid` — the standard bone names (`"hips"`, `"spine"`, `"leftUpperArm"`, …) to
      their nodes
    * `chains` — the swinging bone chains: each with its start nodes (`:bones`),
      `:stiffness`, `:drag`, `:gravity`, `:gravity_power`, `:hit_radius` and the
      `:colliders` it keeps out of, as `rules/2` turns them into `Sinew` spring rules
    * `colliders` — the spheres those chains keep out of, by node
    * `meta` — the file's `meta` object (title, author, license) as decoded JSON

  VRM 0.x writes collider offsets and gravity directions with the Z axis reversed from
  glTF's; they are read back into glTF's axes. A VRM 0.x avatar faces −Z.

      {:ok, document} = Cauldron3D.Formats.Gltf.read("AvatarSample_D.vrm")
      {:ok, vrm} = Cauldron3D.Formats.Vrm.read(document)
      rig = Cauldron3D.Formats.Gltf.Rig.new(document)
      springs = Cauldron3D.Formats.Vrm.spring_bones(vrm, rig, root)

  A document without the extension is `{:error, :not_vrm}`.
  """

  alias Cauldron3D.Formats.Gltf
  alias Cauldron3D.Formats.Gltf.Rig
  alias Cauldron3D.{Skeleton, Vec}

  @leaf_length 0.07

  @type t :: %__MODULE__{
          humanoid: %{String.t() => non_neg_integer()},
          chains: [map()],
          colliders: [map()],
          meta: map()
        }

  @enforce_keys [:humanoid, :chains, :colliders, :meta]
  defstruct [:humanoid, :chains, :colliders, :meta]

  @doc "The avatar extension of `document`."
  @spec read(Gltf.t()) :: {:ok, t()} | {:error, :not_vrm}
  def read(%Gltf{extensions: %{"VRM" => vrm}}) do
    secondary = Map.get(vrm, "secondaryAnimation", %{})

    {:ok,
     %__MODULE__{
       humanoid:
         for(
           bone <- get_in(vrm, ["humanoid", "humanBones"]) || [],
           is_integer(bone["node"]),
           into: %{},
           do: {bone["bone"], bone["node"]}
         ),
       chains: Enum.map(Map.get(secondary, "boneGroups", []), &chain/1),
       colliders: Enum.map(Map.get(secondary, "colliderGroups", []), &collider/1),
       meta: Map.get(vrm, "meta", %{})
     }}
  end

  def read(%Gltf{}), do: {:error, :not_vrm}

  @doc "The node of standard bone `name`, or `nil` when the avatar has none."
  @spec node(t(), String.t()) :: non_neg_integer() | nil
  def node(%__MODULE__{humanoid: humanoid}, name), do: Map.get(humanoid, name)

  @doc """
  `document` with its unlit materials made lit: not metallic, with `roughness`. VRM files
  mark their toon materials unlit.
  """
  @spec lit(Gltf.t(), float()) :: Gltf.t()
  def lit(%Gltf{materials: materials} = document, roughness \\ 0.85) do
    %{
      document
      | materials:
          Enum.map(materials, fn
            %{unlit: true} = material ->
              %{material | unlit: false, metallic: 0.0, roughness: roughness}

            material ->
              material
          end)
    }
  end

  @doc """
  The avatar's swinging chains as rules in the `"sinew-1"` format (see `Sinew.Rules`) for
  `rig`: one spring rule per chain with its stiffness, drag, gravity and hit radius, its
  colliders' spheres, and for each chain bone without children a tip 7 cm on along the
  line from its parent, as VRM swings them.
  """
  @spec rules(t(), Rig.t()) :: map()
  def rules(%__MODULE__{} = vrm, %Rig{} = rig) do
    skeleton = Rig.skeleton(rig)
    name = &Enum.at(rig.names, Rig.bone(rig, &1))

    chains =
      for chain <- vrm.chains, chain.bones != [] do
        %{
          "kind" => "spring",
          "bones" => Enum.map(chain.bones, name),
          "stiffness" => chain.stiffness,
          "drag" => chain.drag,
          "gravity" => gravity(chain.gravity),
          "gravity_power" => chain.gravity_power / skeleton.size,
          "hit_radius" => chain.hit_radius / skeleton.size,
          "colliders" => chain.colliders
        }
      end

    %{
      "format" => Sinew.Rules.format(),
      "tips" => leaf_tips(vrm.chains, rig, skeleton),
      "colliders" => Enum.map(vrm.colliders, &spheres(&1, rig, skeleton)),
      "rules" => chains
    }
  end

  @doc """
  The avatar's spring bones at rest on `rig` placed by `root`, as a `Sinew` body to step
  with `Sinew.step/4` and `Cauldron3D.Formats.Gltf.Rig.locals/2`.
  """
  @spec spring_bones(t(), Rig.t(), Skeleton.transform()) :: Sinew.t()
  def spring_bones(%__MODULE__{} = vrm, %Rig{} = rig, root) do
    skeleton = Rig.skeleton(rig)
    {:ok, rules} = Sinew.Rules.read(rules(vrm, rig), skeleton)
    Sinew.new(skeleton, rules, root)
  end

  defp leaf_tips(chains, rig, skeleton) do
    for chain <- chains,
        node <- chain.bones,
        start = Rig.bone(rig, node),
        bone <- [start | Sinew.Skeleton.descendants(skeleton, start)],
        Sinew.Skeleton.children(skeleton, bone) == [],
        parent = Sinew.Skeleton.parent(skeleton, bone),
        parent >= 0,
        direction =
          Vec.sub(
            Sinew.Skeleton.rest_origin(skeleton, bone),
            Sinew.Skeleton.rest_origin(skeleton, parent)
          ),
        Vec.length(direction) > 0,
        into: %{} do
      {tip_x, tip_y, tip_z} = Vec.scale(Vec.normalize(direction), @leaf_length / skeleton.size)
      {Sinew.Skeleton.name(skeleton, bone), [tip_x, tip_y, tip_z]}
    end
  end

  defp spheres(%{bone: node, spheres: spheres}, rig, skeleton) do
    bone = Rig.bone(rig, node)
    rest = Sinew.Skeleton.rest_rotation(skeleton, bone)

    %{
      "bone" => Sinew.Skeleton.name(skeleton, bone),
      "spheres" =>
        Enum.map(spheres, fn {offset, radius} ->
          {x, y, z} = Vec.scale(Sinew.Quat.rotate(rest, offset), 1 / skeleton.size)
          %{"offset" => [x, y, z], "radius" => radius / skeleton.size}
        end)
    }
  end

  defp gravity({x, y, z}) when x != 0 or y != 0 or z != 0, do: [x, y, z]
  defp gravity(_none), do: [0.0, -1.0, 0.0]

  defp chain(group) do
    %{
      bones: Map.get(group, "bones", []),
      stiffness: number(group, "stiffiness", 1.0),
      drag: number(group, "dragForce", 0.4),
      gravity: vector(Map.get(group, "gravityDir", %{"x" => 0, "y" => -1, "z" => 0})),
      gravity_power: number(group, "gravityPower", 0.0),
      hit_radius: number(group, "hitRadius", 0.02),
      colliders: Map.get(group, "colliderGroups", [])
    }
  end

  defp collider(group) do
    %{
      bone: group["node"],
      spheres:
        for(
          sphere <- Map.get(group, "colliders", []),
          do: {vector(sphere["offset"]), number(sphere, "radius", 0.0)}
        )
    }
  end

  defp vector(%{"x" => x, "y" => y, "z" => z}), do: {x / 1, y / 1, -z / 1}
  defp vector(_missing), do: {0.0, 0.0, 0.0}

  defp number(map, key, default), do: Map.get(map, key, default) / 1
end
