if Code.ensure_loaded?(Cauldron3D.Formats.Gltf) and Code.ensure_loaded?(Cauldron3D.Skeleton) do
  defmodule Cauldron.Project.Figure do
    @moduledoc """
    A kind's model (`Cauldron.Kind`'s `model`) read for a 3D view and kept: its glTF
    document, its rig, its clips by animation name, how many skins it has, and the scale and
    lift that stand it with its feet on the ground at its `height:`, or at its `scale:`.

        {:ok, figure} = Cauldron.Project.Figure.of(Emberwick, Emberwick.Keeper)
        Cauldron.Project.Figure.pose(figure, :walk, 0.4, true)
        Cauldron.Project.Figure.rotation(0.0)

    `of/2` is `{:error, {:missing, path}}` for a model or clip file that is not there, and
    `{:error, {:no_clip, animation, name}}` for a clip naming an animation the model lacks.
    """

    alias Cauldron3D.Formats.Gltf
    alias Cauldron3D.Formats.Gltf.{Clip, Rig}
    alias Cauldron3D.Skeleton

    @type t :: %__MODULE__{
            file: Path.t(),
            document: Gltf.t(),
            rig: Rig.t(),
            clips: %{atom() => map()},
            first: atom() | nil,
            skins: non_neg_integer(),
            scale: float(),
            lift: float()
          }

    @enforce_keys [:file, :document, :rig, :clips, :first, :skins, :scale, :lift]
    defstruct [:file, :document, :rig, :clips, :first, :skins, :scale, :lift]

    @model_files ~w(.glb .gltf .vrm)

    @doc "The figure of `kind` in `project`, read once and kept; `nil` for a kind with no model."
    @spec of(module(), module()) :: {:ok, t()} | {:error, term()} | nil
    def of(project, kind) do
      case kind.__cauldron__(:kind).model do
        nil -> nil
        model -> kept({__MODULE__, kind, model}, fn -> read(project, model) end)
      end
    end

    @doc "Drops every kept figure, so each is read again on its next use."
    @spec forget() :: :ok
    def forget do
      for {{__MODULE__, _kind, _model} = key, _figure} <- :persistent_term.get(),
          do: :persistent_term.erase(key)

      :ok
    end

    @doc """
    The bone matrices of each of the figure's skins `seconds` into the clip of
    `animation` (or the first clip, when the kind names none for it), looping while
    `playing` and holding the clip's end otherwise; the rest pose for a figure with no
    clips.
    """
    @spec pose(t(), atom() | nil, number(), boolean()) :: %{non_neg_integer() => [[float()]]}
    def pose(%__MODULE__{} = figure, animation, seconds, playing) do
      sample =
        case Map.get(figure.clips, animation) || Map.get(figure.clips, figure.first) do
          nil -> Clip.empty()
          clip -> Clip.sample(clip, seconds, loop: playing)
        end

      transforms = Rig.pose_sample(figure.rig, sample, Skeleton.identity())
      Map.new(0..(figure.skins - 1)//1, &{&1, Rig.bones(figure.rig, transforms, &1)})
    end

    @doc "The rotation turning a figure, which faces +Z, to `heading` (radians, `0` along +X)."
    @spec rotation(number()) :: {float(), float(), float(), float()}
    def rotation(heading) do
      angle = :math.atan2(:math.cos(heading), :math.sin(heading))
      {0.0, :math.sin(angle / 2), 0.0, :math.cos(angle / 2)}
    end

    defp kept(key, read) do
      case :persistent_term.get(key, nil) do
        nil ->
          with {:ok, figure} <- read.() do
            :persistent_term.put(key, figure)
            {:ok, figure}
          end

        figure ->
          {:ok, figure}
      end
    end

    defp read(project, model) do
      path = priv_path(project, model.file)

      with {:ok, document} <- document(path),
           {:ok, clips} <- clips(project, model.clips, document) do
        {low, high} = reach(document)
        scale = scale(model, high - low)

        {:ok,
         %__MODULE__{
           file: path,
           document: document,
           rig: Rig.new(document),
           clips: clips,
           first: model.clips |> Map.keys() |> Enum.sort() |> List.first(),
           skins: length(document.skins),
           scale: scale,
           lift: -low * scale
         }}
      end
    end

    defp document(path) do
      if File.exists?(path), do: Gltf.read(path), else: {:error, {:missing, path}}
    end

    defp clips(project, named, document) do
      Enum.reduce_while(named, {:ok, %{}}, fn {animation, source}, {:ok, clips} ->
        case clip(project, animation, source, document) do
          {:ok, clip} -> {:cont, {:ok, Map.put(clips, animation, clip)}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end

    defp clip(project, animation, source, document) do
      if Path.extname(source) in @model_files,
        do: clip_file(priv_path(project, source), document),
        else: own_clip(animation, source, document)
    end

    defp clip_file(path, document) do
      case document(path) do
        {:ok, %Gltf{animations: [clip | _others]} = from} ->
          {:ok, Clip.onto(clip, from, document)}

        {:ok, %Gltf{animations: []}} ->
          {:error, {:no_clip, path}}

        {:error, reason} ->
          {:error, reason}
      end
    end

    defp own_clip(animation, name, document) do
      case Enum.find(document.animations, &(&1.name == name)) do
        nil -> {:error, {:no_clip, animation, name}}
        clip -> {:ok, clip}
      end
    end

    defp scale(%{height: height}, tall) when is_number(height) and tall > 0, do: height / tall
    defp scale(%{scale: scale}, _tall), do: scale * 1.0

    defp reach(document) do
      document.meshes
      |> Enum.flat_map(& &1.primitives)
      |> Enum.flat_map(fn primitive ->
        for <<_x::little-float-32, y::little-float-32,
              _z::little-float-32 <- primitive.positions>>,
            do: y
      end)
      |> Enum.min_max(fn -> {0.0, 0.0} end)
    end

    defp priv_path(project, "priv/" <> under),
      do: Path.join(:code.priv_dir(project.__cauldron__(:project).app), under)

    defp priv_path(_project, path), do: path
  end
end
