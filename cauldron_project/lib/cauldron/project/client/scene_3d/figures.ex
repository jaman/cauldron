if match?({:module, _}, Code.ensure_compiled(Cauldron.Project.Space3D)) and
     match?({:module, _}, Code.ensure_compiled(Cauldron.Project.Figure)) and
     Code.ensure_loaded?(Cauldron3D.Scene.Gltf) do
  defmodule Cauldron.Project.Client.Scene3D.Figures do
    @moduledoc """
    The things of kinds with a model (`Cauldron.Project.Figure`) in a 3D view: each kind's
    model uploaded to a `Cauldron3D.Scene.Target` once, the first time one of its things
    is seen, and each frame every such thing placed where it stands, turned to its heading
    and posed in its animation. The instances of things no longer seen are removed. A kind
    whose model does not load is drawn by its art, and the reason is logged once.

        {changes, figures, others} = Cauldron.Project.Client.Scene3D.Figures.frame(figures, target, view, level, things)

    `others` are the things drawn some other way. Instance ids start at `2_000_000`, with
    `64` for each thing.
    """

    require Logger

    alias Cauldron.Project.{Figure, Space3D}
    alias Cauldron3D.Scene.{Gltf, Pose, Target, Transform}

    @first 2_000_000
    @per_thing 64

    @type t :: %{kinds: %{module() => {:ok, map()} | :none}, ids: MapSet.t()}

    @doc "No kind uploaded and no thing drawn."
    @spec new() :: t()
    def new, do: %{kinds: %{}, ids: MapSet.new()}

    @doc "The changes drawing `things` with a model, the figures kept, and the other things."
    @spec frame(t(), Target.t(), map(), Space3D.level(), [map()]) :: {list(), t(), [map()]}
    def frame(figures, target, view, level, things) do
      {figures, drawn, others} =
        Enum.reduce(things, {figures, [], []}, fn thing, {figures, drawn, others} ->
          case uploaded(figures, target, view.project, thing.kind) do
            {{:ok, model}, figures} -> {figures, [{thing, model} | drawn], others}
            {:none, figures} -> {figures, drawn, [thing | others]}
          end
        end)

      changes = Enum.flat_map(drawn, fn {thing, model} -> placed(thing, model, level) end)
      ids = for {:instance, id, _instance} <- changes, into: MapSet.new(), do: id
      gone = for id <- MapSet.difference(figures.ids, ids), do: {:remove_instance, id}
      {gone ++ changes, %{figures | ids: ids}, Enum.reverse(others)}
    end

    defp uploaded(figures, target, project, kind) do
      case Map.fetch(figures.kinds, kind) do
        {:ok, model} ->
          {model, figures}

        :error ->
          model = upload(target, project, kind)
          {model, %{figures | kinds: Map.put(figures.kinds, kind, model)}}
      end
    end

    defp upload(target, project, kind) do
      with {:ok, figure} <- Figure.of(project, kind) || :none,
           {:ok, placed} <- Gltf.upload(target, figure.document, first_id: 0) do
        {:ok,
         %{
           figure: figure,
           instances:
             for({:instance, index, instance} <- placed.instances, do: {index, instance}),
           skins: Map.new(placed.skins),
           handles: placed.handles
         }}
      else
        :none ->
          :none

        {:error, reason} ->
          Logger.warning(
            "#{inspect(kind)}'s model did not load, so it is drawn by its art: #{inspect(reason)}"
          )

          :none
      end
    end

    defp placed(thing, %{figure: figure, instances: instances, skins: skins}, level) do
      {x, y} = thing.at
      height = Space3D.height(level, thing.at)
      scale = figure.scale

      transform = %Transform{
        position: {x * 1.0, height + figure.lift, y * 1.0},
        rotation: Figure.rotation(thing.heading || 0.0),
        scale: {scale, scale, scale}
      }

      bones = Figure.pose(figure, thing.animation, (thing.since || 0) / 1000, thing.playing)
      first = @first + thing.id * @per_thing

      Enum.flat_map(instances, fn {index, instance} ->
        id = first + index
        [{:instance, id, %{instance | transform: transform}} | posed(id, skins, index, bones)]
      end)
    end

    defp posed(id, skins, index, bones) do
      case Map.fetch(skins, index) do
        {:ok, skin} -> [{:pose, id, %Pose{bones: Map.fetch!(bones, skin)}}]
        :error -> []
      end
    end
  end
end
