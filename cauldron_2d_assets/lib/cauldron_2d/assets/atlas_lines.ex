defmodule Cauldron2D.Assets.AtlasLines do
  @moduledoc """
  Arts written into an art directory's `atlas.txt`, the file `Cauldron2D.Atlas.Manifest`
  reads: one line per art, replacing the art's line when the file has one and adding it at
  the end otherwise. Every other line stays as it was.

      Cauldron2D.Assets.AtlasLines.put("priv/art", [
        Cauldron2D.Assets.AtlasLines.posed(:walk, 8, front: :walk_front, side: :walk_side)
      ])
  """

  @file_name "atlas.txt"

  @doc "Write `lines`, each `{art, text}`, into `dir`'s `atlas.txt`."
  @spec put(Path.t(), [{atom(), String.t()}]) :: :ok
  def put(dir, lines) do
    path = Path.join(dir, @file_name)
    existing = existing(path)
    present = MapSet.new(existing, &art_of/1)
    added = for {art, text} <- lines, not MapSet.member?(present, art), do: text

    File.write!(path, Enum.map_join(replace(existing, lines) ++ added, "", &(&1 <> "\n")))
  end

  @doc """
  The line of an art that is only poses: its frame rate and each pose's art, in the
  fields `atlas.txt` gives them.
  """
  @spec posed(atom(), pos_integer(), keyword(atom())) :: {atom(), String.t()}
  def posed(art, fps, poses) do
    named = Enum.map_join(poses, " ", fn {pose, picture} -> "#{pose}=#{picture}" end)
    {art, Enum.join([art, "", "", fps, "", "", "", named], "\t")}
  end

  defp existing(path) do
    case File.read(path) do
      {:ok, ""} -> []
      {:ok, text} -> text |> String.trim_trailing("\n") |> String.split("\n")
      {:error, :enoent} -> []
    end
  end

  defp replace(existing, lines) do
    texts = Map.new(lines)

    Enum.map(existing, fn line ->
      case art_of(line) do
        nil -> line
        art -> Map.get(texts, art, line)
      end
    end)
  end

  defp art_of(line) do
    case String.split(line, "\t", parts: 2) do
      [name, _rest] when name != "" -> String.to_atom(name)
      [name] when name != "" -> String.to_atom(name)
      _blank -> nil
    end
  end
end
