"""Tier A rigid socket prop normalizer for Cauldron's Wardrobe pipeline.

Takes any .glb, .gltf, .obj, or .fbx prop, aligns its scale to metric height, places
its pivot according to Cauldron's rigid-socket convention, optionally decimates to a
triangle budget, applies all transforms, and exports an uncompressed glTF 2.0 .glb.

Usage:
    /Applications/Blender.app/Contents/MacOS/blender --background \
        --python tools/wardrobe/normalize_prop.py -- \
        --input raw_sword.glb --output norm_sword.glb --kind weapon --height 1.05
"""

import argparse
import json
import math
import os
import sys
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common


DEFAULT_HEIGHTS = {
    "weapon": 1.05,
    "staff": 1.75,
    "shield": 0.72,
    "helm": 0.28,
    "hat": 0.34,
    "pauldron": 0.24,
    "backpack": 0.45,
    "prop": 0.50,
}

# Relative Z pivot inside bounding box [min_z, max_z] for each prop kind.
PIVOT_Z_FRACTIONS = {
    "weapon": 0.18,    # grip near pommel/hilt
    "staff": 0.52,     # center-hand grip
    "shield": 0.50,    # forearm handle center
    "helm": 0.42,      # head/brow center
    "hat": 0.12,       # brim resting on crown
    "pauldron": 0.50,  # deltoid cap center
    "backpack": 0.50,  # back strap center
    "prop": 0.0,       # bottom center
}


def import_asset(path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        raise ValueError(f"Unsupported input format: {ext}")


def world_bounds(mesh_objs):
    min_v = Vector((float("inf"), float("inf"), float("inf")))
    max_v = Vector((float("-inf"), float("-inf"), float("-inf")))
    for obj in mesh_objs:
        for corner in obj.bound_box:
            wc = obj.matrix_world @ Vector(corner)
            min_v.x = min(min_v.x, wc.x)
            min_v.y = min(min_v.y, wc.y)
            min_v.z = min(min_v.z, wc.z)
            max_v.x = max(max_v.x, wc.x)
            max_v.y = max(max_v.y, wc.y)
            max_v.z = max(max_v.z, wc.z)
    return min_v, max_v


def decimate_if_needed(obj, max_tris):
    if not max_tris or max_tris <= 0:
        return
    current = common.triangle_count([obj])
    if current <= max_tris:
        return
    ratio = max(0.05, min(1.0, max_tris / float(current)))
    common.select_only([obj])
    mod = obj.modifiers.new(name="Decimate", type="DECIMATE")
    mod.ratio = ratio
    bpy.ops.object.modifier_apply(modifier=mod.name)


def normalize_prop(input_path, output_path, kind, height, max_tris, rotate_z_deg, name):
    common.reset_scene()
    import_asset(input_path)

    mesh_objs = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    if not mesh_objs:
        raise RuntimeError(f"No mesh objects found in {input_path}")

    # Clear parenting while preserving world transforms, remove armatures/empties
    for obj in list(bpy.context.scene.objects):
        if obj.type == "MESH":
            world_mat = obj.matrix_world.copy()
            obj.parent = None
            obj.matrix_world = world_mat
            obj.modifiers.clear()
        else:
            bpy.data.objects.remove(obj, do_unlink=True)

    common.select_only(mesh_objs)
    if len(mesh_objs) > 1:
        bpy.ops.object.join()
    prop_obj = bpy.context.view_layer.objects.active
    prop_obj.name = name or os.path.splitext(os.path.basename(output_path))[0]
    prop_obj.data.name = prop_obj.name

    common.apply_all_transforms([prop_obj])

    if abs(rotate_z_deg) > 1.0e-5:
        prop_obj.rotation_euler = (0.0, 0.0, math.radians(rotate_z_deg))
        common.apply_all_transforms([prop_obj])

    min_v, max_v = world_bounds([prop_obj])
    dims = max_v - min_v
    longest = max(dims.x, dims.y, dims.z)
    if longest < 1.0e-6:
        raise RuntimeError(f"Degenerate zero-size mesh in {input_path}")

    # Weapons/staves align along +Z (which becomes +Y in glTF)
    if kind in ("weapon", "staff") and dims.z < max(dims.x, dims.y):
        if dims.x >= dims.y:
            prop_obj.rotation_euler = (0.0, math.pi / 2.0, 0.0)
        else:
            prop_obj.rotation_euler = (math.pi / 2.0, 0.0, 0.0)
        common.apply_all_transforms([prop_obj])
        min_v, max_v = world_bounds([prop_obj])
        dims = max_v - min_v

    target_h = height if height is not None else DEFAULT_HEIGHTS[kind]
    current_h = max(dims.z, 1.0e-6)
    scale_factor = target_h / current_h
    prop_obj.scale = (scale_factor, scale_factor, scale_factor)
    common.apply_all_transforms([prop_obj])

    min_v, max_v = world_bounds([prop_obj])
    pivot_z = min_v.z + (max_v.z - min_v.z) * PIVOT_Z_FRACTIONS[kind]
    pivot_y = max_v.y if kind == "shield" else (min_v.y + max_v.y) * 0.5
    pivot = Vector(((min_v.x + max_v.x) * 0.5, pivot_y, pivot_z))

    prop_obj.data.transform(Matrix.Translation(-pivot))
    prop_obj.data.update()

    decimate_if_needed(prop_obj, max_tris)
    common.ensure_uvs(prop_obj)
    common.export_glb([prop_obj], output_path, export_animations=False)

    final_min, final_max = world_bounds([prop_obj])
    report = {
        "input": input_path,
        "output": output_path,
        "kind": kind,
        "triangles": common.triangle_count([prop_obj]),
        "bounds_blender_m": {
            "min": [round(final_min.x, 4), round(final_min.y, 4), round(final_min.z, 4)],
            "max": [round(final_max.x, 4), round(final_max.y, 4), round(final_max.z, 4)],
        },
    }
    print(json.dumps(report))


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Normalize a Tier A rigid prop GLB for Cauldron.")
    parser.add_argument("--input", required=True, help="Input mesh path (.glb/.gltf/.obj/.fbx)")
    parser.add_argument("--output", required=True, help="Output .glb path")
    parser.add_argument(
        "--kind",
        default="prop",
        choices=list(DEFAULT_HEIGHTS.keys()),
        help="Prop archetype controlling default height and pivot placement",
    )
    parser.add_argument("--height", type=float, default=None, help="Target metric height in meters")
    parser.add_argument("--max-tris", type=int, default=0, help="Optional triangle cap for decimation")
    parser.add_argument("--rotate-z", type=float, default=0.0, help="Pre-rotation around Blender Z in degrees")
    parser.add_argument("--name", default=None, help="Optional exported mesh/node name")
    return parser.parse_args(argv)


def main():
    args = parse_args()
    normalize_prop(
        args.input,
        args.output,
        args.kind,
        args.height,
        args.max_tris,
        args.rotate_z,
        args.name,
    )


if __name__ == "__main__":
    main()
