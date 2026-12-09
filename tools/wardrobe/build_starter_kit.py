"""Builds the Cauldron canned Wardrobe starter kit (Tier A rigid props + Tier B fitted gear).

Imports the generated Golden Mannequin bases (human_a.glb, human_b.glb), builds stylized
template silhouettes conformed to each mannequin via weight transfer, builds unisex rigid
socket props with canonical metric pivots, and writes assets/wardrobe/manifest.json.

Usage:
    /Applications/Blender.app/Contents/MacOS/blender --background \
        --python tools/wardrobe/build_starter_kit.py -- \
        --bases assets/wardrobe/bases \
        --out assets/wardrobe
"""

import argparse
import json
import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common
import build_mannequin


def load_mannequin_context(base_path):
    common.reset_scene()
    bpy.ops.import_scene.gltf(filepath=base_path)
    arm_obj = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
    if arm_obj.animation_data:
        arm_obj.animation_data_clear()
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    copies = []
    for obj in meshes:
        dup = obj.copy()
        dup.data = obj.data.copy()
        bpy.context.scene.collection.objects.link(dup)
        wm = obj.matrix_world.copy()
        dup.parent = None
        dup.matrix_world = wm
        dup.modifiers.clear()
        copies.append(dup)
    common.select_only(copies)
    bpy.ops.object.join()
    ref_mesh = bpy.context.view_layer.objects.active
    ref_mesh.name = "_mannequin_ref"
    common.apply_all_transforms([ref_mesh])
    return arm_obj, ref_mesh, build_mannequin.bone_points(arm_obj)


def export_fitted(arm_obj, ref_mesh, garment_obj, out_path):
    common.ensure_uvs(garment_obj)
    common.transfer_weights_from_mannequin(ref_mesh, garment_obj, arm_obj, max_influences=4)
    common.export_glb([arm_obj, garment_obj], out_path, export_animations=False)
    tris = common.triangle_count([garment_obj])
    bpy.data.objects.remove(garment_obj, do_unlink=True)
    return tris


def build_tunic(arm_obj, ref_mesh, pts, p, out_path):
    s = p["height"] / 1.76
    c = 0.014
    bm = bmesh.new()
    hips_z = pts["hips"][0].z
    spine_z = pts["spine"][0].z
    chest_z = pts["chest"][0].z
    uchest_z = pts["upperChest"][0].z
    neck_z = pts["neck"][0].z

    common.add_loft(
        bm,
        [
            ((0.0, 0.0, hips_z - 0.14 * s), p["hip_rx"] + 0.032, p["hip_ry"] + 0.028),
            ((0.0, 0.0, hips_z), p["hip_rx"] + 0.018, p["hip_ry"] + 0.016),
            ((0.0, 0.0, spine_z), p["waist_rx"] + c, p["waist_ry"] + c),
            ((0.0, 0.008 * s, chest_z), p["chest_rx"] + c, p["chest_ry"] + c),
            ((0.0, 0.010 * s, uchest_z), p["chest_rx"] + c + 0.004, p["chest_ry"] + c),
            ((0.0, 0.0, neck_z - 0.02 * s), p["shoulder_half"] * 0.92 + 0.012, p["chest_ry"] * 0.86 + c),
            ((0.0, 0.0, neck_z + 0.01 * s), 0.088 * s, 0.078 * s),
        ],
        cap_bottom=False,
        cap_top=False,
        segments=16,
    )
    # Long fitted sleeves covering upper arms + forearms seamlessly into gloves
    for upper, lower in (("leftUpperArm", "leftLowerArm"), ("rightUpperArm", "rightLowerArm")):
        a, elbow = pts[upper]
        _, wrist = pts[lower]
        r = p["arm_r"] + 0.013
        rf = p["forearm_r"] + 0.012
        shoulder_cap = a.lerp(Vector((0.0, 0.0, a.z)), 0.18)
        common.add_limb_loft(bm, shoulder_cap, elbow, [r * 1.24, r * 1.14, r * 1.06, r * 1.0], segments=10, cap_start=True, cap_end=False)
        common.add_limb_loft(bm, elbow, wrist, [rf * 1.18, rf * 1.06, rf * 0.96], segments=10, cap_start=False, cap_end=True)

    mat = common.make_material("dye_primary", (0.78, 0.24, 0.22), roughness=0.82)
    obj = common.make_mesh_object("tunic", bm, material=mat)
    return export_fitted(arm_obj, ref_mesh, obj, out_path)


