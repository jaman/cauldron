defmodule Cauldron3D.Formats.Physics do
  @moduledoc """
  The bone physics a glTF document carries, run by `Sinew`: the rules of its
  `SINEW_physics` extension, or else the spring chains of a VRM 0.x avatar
  (`Cauldron3D.Formats.Vrm`).

  The `SINEW_physics` extension is a `"sinew-1"` rules map (see `Sinew.Rules`) that names
  bones by their nodes' names (as `Cauldron3D.Formats.Gltf.Rig` names them), with one key
  more, `"live_clips"`: for each clip that has the physics already played into it, the
  name of the same clip without it. A game that runs the physics itself plays the clip
  without it, from `live_clip/2`.

      {:ok, document} = Cauldron3D.Formats.Gltf.read("bush.glb")
      rig = Cauldron3D.Formats.Gltf.Rig.new(document)
      {:ok, body} = Cauldron3D.Formats.Physics.body(document, rig, root)
      walk = Cauldron3D.Formats.Physics.live_clip(document, "Walk")

  Step the body each frame with `Sinew.step/4`, or with
  `Cauldron3D.Scene.Gltf.Animator.poses/5`.
  """

  alias Cauldron3D.Formats.{Gltf, Vrm}
  alias Cauldron3D.Formats.Gltf.Rig

  @extension "SINEW_physics"

  @doc "The name of the glTF extension that carries the rules."
  @spec extension() :: String.t()
  def extension, do: @extension

  @doc """
  The rules `document` carries for `rig`: its `SINEW_physics` extension's, else its VRM
  avatar's spring chains. `:none` when it carries neither; `{:error, problems}` when its
  rules do not fit the rig.
  """
  @spec rules(Gltf.t(), Rig.t()) :: {:ok, Sinew.Rules.t()} | :none | {:error, [String.t()]}
  def rules(%Gltf{extensions: %{@extension => rules}}, %Rig{} = rig) when is_map(rules),
    do: Sinew.Rules.read(Map.delete(rules, "live_clips"), Rig.skeleton(rig))

  def rules(%Gltf{} = document, %Rig{} = rig) do
    case Vrm.read(document) do
      {:ok, %Vrm{chains: [_ | _]} = vrm} ->
        Sinew.Rules.read(Vrm.rules(vrm, rig), Rig.skeleton(rig))

      _none ->
        :none
    end
  end

  @doc "A `Sinew` body with the rules `document` carries (`rules/2`), at rest where `root` places `rig`."
  @spec body(Gltf.t(), Rig.t(), Cauldron3D.Skeleton.transform()) ::
          {:ok, Sinew.t()} | :none | {:error, [String.t()]}
  def body(%Gltf{} = document, %Rig{} = rig, root) do
    with {:ok, rules} <- rules(document, rig),
         do: {:ok, Sinew.new(Rig.skeleton(rig), rules, root)}
  end

  @doc "The clip to play with the physics run live in place of clip `name`: its clip without the physics played in, or `name` itself."
  @spec live_clip(Gltf.t(), String.t()) :: String.t()
  def live_clip(%Gltf{extensions: %{@extension => %{"live_clips" => %{} = clips}}}, name),
    do: Map.get(clips, name, name)

  def live_clip(%Gltf{}, name), do: name
end
