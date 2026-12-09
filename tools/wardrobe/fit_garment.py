"""Tier B/C fitted garment weight-transfer, clearance, and multi-pose clipping QA tool.

Imports a Cauldron Golden Mannequin .glb and a raw garment mesh, enforces minimum surface
clearance using BVH nearest-surface projection, transfers vertex weights from the mannequin
(<= 4 influences, normalized), runs a 4-pose penetration QA check, and exports a clean .glb.

Usage:
    /Applications/Blender.app/Contents/MacOS/blender --background \
        --python tools/wardrobe/fit_garment.py -- \
        --mannequin assets/wardrobe/bases/human_a.glb \
        --garment raw_tunic.glb \
        --output fitted_tunic.glb \
        --clearance 0.005 \
        --qa-report qa_tunic.json
"""

import argparse
import json
import os
import sys
import bpy
from mathutils import Euler, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common


STRESS_POSES = {
    "rest": {},
    "walk_stride": {
        "leftUpperLeg": (0.48, 0.0, 0.0),
        "leftLowerLeg": (-0.18, 0.0, 0.0),
        "rightUpperLeg": (-0.42, 0.0, 0.0),
        "rightLowerLeg": (-0.38, 0.0, 0.0),
        "leftUpperArm": (-0.38, 0.0, 0.0),
        "rightUpperArm": (0.38, 0.0, 0.0),
        "spine": (0.06, 0.0, 0.08),
    },
    "squat": {
        "leftUpperLeg": (1.05, 0.0, 0.0),
        "leftLowerLeg": (-1.35, 0.0, 0.0),
        "rightUpperLeg": (1.05, 0.0, 0.0),
        "rightLowerLeg": (-1.35, 0.0, 0.0),
        "spine": (-0.22, 0.0, 0.0),
    },
    "arms_raised": {
        "leftUpperArm": (-0.15, -0.95, 0.0),
        "leftLowerArm": (-0.35, 0.0, 0.0),
        "rightUpperArm": (-0.15, 0.95, 0.0),
        "rightLowerArm": (-0.35, 0.0, 0.0),
        "chest": (-0.10, 0.0, 0.0),
    },
}


def import_file(path):
    before = set(bpy.context.scene.objects)
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        raise ValueError(f"Unsupported format: {ext}")
    return [obj for obj in bpy.context.scene.objects if obj not in before]


def build_joined_copy(name, mesh_objs):
    copies = []
    for obj in mesh_objs:
        dup = obj.copy()
        dup.data = obj.data.copy()
        bpy.context.scene.collection.objects.link(dup)
        world_mat = obj.matrix_world.copy()
        dup.parent = None
        dup.matrix_world = world_mat
        dup.modifiers.clear()
        copies.append(dup)

    common.select_only(copies)
    if len(copies) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    common.apply_all_transforms([joined])
    return joined


def enforce_clearance(garment_obj, mannequin_ref, clearance):
    if clearance <= 0.0:
        return 0
    depsgraph = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(mannequin_ref, depsgraph)
    world_mat = garment_obj.matrix_world
    inv_mat = world_mat.inverted()
    pushed = 0

    for v in garment_obj.data.vertices:
        wp = world_mat @ v.co
        loc, normal, _idx, dist = bvh.find_nearest(wp)
        if loc is None or dist > 0.06:
            continue
        signed = (wp - loc).dot(normal)
        if signed < clearance:
            new_wp = loc + normal * clearance
            v.co = inv_mat @ new_wp
            pushed += 1

    garment_obj.data.update()
    return pushed


def pose_armature(arm_obj, bone_eulers):
    for pbone in arm_obj.pose.bones:
        pbone.rotation_mode = "QUATERNION"
        euler = bone_eulers.get(pbone.name)
        if euler is not None:
            pbone.rotation_quaternion = Euler(euler, "XYZ").to_quaternion()
        else:
            pbone.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
    bpy.context.view_layer.update()


