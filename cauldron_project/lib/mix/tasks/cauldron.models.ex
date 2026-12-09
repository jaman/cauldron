defmodule Mix.Tasks.Cauldron.Models do
  @shortdoc "Copy a project's models out of an imachine library into priv/models"

  @moduledoc """
  Copies the models a project's kinds and 3D levels name from an imachine library into
  the project's `priv/models/`.

      mix cauldron.models
      mix cauldron.models --library /path/to/renders

  `priv/models.json` names the library folder and, for each model file, the library item
  it is copied from; each item's `motion.glb` is copied, or its `model.glb` when it has
  no motion:

      {
        "library": "~/.local/share/imachine/projects/<project>/renders",
        "models": {"keeper_walk": "<item>", "keeper_stand": "<item>"}
      }

  makes `priv/models/keeper_walk.glb` and `priv/models/keeper_stand.glb`. `--library`
  names another folder.
  """

  use Mix.Task

  @impl Mix.Task
  def run(argv) do
    {opts, _rest, _invalid} = OptionParser.parse(argv, strict: [library: :string])
    priv = Path.join(File.cwd!(), "priv")
    manifest = priv |> Path.join("models.json") |> File.read!() |> JSON.decode!()
    library = Path.expand(Keyword.get(opts, :library, manifest["library"]))
    folder = Path.join(priv, "models")
    File.mkdir_p!(folder)

    Enum.each(manifest["models"], fn {name, item} ->
      copy(Path.join(library, item), Path.join(folder, "#{name}.glb"))
    end)
  end

  defp copy(item, target) do
    source =
      Enum.find([Path.join(item, "motion.glb"), Path.join(item, "model.glb")], &File.exists?/1)

    case source && File.cp(source, target) do
      :ok -> Mix.shell().info(target)
      nil -> Mix.raise("#{item} holds no motion.glb or model.glb")
      {:error, reason} -> Mix.raise("cannot copy #{source}: #{:file.format_error(reason)}")
    end
  end
end