def build_cuirass(arm_obj, ref_mesh, pts, p, out_path):
    s = p["height"] / 1.76
    c = 0.020
    bm = bmesh.new()
    spine_z = pts["spine"][0].z
    chest_z = pts["chest"][0].z
    uchest_z = pts["upperChest"][0].z
    neck_z = pts["neck"][0].z

    common.add_loft(
        bm,
        [
            ((0.0, 0.0, spine_z - 0.05 * s), p["waist_rx"] + 0.022, p["waist_ry"] + 0.018),
            ((0.0, 0.0, spine_z + 0.04 * s), p["waist_rx"] + 0.015, p["waist_ry"] + 0.015),
            ((0.0, 0.015 * s, chest_z), p["chest_rx"] + c, p["chest_ry"] + c + 0.010),
            ((0.0, 0.016 * s, uchest_z), p["chest_rx"] + c + 0.008, p["chest_ry"] + c + 0.006),
            ((0.0, 0.0, neck_z - 0.015 * s), p["shoulder_half"] * 0.90, p["chest_ry"] * 0.85 + 0.012),
        ],
        cap_bottom=True,
        cap_top=False,
        segments=16,
    )
    mat = common.make_material("steel", (0.72, 0.75, 0.80), metallic=0.82, roughness=0.32)
    obj = common.make_mesh_object("cuirass", bm, material=mat)
    return export_fitted(arm_obj, ref_mesh, obj, out_path)


def build_robe(arm_obj, ref_mesh, pts, p, out_path):
    s = p["height"] / 1.76
    c = 0.018
    bm = bmesh.new()
    knee_z = pts["leftUpperLeg"][1].z
    hips_z = pts["hips"][0].z
    spine_z = pts["spine"][0].z
    chest_z = pts["chest"][0].z
    neck_z = pts["neck"][0].z

    common.add_loft(
        bm,
        [
            ((0.0, 0.0, knee_z - 0.16 * s), p["hip_rx"] + 0.095, p["hip_ry"] + 0.085),
            ((0.0, 0.0, knee_z + 0.10 * s), p["hip_rx"] + 0.060, p["hip_ry"] + 0.055),
            ((0.0, 0.0, hips_z), p["hip_rx"] + 0.025, p["hip_ry"] + 0.022),
            ((0.0, 0.0, spine_z), p["waist_rx"] + c, p["waist_ry"] + c),
            ((0.0, 0.008 * s, chest_z), p["chest_rx"] + c, p["chest_ry"] + c),
            ((0.0, 0.0, neck_z - 0.02 * s), p["shoulder_half"] * 0.95, p["chest_ry"] * 0.88 + c),
            ((0.0, 0.0, neck_z + 0.02 * s), 0.095 * s, 0.085 * s),
        ],
        cap_bottom=False,
        cap_top=False,
        segments=16,
    )
    for upper, lower in (("leftUpperArm", "leftLowerArm"), ("rightUpperArm", "rightLowerArm")):
        a, elbow = pts[upper]
        _, wrist = pts[lower]
        r = p["arm_r"] + 0.018
        shoulder_cap = a.lerp(Vector((0.0, 0.0, a.z)), 0.18)
        common.add_limb_loft(bm, shoulder_cap, elbow, [r * 1.22, r * 1.14, r * 1.12], segments=10, cap_start=True, cap_end=False)
        common.add_limb_loft(bm, elbow, wrist, [r * 1.12, r * 1.25, r * 1.45], segments=10, cap_start=False, cap_end=False)

    mat = common.make_material("dye_primary", (0.22, 0.30, 0.68), roughness=0.85)
    obj = common.make_mesh_object("robe", bm, material=mat)
    return export_fitted(arm_obj, ref_mesh, obj, out_path)