def measure_pose_penetration(garment_obj, mannequin_meshes, depth_tolerance=0.002):
    """Checks what fraction of garment vertices dip inside the posed mannequin surface."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    g_eval = garment_obj.evaluated_get(depsgraph)
    g_mesh = g_eval.to_mesh()
    g_world = g_eval.matrix_world

    bvhs = []
    for m_obj in mannequin_meshes:
        m_eval = m_obj.evaluated_get(depsgraph)
        bvhs.append((m_obj.name, m_eval.matrix_world, BVHTree.FromObject(m_eval, depsgraph)))

    total = len(g_mesh.vertices)
    penetrating = 0
    max_depth = 0.0

    for v in g_mesh.vertices:
        wp = g_world @ v.co
        worst_signed = float("inf")
        for _name, _mw, bvh in bvhs:
            loc, normal, _idx, dist = bvh.find_nearest(wp)
            if loc is None or dist > 0.05:
                continue
            signed = (wp - loc).dot(normal)
            if signed < worst_signed:
                worst_signed = signed
        if worst_signed < -depth_tolerance:
            penetrating += 1
            max_depth = max(max_depth, -worst_signed)

    g_eval.to_mesh_clear()
    pct = (penetrating / float(total) * 100.0) if total > 0 else 0.0
    return {
        "vertices": total,
        "penetrating_vertices": penetrating,
        "penetration_pct": round(pct, 2),
        "max_depth_mm": round(max_depth * 1000.0, 2),
    }


def fit_garment(mannequin_path, garment_path, output_path, clearance, max_tris, covered_regions, qa_report_path, max_pct):
    common.reset_scene()

    mannequin_objs = import_file(mannequin_path)
    arm_obj = next((o for o in mannequin_objs if o.type == "ARMATURE"), None)
    if arm_obj is None:
        raise RuntimeError(f"No armature found in mannequin {mannequin_path}")

    mannequin_meshes = [o for o in mannequin_objs if o.type == "MESH"]
    if not mannequin_meshes:
        raise RuntimeError(f"No meshes found in mannequin {mannequin_path}")

    # Clear imported animations so the garment GLB exports clean rest-pose skinning only
    if arm_obj.animation_data:
        arm_obj.animation_data_clear()
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)

    pose_armature(arm_obj, {})
    mannequin_ref = build_joined_copy("_mannequin_ref", mannequin_meshes)

    garment_objs = import_file(garment_path)
    g_meshes = [o for o in garment_objs if o.type == "MESH"]
    for obj in garment_objs:
        if obj.type != "MESH":
            bpy.data.objects.remove(obj, do_unlink=True)
    if not g_meshes:
        raise RuntimeError(f"No meshes found in garment {garment_path}")

    for obj in g_meshes:
        wm = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = wm
        obj.modifiers.clear()
        obj.vertex_groups.clear()

    common.select_only(g_meshes)
    if len(g_meshes) > 1:
        bpy.ops.object.join()
    garment_obj = bpy.context.view_layer.objects.active
    garment_obj.name = os.path.splitext(os.path.basename(output_path))[0]
    garment_obj.data.name = garment_obj.name
    common.apply_all_transforms([garment_obj])

    if max_tris and max_tris > 0:
        tris = common.triangle_count([garment_obj])
        if tris > max_tris:
            mod = garment_obj.modifiers.new(name="Decimate", type="DECIMATE")
            mod.ratio = max(0.05, min(1.0, max_tris / float(tris)))
            bpy.ops.object.modifier_apply(modifier=mod.name)

    pushed = enforce_clearance(garment_obj, mannequin_ref, clearance)
    common.transfer_weights_from_mannequin(mannequin_ref, garment_obj, arm_obj, max_influences=4)
    common.ensure_uvs(garment_obj)

    covered_names = {f"region:{r}" for r in covered_regions}
    qa_targets = [m for m in mannequin_meshes if m.name not in covered_names] or mannequin_meshes

    pose_results = {}
    for pose_name, eulers in STRESS_POSES.items():
        pose_armature(arm_obj, eulers)
        pose_results[pose_name] = measure_pose_penetration(garment_obj, qa_targets)

    pose_armature(arm_obj, {})
    bpy.data.objects.remove(mannequin_ref, do_unlink=True)
    common.export_glb([arm_obj, garment_obj], output_path, export_animations=False)

    worst_pct = max(r["penetration_pct"] for r in pose_results.values())
    report = {
        "mannequin": mannequin_path,
        "garment": garment_path,
        "output": output_path,
        "triangles": common.triangle_count([garment_obj]),
        "clearance_m": clearance,
        "vertices_pushed": pushed,
        "passed": worst_pct <= max_pct,
        "worst_penetration_pct": worst_pct,
        "poses": pose_results,
    }

    if qa_report_path:
        os.makedirs(os.path.dirname(os.path.abspath(qa_report_path)), exist_ok=True)
        with open(qa_report_path, "w", encoding="utf-8") as fh:
            json.dump(report, fh, indent=2)

    print(json.dumps(report))


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Fit and weight-transfer a garment to a Cauldron Golden Mannequin.")
    parser.add_argument("--mannequin", required=True, help="Golden Mannequin .glb path")
    parser.add_argument("--garment", required=True, help="Input garment mesh path")
    parser.add_argument("--output", required=True, help="Output fitted .glb path")
    parser.add_argument("--clearance", type=float, default=0.005, help="Minimum surface clearance in meters")
    parser.add_argument("--max-tris", type=int, default=0, help="Optional triangle cap")
    parser.add_argument("--covered-regions", nargs="*", default=[], help="Regions hidden by this garment")
    parser.add_argument("--qa-report", default=None, help="Optional JSON QA report path")
    parser.add_argument("--max-penetration-pct", type=float, default=5.0, help="QA pass threshold")
    return parser.parse_args(argv)


def main():
    args = parse_args()
    fit_garment(
        args.mannequin,
        args.garment,
        args.output,
        args.clearance,
        args.max_tris,
        args.covered_regions,
        args.qa_report,
        args.max_penetration_pct,
    )


if __name__ == "__main__":
    main()
