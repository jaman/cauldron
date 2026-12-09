if Code.ensure_loaded?(Cauldron3D.Formats.Gltf.Rig) do
  defmodule Cauldron3D.Scene.Character do
    @moduledoc """
    A modular 3D paper-doll character built purely on `Cauldron3D.Scene.Target`.

    Combines a Golden Mannequin base glTF/VRM document with any number of equipped items:

      * **Shared-skeleton skinned gear** (`equip_skinned/5`) — separate `.glb` garments whose
        joints bind onto the character's master `Cauldron3D.Formats.Gltf.Rig` once on equip
      * **Rigid bone sockets** (`equip_socket/6`) — static `.glb` props (swords, shields,
        helmets, pauldrons) placed from posed bone transforms every frame
      * **Base body-region hiding** — toggles `hidden: true` on `"region:<name>"` base
        instances whenever covered by equipped items
      * **Named morph target propagation** — drives matching morph targets on both the base
        body and equipped garments by target name
      * **Equip-time dyeing** — tints named material zones (`"skin"`, `"hair"`, `"dye_primary"`,
        …) without custom shaders

    Every mutation returns standard `Cauldron3D.Scene.Stream` changes ready for
    `Cauldron3D.Scene.Target.submit/2`, so the same character runs on `CauldronGPU`,
    `Cauldron3D.Net`, `Cauldron3D.Kino`, and `Cauldron3D.Scene.Software`.
    """

    alias Cauldron.Wardrobe
    alias Cauldron.Wardrobe.{Item, Loadout}
    alias Cauldron3D.Formats.{Gltf, Mannequin}
    alias Cauldron3D.Formats.Gltf.{Clip, Rig}
    alias Cauldron3D.Scene.Character.Dye
    alias Cauldron3D.Scene.Gltf, as: SceneGltf
    alias Cauldron3D.Scene.Gltf.Placement
    alias Cauldron3D.Scene.{Handle, Instance, Pose, Target, Transform}
    alias Cauldron3D.Skeleton

    @type morph_entry :: %{
            node: non_neg_integer(),
            defaults: [float()],
            target_names: [String.t()]
          }

    @type slot_entry :: %{
            kind: :skinned | :socket,
            asset_key: term(),
            colors: map(),
            hides_regions: [atom()],
            handles: [Handle.t()],
            instances: %{pos_integer() => Instance.t()},
            bindings: %{pos_integer() => Rig.skin_binding()},
            morphs: %{pos_integer() => morph_entry()},
            bone: non_neg_integer() | nil,
            offset: Transform.t() | nil,
            local_matrices: %{pos_integer() => Placement.matrix()}
          }

    @type t :: %__MODULE__{
            base_document: Gltf.t(),
            rig: Rig.t(),
            bone_map: %{String.t() => String.t()},
            place: Transform.t(),
            shadows: boolean(),
            material_zones: %{String.t() => atom()},
            colors: map(),
            morphs: %{String.t() => float()},
            next_id: pos_integer(),
            base_handles: [Handle.t()],
            base_instances: %{pos_integer() => Instance.t()},
            base_skins: %{pos_integer() => non_neg_integer()},
            base_morphs: %{pos_integer() => morph_entry()},
            regions: %{optional(atom()) => [pos_integer()]},
            slots: %{optional(atom()) => slot_entry()}
          }

    @enforce_keys [:base_document, :rig, :bone_map, :next_id]
    defstruct [
      :base_document,
      :rig,
      :bone_map,
      :next_id,
      place: %Transform{},
      shadows: true,
      material_zones: %{},
      colors: %{},
      morphs: %{},
      base_handles: [],
      base_instances: %{},
      base_skins: %{},
      base_morphs: %{},
      regions: %{},
      slots: %{}
    ]

    @doc """
    Uploads a Golden Mannequin base `document` to `target` and returns
    `{:ok, character, changes}`.

    ## Options

      * `:first_id` — starting scene instance id. Default `1`
      * `:place` — initial world `Cauldron3D.Scene.Transform`. Default `%Transform{}`
      * `:shadows` — whether character instances cast shadows. Default `true`
      * `:colors` — initial color zone map applied to matching base materials. Default `%{}`
      * `:morphs` — initial named morph target weights (`%{name => float}`). Default `%{}`
      * `:material_zones` — extra material-name-to-color-zone mappings
    """
    @spec upload(Target.t(), Gltf.t(), keyword()) :: {:ok, t(), list()} | {:error, term()}
    def upload(target, %Gltf{} = document, opts \\ []) do
      place = Keyword.get(opts, :place, %Transform{})
      shadows = Keyword.get(opts, :shadows, true)
      first_id = Keyword.get(opts, :first_id, 1)
      colors = Keyword.get(opts, :colors, %{})
      morphs = Keyword.get(opts, :morphs, %{})
      material_zones = Keyword.get(opts, :material_zones, %{})

      tinted = Dye.tint_document(document, colors, material_zones: material_zones)

      with {:ok, placed} <-
             SceneGltf.upload(target, tinted,
               first_id: first_id,
               place: place,
               shadows: shadows
             ) do
        rig = Rig.new(document)
        bone_map = Mannequin.bone_map(document)
        base_instances = index_instances(placed.instances)
        regions = map_regions(document, first_id)

        character = %__MODULE__{
          base_document: document,
          rig: rig,
          bone_map: bone_map,
          place: place,
          shadows: shadows,
          material_zones: material_zones,
          colors: colors,
          morphs: morphs,
          next_id: placed.next_id,
          base_handles: placed.handles,
          base_instances: base_instances,
          base_skins: Map.new(placed.skins),
          base_morphs: index_morphs(document, placed.morphs),
          regions: regions
        }

        {:ok, character, placed.instances}
      end
    end

    @doc """
    Equips a skinned gear `gear_document` into `slot`, binding its skin(s) to the
    character's master rig and hiding any base regions listed in `:hides_regions`.

    ## Options

      * `:hides_regions` — list of base body region atoms to hide. Default `[]`
      * `:colors` — color zone map overriding `character.colors` for this upload
      * `:strict` — passed to `Cauldron3D.Formats.Gltf.Rig.bind_skin/4`. Default `true`
      * `:asset_key` — identifier used by `apply_wardrobe/6` to skip redundant reloads
    """
    @spec equip_skinned(t(), Target.t(), atom(), Gltf.t(), keyword()) ::
            {:ok, t(), list()} | {:error, term()}
    def equip_skinned(
          %__MODULE__{} = character,
          target,
          slot,
          %Gltf{} = gear_document,
          opts \\ []
        )
        when is_atom(slot) do
      colors = Keyword.get(opts, :colors, character.colors)
      strict? = Keyword.get(opts, :strict, true)
      hides = Keyword.get(opts, :hides_regions, [])
      asset_key = Keyword.get(opts, :asset_key)

      aliases = Mannequin.joint_aliases(character.base_document, gear_document)

      with {:ok, bindings_by_skin} <-
             bind_all_skins(character.rig, gear_document, aliases, strict?),
           tinted =
             Dye.tint_document(gear_document, colors, material_zones: character.material_zones),
           {:ok, placed} <-
             SceneGltf.upload(target, tinted,
               first_id: character.next_id,
               place: character.place,
               shadows: character.shadows
             ) do
        {character, remove_changes} = drop_slot(character, target, slot)

        entry = %{
          kind: :skinned,
          asset_key: asset_key,
          colors: colors,
          hides_regions: hides,
          handles: placed.handles,
          instances: index_instances(placed.instances),
          bindings:
            Map.new(placed.skins, fn {id, skin} -> {id, Map.fetch!(bindings_by_skin, skin)} end),
          morphs: index_morphs(gear_document, placed.morphs),
          bone: nil,
          offset: nil,
          local_matrices: %{}
        }

        character = %{
          character
          | next_id: placed.next_id,
            slots: Map.put(character.slots, slot, entry)
        }

        {character, region_changes} = sync_regions(character)
        {:ok, character, remove_changes ++ placed.instances ++ region_changes}
      end
    end

    @doc """
    Equips a rigid prop `prop_document` into `slot`, attached to `bone_name` (a canonical
    humanoid bone name like `"rightHand"` / `"head"`, a `"socket:..."` node, or a raw rig
    bone name).

    ## Options

      * `:offset` — local `Cauldron3D.Scene.Transform` in the bone's space. Default `%Transform{}`
      * `:hides_regions` — list of base body region atoms to hide. Default `[]`
      * `:colors` — color zone map overriding `character.colors` for this upload
      * `:asset_key` — identifier used by `apply_wardrobe/6` to skip redundant reloads
    """
    @spec equip_socket(t(), Target.t(), atom(), Gltf.t(), String.t(), keyword()) ::
            {:ok, t(), list()} | {:error, term()}
    def equip_socket(
          %__MODULE__{} = character,
          target,
          slot,
          %Gltf{} = prop_document,
          bone_name,
          opts \\ []
        )
        when is_atom(slot) and is_binary(bone_name) do
      colors = Keyword.get(opts, :colors, character.colors)
      offset = normalize_offset(Keyword.get(opts, :offset))
      hides = Keyword.get(opts, :hides_regions, [])
      asset_key = Keyword.get(opts, :asset_key)

      with {:ok, bone} <- resolve_bone(character, bone_name),
           tinted =
             Dye.tint_document(prop_document, colors, material_zones: character.material_zones),
           {:ok, placed} <-
             SceneGltf.upload(target, tinted,
               first_id: character.next_id,
               place: %Transform{},
               shadows: character.shadows
             ) do
        {character, remove_changes} = drop_slot(character, target, slot)

        local_matrices =
          Map.new(placed.instances, fn {:instance, id, inst} ->
            {id, Placement.matrix(inst.transform)}
          end)

        entry = %{
          kind: :socket,
          asset_key: asset_key,
          colors: colors,
          hides_regions: hides,
          handles: placed.handles,
          instances: index_instances(placed.instances),
          bindings: %{},
          morphs: index_morphs(prop_document, placed.morphs),
          bone: bone,
          offset: offset,
          local_matrices: local_matrices
        }

        character = %{
          character
          | next_id: placed.next_id,
            slots: Map.put(character.slots, slot, entry)
        }

        {character, region_changes} = sync_regions(character)
        rest_transforms = Rig.pose(character.rig, %{})
        socket_changes = socket_instance_changes(entry, rest_transforms, character.place)
        {:ok, character, remove_changes ++ socket_changes ++ region_changes}
      end
    end

    @doc "Unequips `slot`, returning `{character, changes}` with removals and restored body regions."
    @spec unequip(t(), Target.t(), atom()) :: {t(), list()}
    def unequip(%__MODULE__{} = character, target, slot) when is_atom(slot) do
      {character, remove_changes} = drop_slot(character, target, slot)
      {character, region_changes} = sync_regions(character)
      {character, remove_changes ++ region_changes}
    end

    @doc "Updates the character's named morph target weights (applied on the next `pose/3` call)."
    @spec set_morphs(t(), %{String.t() => number()}) :: t()
    def set_morphs(%__MODULE__{} = character, morphs) when is_map(morphs) do
      normalized = Map.new(morphs, fn {name, value} -> {name, value * 1.0} end)
      %{character | morphs: normalized}
    end

    @doc """
    Synchronizes `character` with a `Cauldron.Wardrobe.Loadout` resolved against `wardrobe`.

    `loader` is a function `fn asset_ref -> {:ok, %Gltf{}} | {:error, term()} end`.
    Slots whose resolved asset and colors have not changed are kept without re-uploading.
    """
    @spec apply_wardrobe(
            t(),
            Target.t(),
            Wardrobe.t(),
            Loadout.t(),
            (term() -> {:ok, Gltf.t()} | {:error, term()}),
            keyword()
          ) :: {:ok, t(), list()} | {:error, term()}
    def apply_wardrobe(%__MODULE__{} = character, target, wardrobe, loadout, loader, opts \\ [])
        when is_function(loader, 1) do
      resolved = Wardrobe.resolve(wardrobe, loadout)

      character = %{character | colors: resolved.colors, morphs: resolved.morphs}
      desired_slots = MapSet.new(resolved.visible_items, & &1.slot)

      {character, removal_changes} =
        character.slots
        |> Map.keys()
        |> Enum.reject(&MapSet.member?(desired_slots, &1))
        |> Enum.reduce({character, []}, fn slot, {acc_char, acc_changes} ->
          {next_char, changes} = unequip(acc_char, target, slot)
          {next_char, acc_changes ++ changes}
        end)

      equip_resolved_items(
        resolved.visible_items,
        resolved.body,
        resolved.colors,
        loader,
        opts,
        character,
        target,
        removal_changes
      )
    end

    @doc """
    Evaluates the master skeleton once for `sample` and returns all `{:pose, id, %Pose{}}`
    and rigid-socket `{:instance, id, %Instance{}}` changes for the character and all
    equipped gear.

    When `place` differs from `character.place`, skinned base and gear instances also emit
    updated world transforms so the entire character moves in lockstep.
    """
    @spec pose(t(), Clip.sample(), Transform.t() | nil) :: list()
    def pose(%__MODULE__{} = character, sample \\ Clip.empty(), place \\ nil) do
      world_place = place || character.place
      transforms = Rig.pose_sample(character.rig, sample, Skeleton.identity())
      build_pose_changes(character, sample, transforms, Skeleton.identity(), world_place)
    end

    @doc """
    Steps `Sinew` spring-bone `body` for `dt` seconds along with `sample` at world `place`,
    returning `{changes, updated_body}`.
    """
    @spec pose(t(), Clip.sample(), Sinew.t(), Transform.t(), number()) :: {list(), Sinew.t()}
    def pose(%__MODULE__{} = character, sample, %Sinew{} = body, %Transform{} = place, dt) do
      root = transform_to_skeleton(place)
      {stepped, next_body} = Sinew.step(body, Rig.sample_locals(character.rig, sample), root, dt)
      unroot = Rig.invert(root)
      changes = build_pose_changes(character, sample, stepped.transforms, unroot, place)
      {changes, next_body}
    end

    @doc "Releases every resource handle uploaded for `character` and its equipped gear."
    @spec release(t(), Target.t()) :: :ok
    def release(%__MODULE__{} = character, target) do
      slot_handles = Enum.flat_map(character.slots, fn {_slot, entry} -> entry.handles end)

      (character.base_handles ++ slot_handles)
      |> Enum.uniq()
      |> Enum.each(&Target.release(target, &1))

      :ok
    end

    @doc "Returns the set of currently hidden base body regions."
    @spec hidden_regions(t()) :: MapSet.t(atom())
    def hidden_regions(%__MODULE__{slots: slots}) do
      Enum.reduce(slots, MapSet.new(), fn {_slot, entry}, acc ->
        Enum.reduce(entry.hides_regions, acc, &MapSet.put(&2, &1))
      end)
    end

    defp equip_resolved_items([], _body, _colors, _loader, _opts, character, _target, changes) do
      {:ok, character, changes}
    end

    defp equip_resolved_items(
           [%Item{} = item | rest],
           body,
           colors,
           loader,
           opts,
           character,
           target,
           changes
         ) do
      asset = Wardrobe.asset_for(item, body)

      case sync_single_item(character, target, item, asset, colors, loader, opts) do
        {:ok, next_char, item_changes} ->
          equip_resolved_items(
            rest,
            body,
            colors,
            loader,
            opts,
            next_char,
            target,
            changes ++ item_changes
          )

        {:error, reason} ->
          {:error, reason}
      end
    end

    defp sync_single_item(character, target, item, asset, colors, loader, opts) do
      case Map.get(character.slots, item.slot) do
        %{asset_key: ^asset, colors: ^colors} ->
          {:ok, character, []}

        _different ->
          with {:ok, %Gltf{} = doc} <- loader.(asset) do
            equip_item_doc(character, target, item, doc, asset, colors, opts)
          end
      end
    end

    defp equip_item_doc(character, target, %Item{kind: :skinned} = item, doc, asset, colors, opts) do
      equip_skinned(character, target, item.slot, doc,
        hides_regions: item.hides_regions,
        colors: colors,
        asset_key: asset,
        strict: Keyword.get(opts, :strict, true)
      )
    end

    defp equip_item_doc(character, target, %Item{kind: :socket} = item, doc, asset, colors, _opts) do
      socket = socket_name(item.socket)

      equip_socket(character, target, item.slot, doc, socket,
        offset: item.offset,
        hides_regions: item.hides_regions,
        colors: colors,
        asset_key: asset
      )
    end

    defp equip_item_doc(_character, _target, %Item{kind: kind}, _doc, _asset, _colors, _opts) do
      {:error, {:unsupported_3d_item_kind, kind}}
    end

    defp socket_name(name) when is_binary(name), do: name
    defp socket_name(name) when is_atom(name), do: Atom.to_string(name)

    defp build_pose_changes(character, sample, transforms, unroot, world_place) do
      moved? = world_place != character.place

      base_poses = base_pose_changes(character, sample, transforms, unroot)
      base_moves = if moved?, do: move_instances(character.base_instances, world_place), else: []

      slot_changes =
        Enum.flat_map(character.slots, fn {_slot, entry} ->
          slot_pose_changes(entry, character, sample, transforms, unroot, world_place, moved?)
        end)

      base_moves ++ base_poses ++ slot_changes
    end

    defp base_pose_changes(character, sample, transforms, unroot) do
      ids =
        (Map.keys(character.base_skins) ++ Map.keys(character.base_morphs))
        |> Enum.uniq()
        |> Enum.sort()

      for id <- ids,
          inst = Map.fetch!(character.base_instances, id),
          not inst.hidden do
        bones =
          case Map.fetch(character.base_skins, id) do
            {:ok, skin} -> Rig.bones(character.rig, transforms, skin, unroot)
            :error -> []
          end

        weights =
          resolve_morph_weights(Map.get(character.base_morphs, id), sample, character.morphs)

        {:pose, id, %Pose{bones: bones, weights: weights}}
      end
    end

    defp slot_pose_changes(
           %{kind: :skinned} = entry,
           character,
           sample,
           transforms,
           unroot,
           world_place,
           moved?
         ) do
      moves = if moved?, do: move_instances(entry.instances, world_place), else: []

      poses =
        entry.instances
        |> Map.keys()
        |> Enum.sort()
        |> Enum.map(fn id ->
          bones =
            case Map.fetch(entry.bindings, id) do
              {:ok, binding} -> Rig.bound_bones(binding, transforms, unroot)
              :error -> []
            end

          weights = resolve_morph_weights(Map.get(entry.morphs, id), sample, character.morphs)
          {:pose, id, %Pose{bones: bones, weights: weights}}
        end)

      moves ++ poses
    end

    defp slot_pose_changes(
           %{kind: :socket} = entry,
           _character,
           _sample,
           transforms,
           unroot,
           world_place,
           _moved?
         ) do
      local_transforms =
        if unroot == Skeleton.identity() do
          transforms
        else
          transforms
          |> Tuple.to_list()
          |> Enum.map(&Skeleton.concat(unroot, &1))
          |> List.to_tuple()
        end

      socket_instance_changes(entry, local_transforms, world_place)
    end

    defp socket_instance_changes(entry, transforms, world_place) do
      bone_mat = skeleton_to_mat4(elem(transforms, entry.bone))
      place_mat = Placement.matrix(world_place)
      offset_mat = Placement.matrix(entry.offset)

      socket_world =
        place_mat
        |> Placement.multiply(bone_mat)
        |> Placement.multiply(offset_mat)

      entry.instances
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(fn {id, inst} ->
        local_mat = Map.fetch!(entry.local_matrices, id)
        final_transform = socket_world |> Placement.multiply(local_mat) |> Placement.transform()
        {:instance, id, %{inst | transform: final_transform}}
      end)
    end

    defp move_instances(instances, world_place) do
      instances
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(fn {id, inst} -> {:instance, id, %{inst | transform: world_place}} end)
    end

    defp resolve_morph_weights(nil, _sample, _character_morphs), do: []

    defp resolve_morph_weights(
           %{node: node, defaults: defaults, target_names: target_names},
           sample,
           character_morphs
         ) do
      clip_weights = Map.get(sample.weights, node)

      base_weights =
        case clip_weights do
          nil ->
            defaults

          list ->
            list |> Kernel.++(Enum.drop(defaults, length(list))) |> Enum.take(length(defaults))
        end

      if map_size(character_morphs) == 0 or target_names == [] do
        base_weights
      else
        Enum.zip_with(base_weights, target_names, fn weight, name ->
          Map.get(character_morphs, name, weight)
        end)
      end
    end

    defp drop_slot(character, target, slot) do
      case Map.pop(character.slots, slot) do
        {nil, _slots} ->
          {character, []}

        {old_entry, rest_slots} ->
          Enum.each(old_entry.handles, &Target.release(target, &1))
          removals = old_entry.instances |> Map.keys() |> Enum.sort() |> Enum.map(&{:remove, &1})
          {%{character | slots: rest_slots}, removals}
      end
    end

    defp sync_regions(character) do
      covered = hidden_regions(character)

      hidden_ids =
        Enum.reduce(covered, MapSet.new(), fn region, acc ->
          character.regions
          |> Map.get(region, [])
          |> Enum.reduce(acc, &MapSet.put(&2, &1))
        end)

      {updated_instances, changes} =
        Enum.reduce(character.base_instances, {%{}, []}, fn {id, inst}, {acc_inst, acc_changes} ->
          want_hidden = MapSet.member?(hidden_ids, id)
          next_inst = %{inst | hidden: want_hidden}

          next_changes =
            if want_hidden != inst.hidden,
              do: [{:instance, id, next_inst} | acc_changes],
              else: acc_changes

          {Map.put(acc_inst, id, next_inst), next_changes}
        end)

      {%{character | base_instances: updated_instances}, Enum.reverse(changes)}
    end

    defp bind_all_skins(rig, gear_document, aliases, strict?) do
      used_skins =
        gear_document.instances
        |> Enum.map(& &1.skin)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()

      Enum.reduce_while(used_skins, {:ok, %{}}, fn skin_index, {:ok, acc} ->
        case Rig.bind_skin(rig, gear_document, skin_index, aliases: aliases, strict: strict?) do
          {:ok, binding} -> {:cont, {:ok, Map.put(acc, skin_index, binding)}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end

    defp resolve_bone(%__MODULE__{rig: rig, bone_map: bone_map}, bone_name) do
      candidates = [
        Map.get(bone_map, bone_name),
        Map.get(bone_map, "socket:" <> bone_name),
        bone_name
      ]

      Enum.find_value(candidates, {:error, {:unknown_bone, bone_name}}, fn
        nil ->
          nil

        name ->
          case Rig.bone_by_name(rig, name) do
            {:ok, index} -> {:ok, index}
            :error -> nil
          end
      end)
    end

    defp index_instances(changes) do
      Map.new(changes, fn {:instance, id, inst} -> {id, inst} end)
    end

    defp map_regions(document, first_id) do
      document
      |> Mannequin.regions()
      |> Map.new(fn {region, indices} -> {region, Enum.map(indices, &(&1 + first_id))} end)
    end

    defp index_morphs(document, morphs) do
      Map.new(morphs, fn {id, node, defaults} ->
        target_names =
          case Enum.find(document.instances, &(&1.node == node)) do
            %{mesh: mesh_idx} -> Enum.at(document.meshes, mesh_idx).target_names
            nil -> []
          end

        {id, %{node: node, defaults: defaults, target_names: target_names}}
      end)
    end

    defp normalize_offset(nil), do: %Transform{}
    defp normalize_offset(%Transform{} = transform), do: transform
    defp normalize_offset(opts) when is_list(opts), do: Transform.new(opts)

    defp skeleton_to_mat4({{a, b, c, tx}, {d, e, f, ty}, {g, h, i, tz}}) do
      {a, d, g, 0.0, b, e, h, 0.0, c, f, i, 0.0, tx, ty, tz, 1.0}
    end

    defp transform_to_skeleton(%Transform{position: position, rotation: rotation}) do
      Skeleton.transform(position, rotation)
    end
  end
end