def build_trousers(arm_obj, ref_mesh, pts, p, out_path):
    s = p["height"] / 1.76
    bm = bmesh.new()
    hips_a, hips_b = pts["hips"]
    leg_top_z = pts["leftUpperLeg"][0].z

    common.add_loft(
        bm,
        [
            ((0.0, 0.0, leg_top_z - 0.06 * s), p["hip_rx"] + 0.012, p["hip_ry"] + 0.012),
            ((0.0, 0.0, hips_a.z), p["hip_rx"] + 0.014, p["hip_ry"] + 0.014),
            ((0.0, 0.0, hips_b.z + 0.01 * s), p["waist_rx"] + 0.012, p["waist_ry"] + 0.012),
        ],
        segments=16,
    )
    for upper, lower in (("leftUpperLeg", "leftLowerLeg"), ("rightUpperLeg", "rightLowerLeg")):
        a, knee = pts[upper]
        _, ankle = pts[lower]
        rt = p["thigh_r"] + 0.012
        rc = p["calf_r"] + 0.012
        common.add_limb_loft(bm, a, knee, [rt * 1.06, rt * 0.98, rt * 0.88, rt * 0.80], segments=12, cap_start=True, cap_end=False)
        common.add_limb_loft(bm, knee, ankle, [rc * 1.16, rc * 1.14, rc * 0.98, rc * 0.86], segments=12, cap_start=False, cap_end=False)

    mat = common.make_material("dye_secondary", (0.28, 0.24, 0.20), roughness=0.85)
    obj = common.make_mesh_object("trousers", bm, material=mat)
    return export_fitted(arm_obj, ref_mesh, obj, out_path)


def build_boots(arm_obj, _ref_mesh, pts, p, out_path):
    s = p["height"] / 1.76
    mat = common.make_material("leather", (0.34, 0.20, 0.12), roughness=0.72)
    parts = []
    for lower, foot, toes in (
        ("leftLowerLeg", "leftFoot", "leftToes"),
        ("rightLowerLeg", "rightFoot", "rightToes"),
    ):
        bm = bmesh.new()
        knee, ankle = pts[lower]
        shaft_top = ankle.lerp(knee, 0.62)
        rc = p["calf_r"] + 0.015
        common.add_limb_loft(bm, ankle, shaft_top, [rc * 0.86, rc * 1.02, rc * 1.14, rc * 1.24], segments=12, cap_start=True, cap_end=True)
        cx = ankle.x
        common.add_box(bm, (cx, 0.048 * s, 0.052 * s), (0.112 * s, 0.245 * s, 0.104 * s))
        side_obj = common.make_mesh_object(f"boot_{foot}", bm, material=mat)
        common.ensure_uvs(side_obj)
        common.assign_smooth_capsule_weights(side_obj, arm_obj, [lower, foot, toes])
        parts.append(side_obj)

    common.select_only(parts)
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = "boots"
    obj.data.name = "boots"
    common.limit_and_normalize_weights(obj, arm_obj=arm_obj, max_influences=4)
    common.bind_to_armature(obj, arm_obj)
    common.export_glb([arm_obj, obj], out_path, export_animations=False)
    tris = common.triangle_count([obj])
    bpy.data.objects.remove(obj, do_unlink=True)
    return tris


def build_gloves(arm_obj, ref_mesh, pts, p, out_path):
    bm = bmesh.new()
    for lower, hand in (("leftLowerArm", "leftHand"), ("rightLowerArm", "rightHand")):
        elbow, wrist = pts[lower]
        _, tip = pts[hand]
        cuff_start = wrist.lerp(elbow, 0.55)
        rf = p["forearm_r"] + 0.011
        common.add_limb_loft(bm, cuff_start, wrist, [rf * 1.15, rf * 0.98, rf * 0.88], segments=10, cap_start=True, cap_end=False)
        common.add_limb_loft(bm, wrist, tip, [(rf * 0.95, rf * 0.72), (rf * 1.12, rf * 0.70), (rf * 0.82, rf * 0.52)], segments=8, cap_start=False, cap_end=True)

    mat = common.make_material("leather", (0.32, 0.20, 0.12), roughness=0.72)
    obj = common.make_mesh_object("gloves", bm, material=mat)
    return export_fitted(arm_obj, ref_mesh, obj, out_path)


