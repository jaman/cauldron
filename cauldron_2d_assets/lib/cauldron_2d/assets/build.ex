defmodule Cauldron2D.Assets.Build do
  @moduledoc """
  Makes a game's art from its manifest: asks the Studio for every asset whose spec is new
  or changed, waits for the pictures, finishes each candidate as pixel art, writes a
  sheet of the candidates to choose from, and writes the chosen one into the art
  directory.

      Cauldron2D.Assets.Build.run("assets.exs", out: "priv/art")

  An asset asked for one candidate has it chosen at once. One asked for more waits for a
  choice, and so do the edits and animations made from it (`mix cauldron.assets.pick`),
  and its sheet is `<out>/.candidates/<name>.png`, the candidates left to right from `0`
  (an asset with several facings: a column each, a facing a row).

  A rigged animation with several facings (`Cauldron2D.Assets.Manifest`) asks for one
  movement per candidate and one rendering of it per facing. Its facings are lined up on
  the character's ground point, finished together with one palette, written as
  `<name>_<pose>`, and the art `<name>` is written into `<out>/atlas.txt` with those
  poses. A `.pic` is written with the asset's keyed palette, or keyed in ramps
  (`Linocut.Ramps`), which the build logs.

  Each request is a Studio job labeled `assets-<name>-<digest>`. A build that finds a
  queued, running or finished job under its label waits for or uses that job instead of
  asking again, so a build stopped part way, or a machine that went down, costs no work
  the Studio already has. `:again` always asks afresh. A job is waited for in rounds of
  ten minutes until it ends.

  ## Options

    * `:out` — the art directory. Default `"priv/art"`
    * `:only` — asset names to build, atoms, or strings in which `*` stands for any run of
      characters (`"hero_*"`); the rest are left as they are. Default all
    * `:again` — asset names to ask for afresh, with new seeds, even when their spec is
      unchanged. Default none
    * `:studio` — the module that calls the Studio, `Cauldron2D.Assets.Studio` by default
    * `:log` — a function given each line of progress. Default `IO.puts/1`
  """

  alias Cauldron2D.Assets.{AtlasLines, Frames, Lock, Manifest, Sheet, Spec, Studio}
  alias FrenchCurve.Raster
  alias Linocut.{Quantize, Ramps}

  @live ["queued", "running", "done"]
  @wait_seconds 600
  @alpha 128
  @most_keys 62

  @typep finished :: %{
           required(:sheet) => Raster.t(),
           required(:pictures) => [{atom(), [Raster.t()]}],
           optional(:poses) => [atom()]
         }

  @doc "Build the manifest at `path`; answers the lock it leaves, or why it stopped."
  @spec run(Path.t(), keyword()) :: {:ok, Lock.t()} | {:error, term()}
  def run(path, opts \\ []) do
    lock_path = lock_path(path)

    with {:ok, manifest} <- Manifest.load(path) do
      context = context(manifest, opts)

      manifest.specs
      |> Enum.filter(&wanted?(&1, opts[:only]))
      |> Enum.reduce_while({:ok, Lock.read(lock_path)}, fn spec, {:ok, lock} ->
        step(spec, lock, lock_path, context)
      end)
    end
  end

  defp step(spec, lock, lock_path, context) do
    case build(spec, lock, context) do
      {:ok, lock} ->
        Lock.write(lock_path, lock)
        {:cont, {:ok, lock}}

      {:error, {:not_picked, from}} ->
        context.log.("#{spec.name}: waits for #{from} to be chosen")
        {:cont, {:ok, lock}}

      {:error, reason} ->
        {:halt, {:error, {spec.name, reason}}}
    end
  end

  @doc "The lock file kept beside the manifest at `path`."
  @spec lock_path(Path.t()) :: Path.t()
  def lock_path(path), do: Path.join(Path.dirname(path), "assets.lock.exs")

  @doc """
  Write asset `name`'s chosen candidate, finished, into `out`, from the lock beside the
  manifest at `path`. Options `:out` and `:log` as `run/2` takes them.
  """
  @spec write_pick(Path.t(), atom(), keyword()) :: :ok | {:error, term()}
  def write_pick(path, name, opts \\ []) do
    with {:ok, manifest} <- Manifest.load(path),
         %Spec{} = spec <-
           Enum.find(manifest.specs, &(&1.name == name)) || {:error, {:no_asset, name}},
         %{pick: pick, candidates: candidates} when is_integer(pick) <-
           Map.get(Lock.read(lock_path(path)), name),
         {:ok, [finished]} <- finished(spec, [Enum.at(candidates, pick)]) do
      write(
        spec,
        finished,
        Keyword.get(opts, :out, "priv/art"),
        Keyword.get(opts, :log, &IO.puts/1)
      )
    else
      {:error, reason} -> {:error, reason}
      _not_picked -> {:error, {:not_picked, name}}
    end
  end

  defp context(manifest, opts) do
    %{
      project: manifest.project,
      out: Keyword.get(opts, :out, "priv/art"),
      again: MapSet.new(Keyword.get(opts, :again, [])),
      studio: Keyword.get(opts, :studio, Studio),
      source: nil,
      log: Keyword.get(opts, :log, &IO.puts/1)
    }
  end

  defp wanted?(_spec, nil), do: true
  defp wanted?(spec, only), do: Enum.any?(only, &named?(spec.name, &1))

  defp named?(name, pattern) when is_atom(pattern), do: name == pattern

  defp named?(name, pattern) do
    expression = pattern |> String.split("*") |> Enum.map_join(".*", &Regex.escape/1)
    Regex.match?(Regex.compile!("^" <> expression <> "$"), Atom.to_string(name))
  end

  defp build(spec, lock, context) do
    with {:ok, source} <- source(spec, lock),
         digest = Spec.digest(spec, source),
         {:ok, entry} <-
           candidates(spec, Map.get(lock, spec.name), digest, %{context | source: source}),
         {:ok, finished} <- finished(spec, entry.candidates) do
      Sheet.write(
        Path.join([context.out, ".candidates", "#{spec.name}.png"]),
        Enum.map(finished, & &1.sheet)
      )

      entry = chosen(entry, spec)
      write_chosen(spec, entry, finished, context)
      {:ok, Map.put(lock, spec.name, entry)}
    end
  end

  defp candidates(spec, %{digest: digest} = entry, digest, context) do
    if MapSet.member?(context.again, spec.name),
      do: ask(spec, digest, context),
      else: {:ok, entry}
  end

  defp candidates(spec, _entry, digest, context), do: ask(spec, digest, context)

  defp source(%Spec{from: nil}, _lock), do: {:ok, nil}

  defp source(%Spec{from: from}, lock) do
    case Map.get(lock, from) do
      %{pick: pick, candidates: candidates} when is_integer(pick) ->
        {:ok, Enum.at(candidates, pick).id}

      _unchosen ->
        {:error, {:not_picked, from}}
    end
  end

  defp request(spec, %{source: nil} = context),
    do: {"generate_image", Spec.request(spec, context.project)}

  defp request(%Spec{video: nil} = spec, context),
    do: {"edit_image", Spec.edit_request(spec, context.source, context.project)}

  defp request(spec, context),
    do: {"make_video", Spec.video_request(spec, context.source, context.project)}

  defp ask(%Spec{rig: rig} = spec, digest, context) when rig != nil do
    motion = {"make_motion", &Spec.motion_request(spec, &1, context.project)}

    with {:ok, motions} <- motions(spec, digest, motion, context),
         {:ok, candidates} <- rendered(spec, Spec.views(spec), digest, motions, context) do
      {:ok, %{digest: digest, candidates: candidates, pick: nil}}
    end
  end

  defp ask(spec, digest, context) do
    batch = "assets-#{spec.name}-#{digest}"

    with {:ok, job} <- job(spec, batch, request(spec, context), context),
         {:ok, ids} <- outcome(job, context),
         {:ok, items} <- results(ids, context) do
      {:ok, %{digest: digest, candidates: Enum.map(items, &candidate/1), pick: nil}}
    end
  end

  defp motions(spec, digest, motion, context) do
    if Spec.captured?(spec),
      do: {:ok, [nil]},
      else: each_job(spec, digest, "motion", seeds(spec), motion, context)
  end

  defp rendered(spec, [{nil, _yaw}], digest, motions, context) do
    animation = {"make_animation", &Spec.animation_request(spec, &1, context.project)}

    with {:ok, animations} <- each_job(spec, digest, "animation", motions, animation, context),
         {:ok, items} <- results(animations, context) do
      {:ok, Enum.map(items, &candidate/1)}
    end
  end

  defp rendered(spec, views, digest, motions, context) do
    with {:ok, by_view} <- view_jobs(spec, views, digest, motions, context),
         do: all_candidates(by_view, length(motions), context)
  end

  defp all_candidates(by_view, count, context) do
    Enum.reduce_while(0..(count - 1)//1, {:ok, []}, fn index, {:ok, acc} ->
      case candidate_views(by_view, index, context) do
        {:ok, candidate} -> {:cont, {:ok, acc ++ [candidate]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp candidate_views(by_view, index, context) do
    ids = for {_pose, view_ids} <- by_view, do: Enum.at(view_ids, index)
    with {:ok, items} <- results(ids, context), do: {:ok, viewed(by_view, index, items)}
  end

  defp view_jobs(spec, views, digest, motions, context) do
    Enum.reduce_while(views, {:ok, []}, fn {pose, yaw}, {:ok, acc} ->
      animation = {"make_animation", &Spec.animation_request(spec, &1, context.project, yaw)}

      case each_job(spec, digest, "animation-#{pose}", motions, animation, context) do
        {:ok, ids} -> {:cont, {:ok, acc ++ [{pose, ids}]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp viewed([{first, _ids} | _] = by_view, index, items) do
    by_id = Map.new(items, &{&1["id"], candidate(&1)})
    views = Map.new(by_view, fn {pose, ids} -> {pose, Map.fetch!(by_id, Enum.at(ids, index))} end)
    Map.put(views[first], :views, views)
  end

  defp results(ids, context) do
    case context.studio.call("get_result", %{ids: ids, max_size: 64}) do
      {:ok, %{"items" => items}} -> {:ok, items}
      {:ok, unexpected} -> {:error, {:studio, unexpected}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp seeds(%Spec{seed: nil, count: count}),
    do: for(_candidate <- 1..count, do: :rand.uniform(4_294_967_295))

  defp seeds(%Spec{seed: seed, count: count}), do: Enum.to_list(seed..(seed + count - 1))

  defp each_job(spec, digest, stage, inputs, {tool, arguments}, context) do
    inputs
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {input, index}, {:ok, ids} ->
      batch = "assets-#{spec.name}-#{digest}-#{stage}-#{index}"

      with {:ok, job} <- job(spec, batch, {tool, arguments.(input)}, context),
           {:ok, [id | _rest]} <- outcome(job, context) do
        {:cont, {:ok, ids ++ [id]}}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp job(spec, batch, {tool, arguments}, context) do
    case earlier_job(spec, batch, context) do
      {:ok, nil} ->
        asked(spec, batch, {tool, arguments}, context)

      {:ok, job} ->
        context.log.("#{spec.name}: the Studio already has it, as job #{job}")
        {:ok, job}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp asked(spec, batch, {tool, arguments}, context) do
    context.log.("#{spec.name}: asking with #{tool} (#{batch})")

    case context.studio.call(tool, Map.put(arguments, :batch, batch)) do
      {:ok, %{"job_id" => job}} -> {:ok, job}
      {:ok, unexpected} -> {:error, {:studio, unexpected}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp earlier_job(spec, batch, context) do
    if MapSet.member?(context.again, spec.name) do
      {:ok, nil}
    else
      case context.studio.call("list_jobs", %{batch: batch, limit: 20}) do
        {:ok, %{"jobs" => jobs}} -> {:ok, Enum.find_value(jobs, &live_job/1)}
        {:ok, unexpected} -> {:error, {:studio, unexpected}}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp live_job(%{"status" => status, "job_id" => job}) when status in @live, do: job
  defp live_job(_ended), do: nil

  defp outcome(job, context) do
    case context.studio.call("wait_for_jobs", %{job_ids: [job], timeout_seconds: @wait_seconds}) do
      {:ok, %{"all_finished" => false}} -> outcome(job, context)
      {:ok, %{"result_ids" => [_ | _] = ids}} -> {:ok, ids}
      {:ok, unexpected} -> {:error, {:studio, unexpected}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp candidate(item),
    do: %{id: item["id"], path: item["path"], url: item["url"], seed: item["seed"]}

  @spec finished(Spec.t(), [Lock.candidate()]) :: {:ok, [finished()]} | {:error, term()}
  defp finished(%Spec{rig: rig, motion: motion} = spec, candidates) when rig != nil do
    choice = if motion[:loop], do: [], else: Keyword.take(motion, [:keep, :from, :to])
    each_candidate(candidates, :frames, &rig_finished(spec, &1, choice))
  end

  defp finished(%Spec{video: video} = spec, candidates) when video != nil do
    each_candidate(candidates, :frames, fn candidate ->
      with {:ok, frames} <-
             Frames.extract(candidate.path, Keyword.take(video, [:keep, :from, :to])),
           do: {:ok, animation(spec.name, Frames.finish(frames, spec.finish))}
    end)
  end

  defp finished(spec, candidates) do
    each_candidate(candidates, :picture, fn candidate ->
      with {:ok, picture} <- picture(candidate) do
        still = Linocut.Pixelate.finish(picture, spec.finish)
        {:ok, %{sheet: still, pictures: [{spec.name, [still]}]}}
      end
    end)
  end

  defp each_candidate(candidates, what, finish) do
    Enum.reduce_while(candidates, {:ok, []}, fn candidate, {:ok, acc} ->
      case finish.(candidate) do
        {:ok, item} -> {:cont, {:ok, acc ++ [item]}}
        {:error, reason} -> {:halt, {:error, {what, candidate.id, reason}}}
      end
    end)
  end

  defp animation(name, frames), do: %{sheet: Frames.strip(frames), pictures: [{name, frames}]}

  defp rig_finished(spec, %{views: views}, choice) do
    poses = for {pose, _yaw} <- Spec.views(spec), do: pose

    with {:ok, loaded} <- load_views(poses, views, choice) do
      aligned = Frames.align(loaded)

      done =
        aligned
        |> Enum.concat()
        |> Frames.finish(
          spec.finish
          |> Keyword.put(:palette_from, :all)
          |> Keyword.put_new(:sample, :area)
        )
        |> split(Enum.map(aligned, &length/1))

      {:ok,
       %{
         sheet: Frames.rows(done),
         pictures: Enum.zip_with(poses, done, &{posed(spec.name, &1), &2}),
         poses: poses
       }}
    end
  end

  defp rig_finished(spec, candidate, choice) do
    with {:ok, frames} <- Frames.pick(frames_dir(candidate), choice),
         do: {:ok, animation(spec.name, Frames.finish(frames, spec.finish))}
  end

  defp load_views(poses, views, choice) do
    Enum.reduce_while(poses, {:ok, []}, fn pose, {:ok, acc} ->
      view = Map.fetch!(views, pose)

      with {:ok, frames} <- Frames.pick(frames_dir(view), choice),
           {:ok, anchor} <- anchor(view) do
        {:cont, {:ok, acc ++ [{frames, anchor}]}}
      else
        {:error, reason} -> {:halt, {:error, {pose, reason}}}
      end
    end)
  end

  defp anchor(view) do
    with {:ok, text} <- File.read(Path.join(Path.dirname(view.path), "meta.json")),
         {:ok, %{"anchor" => [x, y]}} <- Jason.decode(text) do
      {:ok, {x, y}}
    else
      _missing -> {:error, {:no_anchor, view.id}}
    end
  end

  defp frames_dir(candidate), do: Path.join(Path.dirname(candidate.path), "frames")

  defp split(frames, [count]), do: [Enum.take(frames, count)]

  defp split(frames, [count | counts]) do
    {taken, rest} = Enum.split(frames, count)
    [taken | split(rest, counts)]
  end

  defp posed(name, pose), do: :"#{name}_#{pose}"

  defp picture(%{path: path, url: url}) do
    if path && File.exists?(path) do
      Linocut.load(path)
    else
      with {:ok, %{status: 200, body: bytes}} <- Req.get(url, decode_body: false),
           do: Linocut.Png.decode(bytes)
    end
  end

  defp chosen(%{pick: nil, candidates: [_only]} = entry, _spec), do: %{entry | pick: 0}
  defp chosen(entry, _spec), do: entry

  defp write_chosen(spec, %{pick: nil}, _finished, context),
    do: context.log.("#{spec.name}: choose from #{context.out}/.candidates/#{spec.name}.png")

  defp write_chosen(spec, %{pick: pick}, finished, context) do
    write(spec, Enum.at(finished, pick), context.out, context.log)
    context.log.("#{spec.name}: candidate #{pick} written")
  end

  defp write(spec, %{pictures: pictures} = item, out, log) do
    File.mkdir_p!(out)
    keyed = if spec.format == :pic, do: keyed(spec, pictures, log)

    Enum.each(pictures, fn {name, frames} ->
      write_picture(spec.format, Path.join(out, Atom.to_string(name)), frames, keyed)
    end)

    atlas_line(spec, item, out)
  end

  defp write_picture(:png, path, [still], _keyed), do: png(path, still)
  defp write_picture(:png, path, frames, _keyed), do: png(path, Frames.strip(frames))

  defp write_picture(:pic, path, frames, keyed),
    do: File.write!(path <> ".pic", Linocut.Frames.keyed_pic(frames, keyed, @alpha))

  defp png(path, %Raster{} = raster),
    do:
      File.write!(
        path <> ".png",
        FrenchCurve.Png.encode(raster.width, raster.height, Raster.to_rgba_binary(raster))
      )

  defp atlas_line(spec, %{poses: poses}, out) do
    pictures = for pose <- poses, do: {pose, posed(spec.name, pose)}
    AtlasLines.put(out, [AtlasLines.posed(spec.name, spec.fps, pictures)])
  end

  defp atlas_line(_spec, _item, _out), do: :ok

  defp keyed(%Spec{keys: keys}, _pictures, _log) when keys != nil, do: keys

  defp keyed(spec, pictures, log) do
    keyed = pictures |> Enum.flat_map(&elem(&1, 1)) |> colors() |> Ramps.keys()

    ramps =
      keyed |> Ramps.ramps() |> Enum.map_join(", ", fn {ramp, keys} -> "#{ramp} #{keys}" end)

    log.("#{spec.name}: keys by ramp: #{ramps}")
    keyed
  end

  defp colors(frames) do
    distinct =
      for frame <- frames,
          <<r, g, b, a <- Raster.to_rgba_binary(frame)>>,
          a >= @alpha,
          uniq: true,
          do: {r, g, b}

    if length(distinct) <= @most_keys,
      do: distinct,
      else: Quantize.palette(Frames.rows(Enum.map(frames, &[&1])), @most_keys, alpha: @alpha)
  end
end
