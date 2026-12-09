defmodule Cauldron.Project.Client.Music do
  @moduledoc """
  A soundtrack (`Cauldron.Soundtrack`) as the client plays it through
  `Cauldron.Audio.Music`: each piece as a piece of sections and layers, and the cue for
  each view and screen.

  A song piece is baked once (`TuningFork.Composer.Arrangement.Bake`) into a bundle
  under the project's cache, kept by its arrangement's fingerprint, and played from its
  stems; a bundle piece is played from the bundle under `priv/`. A cue names the world's
  section, the levels its mood and parameters give each layer and their cutoffs, the
  buses' snapshot, the stingers due, and where in the section the music is, so a client
  changes section at once, when the world says, from the place the world names.
  """

  alias TuningFork.Composer.Arrangement.Bake

  @doc "The pieces of `soundtrack`, as `Cauldron.Audio.Music.piece/3` takes them, by name."
  @spec pieces(module()) :: [{String.t(), map()}]
  def pieces(soundtrack) do
    for {name, piece} <- soundtrack.__cauldron__(:pieces),
        {:ok, spec} <- [spec(soundtrack, name, piece)],
        do: {Atom.to_string(name), spec}
  end

  @doc "The cue for `view` on `screen`: the world's music during play, the soundtrack's screen moods elsewhere."
  @spec cue(module(), map(), term()) :: map() | nil
  def cue(_soundtrack, %{music: %{} = music}, :play) do
    %{
      piece: Atom.to_string(music.piece),
      section: Atom.to_string(music.section),
      layers: Map.new(music.layers, fn {layer, level} -> {Atom.to_string(layer), level / 1} end),
      at: :now,
      from: music.into,
      fade: music.fade,
      change: music.change,
      snapshot: music.snapshot,
      cutoffs: Map.new(music.cutoffs, fn {layer, hz} -> {Atom.to_string(layer), hz} end),
      stingers:
        Enum.map(
          music.stingers,
          &%{&1 | piece: Atom.to_string(&1.piece), section: Atom.to_string(&1.section)}
        ),
      time: music.time
    }
  end

  def cue(soundtrack, _view, screen)
      when screen in [:title, :lobby, :summary, :settings, :guide] do
    with mood when mood != nil <- Map.get(soundtrack.__cauldron__(:screens), screen),
         %{piece: piece, section: section, layers: layers} <-
           Map.get(soundtrack.__cauldron__(:moods), mood) do
      %{
        piece: Atom.to_string(piece),
        section: Atom.to_string(section),
        layers: Map.new(layers, fn {k, v} -> {Atom.to_string(k), v / 1} end),
        snapshot: nil
      }
    else
      _none -> nil
    end
  end

  def cue(_soundtrack, _view, _screen), do: nil

  defp spec(soundtrack, name, %{song: song}) do
    arrangement = Cauldron.Song.arrangement(song)
    fingerprint = :erlang.phash2(arrangement) |> Integer.to_string()
    home = soundtrack |> Module.split() |> hd() |> Macro.underscore() |> String.to_atom()
    dir = Cauldron.Paths.cache(home, Path.join(["music", Atom.to_string(name), fingerprint]))

    with :ok <- baked(arrangement, dir),
         {:ok, bundle} <- TuningFork.Song.read(dir),
         {:ok, piece} <- TuningFork.Song.to_piece(bundle, dir) do
      {:ok, Map.put(piece, :fingerprint, fingerprint)}
    end
  end

  defp spec(_soundtrack, _name, %{bundle: "priv/" <> _ = bundle} = piece) do
    dir = Path.join(File.cwd!(), bundle)

    with {:ok, song} <- TuningFork.Song.read(dir),
         {:ok, spec} <- TuningFork.Song.to_piece(song, dir) do
      {:ok, Map.merge(spec, Map.take(piece, [:bpm]))}
    end
  end

  defp baked(arrangement, dir) do
    if File.exists?(Path.join(dir, "song.json")) do
      :ok
    else
      File.mkdir_p!(dir)

      case Bake.bake(arrangement, dir) do
        {:ok, _song} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end
end