def build_cloak(arm_obj, ref_mesh, pts, p, out_path):
    s = p["height"] / 1.76
    bm = bmesh.new()
    back_y = -(p["chest_ry"] + 0.035)
    neck_z = pts["neck"][0].z
    knee_z = pts["leftUpperLeg"][1].z

    rows = [
        (neck_z - 0.02 * s, p["shoulder_half"] * 0.85, back_y + 0.02),
        (pts["chest"][0].z, p["shoulder_half"] * 1.05, back_y - 0.01),
        (pts["hips"][0].z, p["shoulder_half"] * 1.25, back_y - 0.045),
        (knee_z + 0.08 * s, p["shoulder_half"] * 1.45, back_y - 0.08),
    ]
    thickness = 0.012
    cols = 6
    front_grid = []
    back_grid = []
    for z, half_w, y_base in rows:
        f_row = []
        b_row = []
        for i in range(cols):
            u = (i / float(cols - 1)) * 2.0 - 1.0
            x = u * half_w
            curve = (1.0 - u * u) * 0.025
            f_row.append(bm.verts.new((x, y_base - curve, z)))
            b_row.append(bm.verts.new((x, y_base - curve - thickness, z)))
        front_grid.append(f_row)
        back_grid.append(b_row)

    for r in range(len(rows) - 1):
        for c_i in range(cols - 1):
            bm.faces.new((front_grid[r][c_i], front_grid[r][c_i + 1], front_grid[r + 1][c_i + 1], front_grid[r + 1][c_i]))
            bm.faces.new((back_grid[r][c_i + 1], back_grid[r][c_i], back_grid[r + 1][c_i], back_grid[r + 1][c_i + 1]))

    mat = common.make_material("dye_primary", (0.58, 0.14, 0.16), roughness=0.85)
    obj = common.make_mesh_object("cloak", bm, material=mat)
    return export_fitted(arm_obj, ref_mesh, obj, out_path)


def build_hair_styles(arm_obj, pts, p, out_dir):
    results = {}
    s = p["height"] / 1.76
    head_base, head_top = pts["head"]
    hc = head_base.lerp(head_top, 0.52)
    hair_mat = common.make_material("hair", (0.28, 0.18, 0.11), roughness=0.78)

    # Short cap hair
    bm = bmesh.new()
    common.add_uv_sphere(bm, hc + Vector((0.0, -0.012 * s, 0.028 * s)), (p["head_rx"] + 0.014, p["head_ry"] + 0.014, p["head_rz"] * 0.88), u_segs=14, v_segs=10)
    short_obj = common.make_mesh_object("hair_short", bm, material=hair_mat)
    common.ensure_uvs(short_obj)
    common.assign_rigid_weight(short_obj, "head")
    common.bind_to_armature(short_obj, arm_obj)
    short_path = os.path.join(out_dir, "hair_short.glb")
    common.export_glb([arm_obj, short_obj], short_path, export_animations=False)
    results["hair_short"] = common.triangle_count([short_obj])
    bpy.data.objects.remove(short_obj, do_unlink=True)

    # Ponytail hair
    bm = bmesh.new()
    common.add_uv_sphere(bm, hc + Vector((0.0, -0.012 * s, 0.028 * s)), (p["head_rx"] + 0.014, p["head_ry"] + 0.014, p["head_rz"] * 0.88), u_segs=14, v_segs=10)
    tail_start = hc + Vector((0.0, -(p["head_ry"] + 0.015), 0.01 * s))
    tail_end = tail_start + Vector((0.0, -0.08 * s, -0.26 * s))
    common.add_limb_loft(bm, tail_start, tail_end, [0.026 * s, 0.044 * s, 0.036 * s, 0.016 * s], segments=10)
    pony_obj = common.make_mesh_object("hair_ponytail", bm, material=hair_mat)
    common.ensure_uvs(pony_obj)
    common.assign_rigid_weight(pony_obj, "head")
    common.bind_to_armature(pony_obj, arm_obj)
    pony_path = os.path.join(out_dir, "hair_ponytail.glb")
    common.export_glb([arm_obj, pony_obj], pony_path, export_animations=False)
    results["hair_ponytail"] = common.triangle_count([pony_obj])
    bpy.data.objects.remove(pony_obj, do_unlink=True)
    return results


