defmodule Mix.Tasks.Cauldron.Wardrobe.Validate do
  @shortdoc "Validates Golden Mannequin and gear glTF/GLB assets against Cauldron's Wardrobe spec"

  @moduledoc """
  Validates Golden Mannequin base `.glb`/`.gltf`/`.vrm` files and modular gear assets
  using `Cauldron3D.Formats.Mannequin`.

  ## Manifest mode

      mix cauldron.wardrobe.validate --manifest ../assets/wardrobe/manifest.json

  ## Direct file mode

      mix cauldron.wardrobe.validate \\
        --base path/to/human_a.glb \\
        --require-regions \\
        --gear path/to/tunic.glb:skinned \\
        --gear path/to/longsword.glb:socket:rightHand

  Exits with a non-zero status if any asset fails validation.
  """

  use Mix.Task

  alias Cauldron3D.Formats.{Gltf, Mannequin}

  @switches [
    manifest: :string,
    base: :string,
    gear: :keep,
    require_regions: :boolean
  ]

  @impl Mix.Task
  def run(argv) do
    {opts, _args, invalid} = OptionParser.parse(argv, strict: @switches)

    if invalid != [] do
      Mix.raise("Invalid options: #{inspect(invalid)}")
    end

    cond do
      manifest = Keyword.get(opts, :manifest) ->
        validate_manifest(manifest, Keyword.get(opts, :require_regions, true))

      base = Keyword.get(opts, :base) ->
        gears = Keyword.get_values(opts, :gear)
        validate_direct(base, gears, Keyword.get(opts, :require_regions, false))

      true ->
        Mix.raise("Provide either --manifest PATH or --base PATH")
    end
  end

  defp validate_manifest(manifest_path, require_regions?) do
    root = Path.dirname(Path.expand(manifest_path))

    manifest =
      manifest_path
      |> File.read!()
      |> JSON.decode!()

    {bases, base_failures} =
      load_and_validate_bases(manifest["bases"] || %{}, root, require_regions?)

    gear_failures = validate_manifest_items(manifest["items"] || %{}, bases, root)
    failures = base_failures ++ gear_failures

    report_summary(map_size(bases), map_size(manifest["items"] || %{}), failures)
  end

  defp load_and_validate_bases(base_entries, root, require_regions?) do
    Enum.reduce(base_entries, {%{}, []}, fn {body_id, spec}, {loaded, failures} ->
      path = Path.join(root, spec["asset"])

      case read_and_check_base(path, require_regions?) do
        {:ok, doc, report} ->
          Mix.shell().info(
            "OK   base #{body_id} (#{spec["asset"]}) — #{map_size(report.regions)} regions, #{length(doc.animations)} clips"
          )

          {Map.put(loaded, body_id, doc), failures}

        {:error, reason} ->
          Mix.shell().error("FAIL base #{body_id} (#{spec["asset"]}): #{inspect(reason)}")
          {loaded, [{body_id, reason} | failures]}
      end
    end)
  end

  defp validate_manifest_items(items, bases, root) do
    Enum.flat_map(items, fn {item_id, spec} ->
      validate_manifest_item(item_id, spec, bases, root)
    end)
  end

  defp validate_manifest_item(item_id, spec, bases, root) do
    kind = parse_kind!(spec["kind"])
    socket = spec["socket"]

    case spec do
      %{"assets" => assets} when is_map(assets) ->
        Enum.flat_map(assets, fn {body_id, rel_path} ->
          check_manifest_gear(item_id, body_id, Path.join(root, rel_path), bases, kind, socket)
        end)

      %{"asset" => rel_path} when is_binary(rel_path) ->
        Enum.flat_map(Map.keys(bases), fn body_id ->
          check_manifest_gear(item_id, body_id, Path.join(root, rel_path), bases, kind, socket)
        end)

      _other ->
        [{item_id, :missing_asset_path}]
    end
  end

  defp check_manifest_gear(item_id, body_id, path, bases, kind, socket) do
    case Map.fetch(bases, body_id) do
      :error ->
        [{item_id, {:unknown_base, body_id}}]

      {:ok, base_doc} ->
        case read_and_check_gear(base_doc, path, kind, socket) do
          :ok ->
            Mix.shell().info("OK   #{kind} #{item_id} [#{body_id}] (#{Path.basename(path)})")
            []

          {:error, reason} ->
            Mix.shell().error("FAIL #{kind} #{item_id} [#{body_id}]: #{inspect(reason)}")
            [{{item_id, body_id}, reason}]
        end
    end
  end

  defp validate_direct(base_path, gear_specs, require_regions?) do
    case read_and_check_base(base_path, require_regions?) do
      {:ok, base_doc, report} ->
        Mix.shell().info(
          "OK   base #{base_path} — #{map_size(report.regions)} regions, #{length(base_doc.animations)} clips"
        )

        failures = Enum.flat_map(gear_specs, &check_direct_gear(base_doc, &1))
        report_summary(1, length(gear_specs), failures)

      {:error, reason} ->
        Mix.raise("Base validation failed for #{base_path}: #{inspect(reason)}")
    end
  end

  defp check_direct_gear(base_doc, spec) do
    {path, kind, socket} = parse_gear_arg!(spec)

    case read_and_check_gear(base_doc, path, kind, socket) do
      :ok ->
        Mix.shell().info("OK   #{kind} #{path}")
        []

      {:error, reason} ->
        Mix.shell().error("FAIL #{kind} #{path}: #{inspect(reason)}")
        [{path, reason}]
    end
  end

  defp read_and_check_base(path, require_regions?) do
    with {:ok, doc} <- Gltf.read(path),
         {:ok, report} <- Mannequin.validate_base(doc, require_regions: require_regions?) do
      {:ok, doc, report}
    end
  end

  defp read_and_check_gear(base_doc, path, kind, socket) do
    opts = if socket, do: [kind: kind, socket: socket], else: [kind: kind]

    with {:ok, gear_doc} <- Gltf.read(path),
         {:ok, _report} <- Mannequin.validate_gear(base_doc, gear_doc, opts) do
      :ok
    end
  end

  defp parse_kind!("skinned"), do: :skinned
  defp parse_kind!("socket"), do: :socket
  defp parse_kind!(other), do: Mix.raise("Unsupported gear kind in manifest: #{inspect(other)}")

  defp parse_gear_arg!(spec) do
    case String.split(spec, ":", parts: 3) do
      [path, "skinned"] ->
        {path, :skinned, nil}

      [path, "socket", socket] when socket != "" ->
        {path, :socket, socket}

      _other ->
        Mix.raise("Invalid --gear format #{inspect(spec)}; use PATH:skinned or PATH:socket:BONE")
    end
  end

  defp report_summary(base_count, item_count, []) do
    Mix.shell().info(
      "Wardrobe QA passed (#{base_count} base(s), #{item_count} item definition(s), 0 failures)."
    )
  end

  defp report_summary(_base_count, _item_count, failures) do
    Mix.raise("Wardrobe QA failed with #{length(failures)} issue(s).")
  end
end
