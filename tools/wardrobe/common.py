"""Shared Blender 5.2+ headless CPU utilities for Cauldron's Wardrobe asset pipeline."""

import math
import os
import bpy
import bmesh
from mathutils import Euler, Matrix, Vector


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_smooth(mesh, smooth=True):
    if len(mesh.polygons) > 0:
        mesh.polygons.foreach_set("use_smooth", [smooth] * len(mesh.polygons))
    mesh.update()


def make_material(name, base_color, metallic=0.0, roughness=0.75, emission=None):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is None:
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    if len(base_color) == 3:
        base_color = (*base_color, 1.0)
    bsdf.inputs["Base Color"].default_value = base_color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None and "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 1.0
    return mat


def assign_material(obj, mat):
    if len(obj.data.materials) == 0:
        obj.data.materials.append(mat)
    else:
        obj.data.materials[0] = mat


def select_only(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    if objs:
        bpy.context.view_layer.objects.active = objs[0]


def apply_all_transforms(objs):
    select_only(objs)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def make_mesh_object(name, bm, material=None, smooth=True, collection=None):
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    set_smooth(mesh, smooth=smooth)
    obj = bpy.data.objects.new(name, mesh)
    target = collection or bpy.context.scene.collection
    target.objects.link(obj)
    if material is not None:
        assign_material(obj, material)
    return obj


def add_loft(bm, rings, cap_bottom=True, cap_top=True, segments=12):
    """Creates a clean quad-loop tubular loft through rings of (center_vec3, rx, ry, tilt_x)."""
    created_rings = []
    for ring in rings:
        center = Vector(ring[0])
        rx = ring[1]
        ry = ring[2]
        tilt = ring[3] if len(ring) > 3 else 0.0
        rot = Matrix.Rotation(tilt, 3, "X")
        verts = []
        for i in range(segments):
            angle = (2.0 * math.pi * i) / segments
            local = Vector((math.cos(angle) * rx, math.sin(angle) * ry, 0.0))
            verts.append(bm.verts.new(center + rot @ local))
        created_rings.append(verts)

    for r_idx in range(len(created_rings) - 1):
        lower = created_rings[r_idx]
        upper = created_rings[r_idx + 1]
        for i in range(segments):
            nxt = (i + 1) % segments
            bm.faces.new((lower[i], lower[nxt], upper[nxt], upper[i]))

    if cap_bottom and created_rings:
        bm.faces.new(list(reversed(created_rings[0])))
    if cap_top and created_rings:
        bm.faces.new(created_rings[-1])

    return created_rings


def add_limb_loft(bm, start, end, radii, segments=10, cap_start=True, cap_end=True):
    """Builds a smooth segmented loft along the vector from start to end."""
    p0 = Vector(start)
    p1 = Vector(end)
    axis = p1 - p0
    length = axis.length
    if length < 1.0e-6:
        return []
    z_dir = axis.normalized()
    ref = Vector((0.0, 1.0, 0.0)) if abs(z_dir.y) < 0.9 else Vector((1.0, 0.0, 0.0))
    x_dir = ref.cross(z_dir).normalized()
    y_dir = z_dir.cross(x_dir).normalized()

    ring_count = len(radii)
    created = []
    for idx, spec in enumerate(radii):
        t = idx / max(1, ring_count - 1)
        center = p0.lerp(p1, t)
        if isinstance(spec, (tuple, list)):
            rx, ry = spec[0], spec[1]
        else:
            rx = ry = spec
        verts = []
        for s in range(segments):
            angle = (2.0 * math.pi * s) / segments
            offset = x_dir * (math.cos(angle) * rx) + y_dir * (math.sin(angle) * ry)
            verts.append(bm.verts.new(center + offset))
        created.append(verts)

    for r in range(ring_count - 1):
        lo = created[r]
        hi = created[r + 1]
        for s in range(segments):
            nxt = (s + 1) % segments
            bm.faces.new((lo[s], lo[nxt], hi[nxt], hi[s]))

    if cap_start and created:
        bm.faces.new(list(reversed(created[0])))
    if cap_end and created:
        bm.faces.new(created[-1])
    return created


def add_box(bm, center, size, rot_euler=(0.0, 0.0, 0.0)):
    sx, sy, sz = size
    mat = (
        Matrix.Translation(Vector(center))
        @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def add_uv_sphere(bm, center, radii, u_segs=14, v_segs=10):
    rx, ry, rz = radii
    mat = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((rx, ry, rz, 1.0))
    bmesh.ops.create_uvsphere(bm, u_segments=u_segs, v_segments=v_segs, radius=1.0, matrix=mat)


def add_cone(bm, center, r1, r2, depth, segments=12, rot_euler=(0.0, 0.0, 0.0)):
    mat = Matrix.Translation(Vector(center)) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=r1,
        radius2=r2,
        depth=depth,
        matrix=mat,
    )


def ensure_uvs(obj):
    """Generates clean box-projected UVs so every exported mesh has valid TEXCOORD_0."""
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_layer = mesh.uv_layers.active.data
    verts = mesh.vertices
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop_idx in poly.loop_indices:
            co = verts[mesh.loops[loop_idx].vertex_index].co
            if az >= ax and az >= ay:
                u, v = co.x, co.y
            elif ay >= ax:
                u, v = co.x, co.z
            else:
                u, v = co.y, co.z
            uv_layer[loop_idx].uv = (u * 0.5 + 0.5, v * 0.5 + 0.5)


def bind_to_armature(mesh_obj, arm_obj):
    mesh_obj.parent = arm_obj
    mod = mesh_obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm_obj
    return mod


def assign_rigid_weight(mesh_obj, bone_name):
    vg = mesh_obj.vertex_groups.get(bone_name) or mesh_obj.vertex_groups.new(name=bone_name)
    indices = [v.index for v in mesh_obj.data.vertices]
    if indices:
        vg.add(indices, 1.0, "REPLACE")


def assign_smooth_capsule_weights(mesh_obj, arm_obj, bone_names, power=3.0, max_influences=4):
    """Assigns smooth inverse-distance segment weights from bones, capped at 4 and normalized."""
    segments = []
    for name in bone_names:
        bone = arm_obj.data.bones.get(name)
        if bone is None:
            continue
        head = arm_obj.matrix_world @ bone.head_local
        tail = arm_obj.matrix_world @ bone.tail_local
        segments.append((name, head, tail))
        if mesh_obj.vertex_groups.get(name) is None:
            mesh_obj.vertex_groups.new(name=name)

    world_mat = mesh_obj.matrix_world
    for v in mesh_obj.data.vertices:
        p = world_mat @ v.co
        scored = []
        for name, a, b in segments:
            ab = b - a
            denom = ab.length_squared
            t = 0.0 if denom < 1.0e-8 else max(0.0, min(1.0, (p - a).dot(ab) / denom))
            closest = a + ab * t
            dist = max((p - closest).length, 0.004)
            scored.append((name, 1.0 / (dist ** power)))
        scored.sort(key=lambda pair: pair[1], reverse=True)
        top = scored[:max_influences]
        total = sum(w for _, w in top)
        if total > 0.0:
            for name, w in top:
                mesh_obj.vertex_groups[name].add([v.index], w / total, "REPLACE")


def transfer_weights_from_mannequin(source_mesh_obj, target_mesh_obj, arm_obj, max_influences=4):
    """Transfers vertex weights from a combined mannequin mesh onto a garment mesh."""
    for bone in arm_obj.data.bones:
        if target_mesh_obj.vertex_groups.get(bone.name) is None:
            target_mesh_obj.vertex_groups.new(name=bone.name)

    select_only([target_mesh_obj])
    mod = target_mesh_obj.modifiers.new(name="WeightTransfer", type="DATA_TRANSFER")
    mod.object = source_mesh_obj
    mod.use_vert_data = True
    mod.data_types_verts = {"VGROUP_WEIGHTS"}
    mod.vert_mapping = "POLYINTERP_NEAREST"
    bpy.ops.object.datalayout_transfer(modifier=mod.name)
    bpy.ops.object.modifier_apply(modifier=mod.name)

    limit_and_normalize_weights(target_mesh_obj, arm_obj=arm_obj, max_influences=max_influences)
    bind_to_armature(target_mesh_obj, arm_obj)


def limit_and_normalize_weights(mesh_obj, arm_obj=None, max_influences=4):
    """Enforces <= 4 bone weights per vertex, unit sum, and zero unweighted vertices."""
    vgroups = mesh_obj.vertex_groups
    deform_segments = []
    if arm_obj is not None:
        for bone in arm_obj.data.bones:
            if bone.use_deform and not bone.name.startswith("socket:"):
                deform_segments.append(
                    (bone.name, arm_obj.matrix_world @ bone.head_local, arm_obj.matrix_world @ bone.tail_local)
                )

    world_mat = mesh_obj.matrix_world
    for v in mesh_obj.data.vertices:
        pairs = [
            (g.group, g.weight)
            for g in v.groups
            if g.weight > 1.0e-5 and not vgroups[g.group].name.startswith("socket:")
        ]
        if not pairs:
            for g in list(v.groups):
                vgroups[g.group].remove([v.index])
            if deform_segments:
                p = world_mat @ v.co
                best_name = min(
                    deform_segments,
                    key=lambda seg: _point_segment_dist_sq(p, seg[1], seg[2]),
                )[0]
                vg = vgroups.get(best_name) or vgroups.new(name=best_name)
                vg.add([v.index], 1.0, "REPLACE")
            continue

        pairs.sort(key=lambda item: item[1], reverse=True)
        kept = pairs[:max_influences]
        kept_ids = {gid for gid, _ in kept}
        for g in list(v.groups):
            if g.group not in kept_ids:
                vgroups[g.group].remove([v.index])
        total = sum(w for _, w in kept)
        if total > 0.0:
            for gid, w in kept:
                vgroups[gid].add([v.index], w / total, "REPLACE")


def _point_segment_dist_sq(p, a, b):
    ab = b - a
    denom = ab.length_squared
    t = 0.0 if denom < 1.0e-8 else max(0.0, min(1.0, (p - a).dot(ab) / denom))
    return (p - (a + ab * t)).length_squared


def export_glb(objs, output_path, export_animations=False):
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
    select_only(objs)
    bpy.ops.export_scene.gltf(
        filepath=output_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_skins=True,
        export_def_bones=False,
        export_morph=True,
        export_morph_normal=True,
        export_animations=export_animations,
        export_animation_mode="ACTIONS" if export_animations else "ACTIVE_ACTIONS",
        export_nla_strips=False,
        export_draco_mesh_compression_enable=False,
    )


def triangle_count(objs):
    total = 0
    for obj in objs:
        if obj.type == "MESH":
            for poly in obj.data.polygons:
                total += max(0, len(poly.vertices) - 2)
    return total