def build_rigid_props(props_dir):
    """Builds Tier A unisex rigid socket props with exact Cauldron pivots."""
    stats = {}

    def emit(name, build_fn):
        common.reset_scene()
        objs = build_fn()
        for o in objs:
            common.ensure_uvs(o)
        common.select_only(objs)
        if len(objs) > 1:
            bpy.ops.object.join()
        root_obj = bpy.context.view_layer.objects.active
        root_obj.name = name
        root_obj.data.name = name
        common.apply_all_transforms([root_obj])
        out_path = os.path.join(props_dir, f"{name}.glb")
        common.export_glb([root_obj], out_path, export_animations=False)
        stats[name] = common.triangle_count([root_obj])

    # 1. iron_helm (pivot at socket:head skull center, visor faces +Y Blender / -Z glTF)
    def mk_helm():
        steel = common.make_material("steel", (0.72, 0.74, 0.78), metallic=0.85, roughness=0.30)
        trim = common.make_material("dye_trim", (0.82, 0.68, 0.28), metallic=0.7, roughness=0.35)
        bm = bmesh.new()
        common.add_cone(bm, (0.0, 0.0, 0.0), 0.156, 0.150, 0.25, segments=16)
        common.add_uv_sphere(bm, (0.0, 0.0, 0.105), (0.152, 0.154, 0.105), u_segs=16, v_segs=8)
        helm = common.make_mesh_object("helm_shell", bm, material=steel)
        bm2 = bmesh.new()
        common.add_box(bm2, (0.0, 0.152, 0.01), (0.024, 0.024, 0.18))
        common.add_box(bm2, (0.0, 0.152, 0.05), (0.19, 0.022, 0.024))
        visor = common.make_mesh_object("helm_visor", bm2, material=trim)
        return [helm, visor]

    # 2. wizard_hat (pivot at socket:head skull center; brim rests cleanly above brow)
    def mk_wizard_hat():
        cloth = common.make_material("dye_primary", (0.24, 0.20, 0.56), roughness=0.88)
        band = common.make_material("dye_trim", (0.85, 0.68, 0.22), metallic=0.4, roughness=0.45)
        bm = bmesh.new()
        common.add_cone(bm, (0.0, 0.0, 0.095), 0.25, 0.23, 0.022, segments=16)
        common.add_cone(bm, (0.0, -0.02, 0.295), 0.128, 0.012, 0.39, segments=14, rot_euler=(-0.18, 0.0, 0.0))
        hat = common.make_mesh_object("wizard_hat_body", bm, material=cloth)
        bm2 = bmesh.new()
        common.add_cone(bm2, (0.0, 0.0, 0.13), 0.134, 0.126, 0.045, segments=16)
        ribbon = common.make_mesh_object("wizard_hat_band", bm2, material=band)
        return [hat, ribbon]

    # 3. crown (pivot at socket:head skull center)
    def mk_crown():
        gold = common.make_material("dye_trim", (0.92, 0.76, 0.24), metallic=0.88, roughness=0.25)
        bm = bmesh.new()
        common.add_cone(bm, (0.0, 0.0, 0.115), 0.118, 0.124, 0.055, segments=16)
        for i in range(6):
            angle = (2.0 * math.pi * i) / 6.0
            common.add_cone(bm, (math.cos(angle) * 0.120, math.sin(angle) * 0.120, 0.17), 0.024, 0.004, 0.065, segments=6)
        return [common.make_mesh_object("crown", bm, material=gold)]

    # 4. longsword (grip at (0,0,0), blade along +Z Blender -> +Y glTF)
    def mk_longsword():
        steel = common.make_material("steel", (0.82, 0.85, 0.90), metallic=0.90, roughness=0.22)
        grip_mat = common.make_material("leather", (0.30, 0.18, 0.10), roughness=0.78)
        guard_mat = common.make_material("dye_trim", (0.85, 0.70, 0.28), metallic=0.75, roughness=0.32)

        bm_g = bmesh.new()
        common.add_cone(bm_g, (0.0, 0.0, 0.0), 0.018, 0.017, 0.20, segments=8)
        grip = common.make_mesh_object("sword_grip", bm_g, material=grip_mat)

        bm_h = bmesh.new()
        common.add_box(bm_h, (0.0, 0.0, 0.11), (0.20, 0.032, 0.028))
        common.add_uv_sphere(bm_h, (0.0, 0.0, -0.115), (0.028, 0.028, 0.028), u_segs=8, v_segs=6)
        guard = common.make_mesh_object("sword_guard", bm_h, material=guard_mat)

        bm_b = bmesh.new()
        common.add_loft(
            bm_b,
            [
                ((0.0, 0.0, 0.12), 0.036, 0.012),
                ((0.0, 0.0, 0.72), 0.028, 0.010),
                ((0.0, 0.0, 0.94), 0.004, 0.003),
            ],
            segments=4,
        )
        blade = common.make_mesh_object("sword_blade", bm_b, material=steel, smooth=False)
        return [grip, guard, blade]

    # 5. battleaxe
    def mk_battleaxe():
        wood = common.make_material("wood", (0.42, 0.26, 0.14), roughness=0.82)
        steel = common.make_material("steel", (0.76, 0.79, 0.84), metallic=0.88, roughness=0.28)
        bm_h = bmesh.new()
        common.add_cone(bm_h, (0.0, 0.0, 0.32), 0.020, 0.022, 0.92, segments=8)
        haft = common.make_mesh_object("axe_haft", bm_h, material=wood)
        bm_b = bmesh.new()
        common.add_box(bm_b, (0.0, 0.0, 0.68), (0.06, 0.06, 0.14))
        common.add_box(bm_b, (0.0, 0.12, 0.68), (0.022, 0.18, 0.24))
        common.add_box(bm_b, (0.0, -0.10, 0.68), (0.022, 0.14, 0.18))
        head = common.make_mesh_object("axe_head", bm_b, material=steel, smooth=False)
        return [haft, head]

    # 6. staff
    def mk_staff():
        wood = common.make_material("wood", (0.38, 0.23, 0.12), roughness=0.80)
        gem = common.make_material("dye_primary", (0.25, 0.72, 0.98), metallic=0.1, roughness=0.18, emission=(0.2, 0.65, 1.0))
        bm_s = bmesh.new()
        common.add_cone(bm_s, (0.0, 0.0, 0.05), 0.020, 0.025, 1.68, segments=8)
        shaft = common.make_mesh_object("staff_shaft", bm_s, material=wood)
        bm_o = bmesh.new()
        common.add_uv_sphere(bm_o, (0.0, 0.0, 0.94), (0.075, 0.075, 0.085), u_segs=12, v_segs=8)
        orb = common.make_mesh_object("staff_orb", bm_o, material=gem)
        return [shaft, orb]

    # 7. kite_shield (grip at (0,0,0), outer emblem faces +Y Blender -> -Z glTF forward)
    def mk_kite_shield():
        face_mat = common.make_material("dye_primary", (0.20, 0.36, 0.72), roughness=0.65)
        rim_mat = common.make_material("steel", (0.76, 0.78, 0.82), metallic=0.85, roughness=0.30)
        bm_f = bmesh.new()
        common.add_loft(
            bm_f,
            [
                ((0.0, 0.05, -0.38), 0.03, 0.022),
                ((0.0, 0.05, -0.12), 0.19, 0.026),
                ((0.0, 0.05, 0.22), 0.24, 0.026),
                ((0.0, 0.05, 0.32), 0.20, 0.022),
            ],
            segments=8,
        )
        body = common.make_mesh_object("shield_face", bm_f, material=face_mat, smooth=False)
        bm_b = bmesh.new()
        common.add_uv_sphere(bm_b, (0.0, 0.08, 0.05), (0.065, 0.035, 0.065), u_segs=10, v_segs=6)
        boss = common.make_mesh_object("shield_boss", bm_b, material=rim_mat)
        return [body, boss]

    # 8. pauldrons
    def mk_pauldron(sign):
        steel = common.make_material("steel", (0.74, 0.76, 0.80), metallic=0.85, roughness=0.30)
        bm = bmesh.new()
        common.add_uv_sphere(bm, (sign * 0.03, 0.0, 0.02), (0.115, 0.125, 0.095), u_segs=12, v_segs=8)
        return [common.make_mesh_object("pauldron", bm, material=steel)]

    emit("iron_helm", mk_helm)
    emit("wizard_hat", mk_wizard_hat)
    emit("crown", mk_crown)
    emit("longsword", mk_longsword)
    emit("battleaxe", mk_battleaxe)
    emit("staff", mk_staff)
    emit("kite_shield", mk_kite_shield)
    emit("pauldron_left", lambda: mk_pauldron(-1.0))
    emit("pauldron_right", lambda: mk_pauldron(1.0))
    return stats


