if Code.ensure_loaded?(Cauldron3D.Formats.Gltf.Rig) do
  defmodule Cauldron3D.Scene.Gltf.Animator do
    @moduledoc """
    Plays a glTF document's clips on the instances `Cauldron3D.Scene.Gltf.upload/3` placed.

        {:ok, document} = Cauldron3D.Formats.Gltf.read("hero.glb")
        {:ok, placed} = Cauldron3D.Scene.Gltf.upload(target, document)
        animator = Cauldron3D.Scene.Gltf.Animator.new(document, placed)
        walk = Enum.find(document.animations, &(&1.name == "Walk"))

        sample = Cauldron3D.Formats.Gltf.Clip.sample(walk, seconds, loop: true)
        Cauldron3D.Scene.Target.submit(target, Cauldron3D.Scene.Gltf.Animator.poses(animator, sample))

    `poses/2` gives one `{:pose, id, %Cauldron3D.Scene.Pose{}}` for each skinned instance and each
    instance with morph targets: the skin's bone matrices for the sample, and the morph
    weights the sample sets for the instance's node (the mesh's own weights where it sets
    none). Mix clips with `Cauldron3D.Formats.Gltf.Clip.blend/3` before posing.

    `poses/5` runs the document's bone physics as well: a `Sinew` body
    (`Cauldron3D.Formats.Physics.body/3`) moved on each frame, with `root` where the
    instance stands in the world, so its swinging and jiggling bones answer the
    instance's own moves.

        {:ok, body} = Cauldron3D.Formats.Physics.body(document, animator.rig, root)
        live = Cauldron3D.Formats.Physics.live_clip(document, "Walk")
        walk = Enum.find(document.animations, &(&1.name == live))

        {poses, body} = Cauldron3D.Scene.Gltf.Animator.poses(animator, sample, body, root, dt)

    Nodes without a skin that a clip translates, turns or scales are not moved.
    """

    alias Cauldron3D.Formats.Gltf
    alias Cauldron3D.Formats.Gltf.{Clip, Rig}
    alias Cauldron3D.Scene.Pose
    alias Cauldron3D.Skeleton

    @type t :: %__MODULE__{
            rig: Rig.t(),
            skins: %{pos_integer() => non_neg_integer()},
            morphs: %{pos_integer() => {non_neg_integer(), [float()]}}
          }

    @enforce_keys [:rig, :skins, :morphs]
    defstruct [:rig, :skins, :morphs]

    @doc "An animator for `document`, whose instances were placed as `placed` (`Cauldron3D.Scene.Gltf.upload/3`'s result)."
    @spec new(Gltf.t(), map()) :: t()
    def new(document, %{skins: skins, morphs: morphs}) do
      %__MODULE__{
        rig: Rig.new(document),
        skins: Map.new(skins),
        morphs: Map.new(morphs, fn {id, node, weights} -> {id, {node, weights}} end)
      }
    end

    @doc "The poses for `sample` (`Cauldron3D.Formats.Gltf.Clip.sample/3`); the rest pose for none."
    @spec poses(t(), Clip.sample()) :: [{:pose, pos_integer(), Pose.t()}]
    def poses(%__MODULE__{} = animator, sample \\ Clip.empty()) do
      posed(animator, sample, Rig.pose_sample(animator.rig, sample), Skeleton.identity())
    end

    @doc """
    The poses for `sample` with `body`'s rules run `dt` seconds on, the instance standing
    where `root` places it (a transform that turns and moves without scaling), and the
    body as it then is. The bone matrices are in the instance's own space, as `poses/2`
    gives them.
    """
    @spec poses(t(), Clip.sample(), Sinew.t(), Skeleton.transform(), number()) ::
            {[{:pose, pos_integer(), Pose.t()}], Sinew.t()}
    def poses(%__MODULE__{} = animator, sample, %Sinew{} = body, root, dt) do
      {pose, body} = Sinew.step(body, Rig.sample_locals(animator.rig, sample), root, dt)
      {posed(animator, sample, pose.transforms, Rig.invert(root)), body}
    end

    defp posed(animator, sample, transforms, unroot) do
      animator.skins
      |> Map.keys()
      |> Enum.concat(Map.keys(animator.morphs))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(fn id ->
        {:pose, id,
         %Pose{
           bones: bones(animator, transforms, id, unroot),
           weights: weights(animator, sample, id)
         }}
      end)
    end

    defp bones(animator, transforms, id, unroot) do
      case Map.fetch(animator.skins, id) do
        {:ok, skin} -> Rig.bones(animator.rig, transforms, skin, unroot)
        :error -> []
      end
    end

    defp weights(animator, sample, id) do
      case Map.fetch(animator.morphs, id) do
        {:ok, {node, defaults}} -> sampled(Map.get(sample.weights, node), defaults)
        :error -> []
      end
    end

    defp sampled(nil, defaults), do: defaults

    defp sampled(weights, defaults),
      do:
        weights |> Kernel.++(Enum.drop(defaults, length(weights))) |> Enum.take(length(defaults))
  end
end