def build_all(bases_dir, out_dir):
    fitted_dir = os.path.join(out_dir, "fitted")
    props_dir = os.path.join(out_dir, "props")
    os.makedirs(fitted_dir, exist_ok=True)
    os.makedirs(props_dir, exist_ok=True)

    fitted_builders = [
        ("tunic", "chest", ["torso", "upper_arms", "forearms"], build_tunic),
        ("cuirass", "chest", ["torso"], build_cuirass),
        ("robe", "chest", ["torso", "upper_arms", "forearms", "pelvis", "thighs"], build_robe),
        ("trousers", "legs", ["pelvis", "thighs", "calves"], build_trousers),
        ("boots", "feet", ["feet", "calves"], build_boots),
        ("gloves", "hands", ["hands"], build_gloves),
        ("cloak", "back", [], build_cloak),
    ]

    manifest_items = {}
    hair_done = False

    for body_id, params in build_mannequin.ARCHETYPES.items():
        base_path = os.path.join(bases_dir, f"{body_id}.glb")
        suffix = body_id.split("_")[-1]
        arm_obj, ref_mesh, pts = load_mannequin_context(base_path)

        for item_id, slot, hides, fn in fitted_builders:
            rel_path = f"fitted/{item_id}_{suffix}.glb"
            abs_path = os.path.join(out_dir, rel_path)
            tris = fn(arm_obj, ref_mesh, pts, params, abs_path)
            entry = manifest_items.setdefault(
                item_id,
                {
                    "id": item_id,
                    "slot": slot,
                    "kind": "skinned",
                    "hides_regions": hides,
                    "hides_slots": [],
                    "assets": {},
                    "triangles": {},
                },
            )
            entry["assets"][body_id] = rel_path
            entry["triangles"][body_id] = tris

        if not hair_done:
            hair_stats = build_hair_styles(arm_obj, pts, params, fitted_dir)
            for hair_id, tris in hair_stats.items():
                manifest_items[hair_id] = {
                    "id": hair_id,
                    "slot": "hair",
                    "kind": "skinned",
                    "hides_regions": [],
                    "hides_slots": [],
                    "asset": f"fitted/{hair_id}.glb",
                    "triangles": tris,
                }
            hair_done = True

    prop_specs = [
        ("iron_helm", "head", "socket:head", ["hair"]),
        ("wizard_hat", "head", "socket:head", []),
        ("crown", "head", "socket:head", []),
        ("longsword", "main_hand", "socket:main_hand", []),
        ("battleaxe", "main_hand", "socket:main_hand", []),
        ("staff", "main_hand", "socket:main_hand", []),
        ("kite_shield", "off_hand", "socket:off_hand", []),
        ("pauldron_left", "shoulders", "socket:left_shoulder", []),
        ("pauldron_right", "shoulders", "socket:right_shoulder", []),
    ]
    prop_stats = build_rigid_props(props_dir)
    for item_id, slot, socket, hides_slots in prop_specs:
        manifest_items[item_id] = {
            "id": item_id,
            "slot": slot,
            "kind": "socket",
            "socket": socket,
            "hides_regions": [],
            "hides_slots": hides_slots,
            "asset": f"props/{item_id}.glb",
            "triangles": prop_stats[item_id],
        }

    manifest = {
        "spec": "cauldron-wardrobe-1",
        "bases": {
            body_id: {
                "asset": f"bases/{body_id}.glb",
                "height_m": params["height"],
                "animations": ["Idle", "Walk", "Swing"],
                "morph_targets": ["jaw_width", "cheek_fullness", "ear_point", "smile"],
            }
            for body_id, params in build_mannequin.ARCHETYPES.items()
        },
        "items": manifest_items,
    }
    manifest_path = os.path.join(out_dir, "manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
    print(f"[starter_kit] wrote {manifest_path} ({len(manifest_items)} items)")


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Build Cauldron Wardrobe starter kit GLBs.")
    parser.add_argument("--bases", required=True, help="Directory containing human_a.glb / human_b.glb")
    parser.add_argument("--out", required=True, help="Output root directory for starter kit")
    return parser.parse_args(argv)


def main():
    args = parse_args()
    build_all(args.bases, args.out)


if __name__ == "__main__":
    main()
