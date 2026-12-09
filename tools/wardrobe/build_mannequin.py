"""Generates Cauldron Golden Mannequin .glb starter bases (human_a, human_b).

Usage:
    /Applications/Blender.app/Contents/MacOS/blender --background \
        --python tools/wardrobe/build_mannequin.py -- --out assets/wardrobe
"""

import argparse
import math
import os
import sys
import bpy
import bmesh
from mathutils import Euler, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common


ARCHETYPES = {
    "human_a": {
        "height": 1.76,
        "shoulder_half": 0.21,
        "chest_rx": 0.175,
        "chest_ry": 0.115,
        "waist_rx": 0.135,
        "waist_ry": 0.095,
        "hip_rx": 0.155,
        "hip_ry": 0.108,
        "arm_r": 0.048,
        "forearm_r": 0.039,
        "thigh_r": 0.078,
        "calf_r": 0.052,
        "head_rx": 0.102,
        "head_ry": 0.112,
        "head_rz": 0.125,
    },
    "human_b": {
        "height": 1.68,
        "shoulder_half": 0.18,
        "chest_rx": 0.152,
        "chest_ry": 0.112,
        "waist_rx": 0.114,
        "waist_ry": 0.088,
        "hip_rx": 0.165,
        "hip_ry": 0.112,
        "arm_r": 0.041,
        "forearm_r": 0.033,
        "thigh_r": 0.074,
        "calf_r": 0.047,
        "head_rx": 0.096,
        "head_ry": 0.106,
        "head_rz": 0.120,
    },
}


def build_skeleton_spec(p):
    """Returns canonical VRM humanoid bones + rigid sockets in Blender space (+Z up, +Y forward)."""
    s = p["height"] / 1.76
    sh = p["shoulder_half"]

    hips_z = 0.94 * s
    spine_z = 1.06 * s
    chest_z = 1.22 * s
    upper_chest_z = 1.36 * s
    neck_z = 1.46 * s
    head_z = 1.54 * s
    crown_z = 1.76 * s

    shoulder_z = 1.40 * s
    elbow_z = 1.18 * s
    wrist_z = 0.96 * s
    hand_tip_z = 0.85 * s

    hip_x = p["hip_rx"] * 0.56
    upper_leg_z = 0.89 * s
    knee_z = 0.48 * s
    ankle_z = 0.09 * s

    arm_upper_x = p["chest_rx"] * 0.96
    elbow_x = arm_upper_x + 0.14 * s
    wrist_x = elbow_x + 0.13 * s
    hand_tip_x = wrist_x + 0.05 * s

    return [
        # (name, parent, head, tail, deform)
        ("hips", None, (0.0, 0.0, hips_z), (0.0, 0.0, spine_z), True),
        ("spine", "hips", (0.0, 0.0, spine_z), (0.0, 0.0, chest_z), True),
        ("chest", "spine", (0.0, 0.0, chest_z), (0.0, 0.0, upper_chest_z), True),
        ("upperChest", "chest", (0.0, 0.0, upper_chest_z), (0.0, 0.0, neck_z), True),
        ("neck", "upperChest", (0.0, 0.0, neck_z), (0.0, 0.0, head_z), True),
        ("head", "neck", (0.0, 0.0, head_z), (0.0, 0.0, crown_z), True),
        # Left arm (-X in Blender -> -X in glTF; character faces +Y Blender / -Z glTF)
        ("leftShoulder", "upperChest", (-0.05 * s, 0.0, shoulder_z), (-arm_upper_x, 0.0, shoulder_z - 0.01 * s), True),
        ("leftUpperArm", "leftShoulder", (-arm_upper_x, 0.0, shoulder_z - 0.01 * s), (-elbow_x, -0.02 * s, elbow_z), True),
        ("leftLowerArm", "leftUpperArm", (-elbow_x, -0.02 * s, elbow_z), (-wrist_x, 0.02 * s, wrist_z), True),
        ("leftHand", "leftLowerArm", (-wrist_x, 0.02 * s, wrist_z), (-hand_tip_x, 0.03 * s, hand_tip_z), True),
        # Right arm (+X)
        ("rightShoulder", "upperChest", (0.05 * s, 0.0, shoulder_z), (arm_upper_x, 0.0, shoulder_z - 0.01 * s), True),
        ("rightUpperArm", "rightShoulder", (arm_upper_x, 0.0, shoulder_z - 0.01 * s), (elbow_x, -0.02 * s, elbow_z), True),
        ("rightLowerArm", "rightUpperArm", (elbow_x, -0.02 * s, elbow_z), (wrist_x, 0.02 * s, wrist_z), True),
        ("rightHand", "rightLowerArm", (wrist_x, 0.02 * s, wrist_z), (hand_tip_x, 0.03 * s, hand_tip_z), True),
        # Left leg (-X)
        ("leftUpperLeg", "hips", (-hip_x, 0.0, upper_leg_z), (-hip_x * 0.96, 0.02 * s, knee_z), True),
        ("leftLowerLeg", "leftUpperLeg", (-hip_x * 0.96, 0.02 * s, knee_z), (-hip_x * 0.94, -0.02 * s, ankle_z), True),
        ("leftFoot", "leftLowerLeg", (-hip_x * 0.94, -0.02 * s, ankle_z), (-hip_x * 0.94, 0.13 * s, 0.03 * s), True),
        ("leftToes", "leftFoot", (-hip_x * 0.94, 0.13 * s, 0.03 * s), (-hip_x * 0.94, 0.21 * s, 0.02 * s), True),
        # Right leg (+X)
        ("rightUpperLeg", "hips", (hip_x, 0.0, upper_leg_z), (hip_x * 0.96, 0.02 * s, knee_z), True),
        ("rightLowerLeg", "rightUpperLeg", (hip_x * 0.96, 0.02 * s, knee_z), (hip_x * 0.94, -0.02 * s, ankle_z), True),
        ("rightFoot", "rightLowerLeg", (hip_x * 0.94, -0.02 * s, ankle_z), (hip_x * 0.94, 0.13 * s, 0.03 * s), True),
        ("rightToes", "rightFoot", (hip_x * 0.94, 0.13 * s, 0.03 * s), (hip_x * 0.94, 0.21 * s, 0.02 * s), True),
        # Dedicated rigid sockets (upright +Z axes in rest pose so props stand naturally)
        ("socket:main_hand", "rightHand", (wrist_x + 0.025 * s, 0.03 * s, wrist_z - 0.05 * s), (wrist_x + 0.025 * s, 0.03 * s, wrist_z + 0.05 * s), False),
        ("socket:off_hand", "leftHand", (-wrist_x - 0.025 * s, 0.03 * s, wrist_z - 0.04 * s), (-wrist_x - 0.025 * s, 0.03 * s, wrist_z + 0.06 * s), False),
        ("socket:head", "head", (0.0, 0.0, head_z + 0.11 * s), (0.0, 0.0, head_z + 0.21 * s), False),
        ("socket:back", "upperChest", (0.0, -p["chest_ry"] - 0.015, chest_z + 0.12 * s), (0.0, -p["chest_ry"] - 0.015, chest_z + 0.22 * s), False),
        ("socket:left_shoulder", "leftUpperArm", (-arm_upper_x - 0.01 * s, 0.0, shoulder_z + 0.01 * s), (-arm_upper_x - 0.01 * s, 0.0, shoulder_z + 0.09 * s), False),
        ("socket:right_shoulder", "rightUpperArm", (arm_upper_x + 0.01 * s, 0.0, shoulder_z + 0.01 * s), (arm_upper_x + 0.01 * s, 0.0, shoulder_z + 0.09 * s), False),
    ]


def create_armature(name, spec):
    arm_data = bpy.data.armatures.new(name)
    arm_obj = bpy.data.objects.new(name, arm_data)
    bpy.context.scene.collection.objects.link(arm_obj)
    common.select_only([arm_obj])
    bpy.ops.object.mode_set(mode="EDIT")

    edit_bones = {}
    for bone_name, parent_name, head, tail, deform in spec:
        eb = arm_data.edit_bones.new(bone_name)
        eb.head = Vector(head)
        eb.tail = Vector(tail)
        eb.use_deform = deform
        if parent_name is not None:
            eb.parent = edit_bones[parent_name]
        edit_bones[bone_name] = eb

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm_obj


def bone_points(arm_obj):
    return {
        b.name: (arm_obj.matrix_world @ b.head_local, arm_obj.matrix_world @ b.tail_local)
        for b in arm_obj.data.bones
    }


def build_region_meshes(arm_obj, p):
    """Builds all 10 clean hideable region:<name> meshes aligned to the skeleton."""
    s = p["height"] / 1.76
    pts = bone_points(arm_obj)
    skin_mat = common.make_material("skin", (0.86, 0.71, 0.59), metallic=0.0, roughness=0.72)

    regions = []

    # 1. region:head (with face morph targets)
    bm = bmesh.new()
    head_base, head_top = pts["head"]
    head_center = head_base.lerp(head_top, 0.48)
    common.add_uv_sphere(bm, head_center, (p["head_rx"], p["head_ry"], p["head_rz"]), u_segs=16, v_segs=12)
    # Stylized nose & ears
    common.add_cone(
        bm,
        head_center + Vector((0.0, p["head_ry"] * 0.96, -0.01 * s)),
        0.018 * s,
        0.004 * s,
        0.032 * s,
        segments=6,
        rot_euler=(-math.pi / 2, 0.0, 0.0),
    )
    for side in (-1.0, 1.0):
        common.add_uv_sphere(
            bm,
            head_center + Vector((side * p["head_rx"] * 0.96, -0.008 * s, -0.005 * s)),
            (0.018 * s, 0.022 * s, 0.034 * s),
            u_segs=8,
            v_segs=6,
        )
    head_obj = common.make_mesh_object("region:head", bm, material=skin_mat)
    add_head_morph_targets(head_obj, head_center, p, s)
    common.ensure_uvs(head_obj)
    common.assign_rigid_weight(head_obj, "head")
    common.bind_to_armature(head_obj, arm_obj)
    regions.append(head_obj)

    # 2. region:neck
    bm = bmesh.new()
    neck_a, neck_b = pts["neck"]
    common.add_loft(
        bm,
        [
            ((0.0, 0.0, neck_a.z - 0.02 * s), 0.062 * s, 0.058 * s),
            ((0.0, 0.0, (neck_a.z + neck_b.z) * 0.5), 0.054 * s, 0.052 * s),
            ((0.0, 0.0, neck_b.z + 0.015 * s), 0.056 * s, 0.054 * s),
        ],
        segments=12,
    )
    neck_obj = common.make_mesh_object("region:neck", bm, material=skin_mat)
    common.ensure_uvs(neck_obj)
    common.assign_smooth_capsule_weights(neck_obj, arm_obj, ["upperChest", "neck", "head"])
    common.bind_to_armature(neck_obj, arm_obj)
    regions.append(neck_obj)

    # 3. region:torso
    bm = bmesh.new()
    spine_a, _ = pts["spine"]
    chest_a, _ = pts["chest"]
    uchest_a, uchest_b = pts["upperChest"]
    common.add_loft(
        bm,
        [
            ((0.0, 0.0, spine_a.z - 0.01 * s), p["waist_rx"], p["waist_ry"]),
            ((0.0, 0.0, (spine_a.z + chest_a.z) * 0.5), p["waist_rx"] * 1.06, p["waist_ry"] * 1.04),
            ((0.0, 0.008 * s, chest_a.z), p["chest_rx"] * 0.96, p["chest_ry"] * 0.98),
            ((0.0, 0.012 * s, uchest_a.z), p["chest_rx"], p["chest_ry"]),
            ((0.0, 0.0, uchest_b.z - 0.02 * s), p["shoulder_half"] * 0.88, p["chest_ry"] * 0.82),
            ((0.0, 0.0, uchest_b.z + 0.005 * s), 0.075 * s, 0.065 * s),
        ],
        segments=16,
    )
    torso_obj = common.make_mesh_object("region:torso", bm, material=skin_mat)
    common.ensure_uvs(torso_obj)
    common.assign_smooth_capsule_weights(
        torso_obj, arm_obj, ["hips", "spine", "chest", "upperChest", "leftShoulder", "rightShoulder"]
    )
    common.bind_to_armature(torso_obj, arm_obj)
    regions.append(torso_obj)

    # 4. region:upper_arms
    bm = bmesh.new()
    for bone_name in ("leftUpperArm", "rightUpperArm"):
        a, b = pts[bone_name]
        r = p["arm_r"]
        common.add_limb_loft(bm, a, b, [r * 1.15, r * 1.04, r * 0.96, r * 0.88], segments=10)
    uarm_obj = common.make_mesh_object("region:upper_arms", bm, material=skin_mat)
    common.ensure_uvs(uarm_obj)
    common.assign_smooth_capsule_weights(
        uarm_obj,
        arm_obj,
        ["upperChest", "leftShoulder", "leftUpperArm", "leftLowerArm", "rightShoulder", "rightUpperArm", "rightLowerArm"],
    )
    common.bind_to_armature(uarm_obj, arm_obj)
    regions.append(uarm_obj)

    # 5. region:forearms
    bm = bmesh.new()
    for bone_name in ("leftLowerArm", "rightLowerArm"):
        a, b = pts[bone_name]
        r = p["forearm_r"]
        common.add_limb_loft(bm, a, b, [r * 1.12, r * 1.0, r * 0.86, r * 0.74], segments=10)
    farm_obj = common.make_mesh_object("region:forearms", bm, material=skin_mat)
    common.ensure_uvs(farm_obj)
    common.assign_smooth_capsule_weights(
        farm_obj, arm_obj, ["leftUpperArm", "leftLowerArm", "leftHand", "rightUpperArm", "rightLowerArm", "rightHand"]
    )
    common.bind_to_armature(farm_obj, arm_obj)
    regions.append(farm_obj)

    # 6. region:hands
    bm = bmesh.new()
    for bone_name in ("leftHand", "rightHand"):
        a, b = pts[bone_name]
        r = p["forearm_r"] * 0.85
        common.add_limb_loft(bm, a, b, [(r * 0.85, r * 0.65), (r * 1.08, r * 0.62), (r * 0.75, r * 0.45)], segments=8)
    hands_obj = common.make_mesh_object("region:hands", bm, material=skin_mat)
    common.ensure_uvs(hands_obj)
    common.assign_smooth_capsule_weights(hands_obj, arm_obj, ["leftLowerArm", "leftHand", "rightLowerArm", "rightHand"])
    common.bind_to_armature(hands_obj, arm_obj)
    regions.append(hands_obj)

    # 7. region:pelvis
    bm = bmesh.new()
    hips_a, hips_b = pts["hips"]
    leg_top_z = pts["leftUpperLeg"][0].z
    common.add_loft(
        bm,
        [
            ((0.0, 0.0, leg_top_z - 0.06 * s), p["hip_rx"] * 0.90, p["hip_ry"] * 0.92),
            ((0.0, 0.0, hips_a.z), p["hip_rx"], p["hip_ry"]),
            ((0.0, 0.0, hips_b.z), p["waist_rx"] * 1.02, p["waist_ry"] * 1.02),
        ],
        segments=16,
    )
    pelvis_obj = common.make_mesh_object("region:pelvis", bm, material=skin_mat)
    common.ensure_uvs(pelvis_obj)
    common.assign_smooth_capsule_weights(pelvis_obj, arm_obj, ["hips", "spine", "leftUpperLeg", "rightUpperLeg"])
    common.bind_to_armature(pelvis_obj, arm_obj)
    regions.append(pelvis_obj)

    # 8. region:thighs
    bm = bmesh.new()
    for bone_name in ("leftUpperLeg", "rightUpperLeg"):
        a, b = pts[bone_name]
        r = p["thigh_r"]
        common.add_limb_loft(bm, a, b, [r * 1.05, r * 0.98, r * 0.86, r * 0.74], segments=12)
    thighs_obj = common.make_mesh_object("region:thighs", bm, material=skin_mat)
    common.ensure_uvs(thighs_obj)
    common.assign_smooth_capsule_weights(
        thighs_obj, arm_obj, ["hips", "leftUpperLeg", "leftLowerLeg", "rightUpperLeg", "rightLowerLeg"]
    )
    common.bind_to_armature(thighs_obj, arm_obj)
    regions.append(thighs_obj)

    # 9. region:calves
    bm = bmesh.new()
    for bone_name in ("leftLowerLeg", "rightLowerLeg"):
        a, b = pts[bone_name]
        r = p["calf_r"]
        common.add_limb_loft(bm, a, b, [r * 1.08, r * 1.12, r * 0.90, r * 0.72], segments=12)
    calves_obj = common.make_mesh_object("region:calves", bm, material=skin_mat)
    common.ensure_uvs(calves_obj)
    common.assign_smooth_capsule_weights(
        calves_obj, arm_obj, ["leftUpperLeg", "leftLowerLeg", "leftFoot", "rightUpperLeg", "rightLowerLeg", "rightFoot"]
    )
    common.bind_to_armature(calves_obj, arm_obj)
    regions.append(calves_obj)

    # 10. region:feet (soles resting strictly on Z = 0.0)
    bm = bmesh.new()
    for side, foot_bone in ((-1.0, "leftFoot"), (1.0, "rightFoot")):
        ankle, ball = pts[foot_bone]
        cx = ankle.x
        common.add_box(bm, (cx, 0.045 * s, 0.042 * s), (0.092 * s, 0.215 * s, 0.084 * s))
    feet_obj = common.make_mesh_object("region:feet", bm, material=skin_mat)
    common.ensure_uvs(feet_obj)
    common.assign_smooth_capsule_weights(
        feet_obj, arm_obj, ["leftLowerLeg", "leftFoot", "leftToes", "rightLowerLeg", "rightFoot", "rightToes"]
    )
    common.bind_to_armature(feet_obj, arm_obj)
    regions.append(feet_obj)

    return regions


def add_head_morph_targets(head_obj, head_center, p, s):
    """Adds canonical face customization morph targets to region:head."""
    head_obj.shape_key_add(name="Basis", from_mix=False)

    jaw_key = head_obj.shape_key_add(name="jaw_width", from_mix=False)
    cheek_key = head_obj.shape_key_add(name="cheek_fullness", from_mix=False)
    ear_key = head_obj.shape_key_add(name="ear_point", from_mix=False)
    smile_key = head_obj.shape_key_add(name="smile", from_mix=False)

    for idx, v in enumerate(head_obj.data.vertices):
        co = v.co
        rel = co - head_center

        if rel.z < -0.02 * s:
            jaw_key.data[idx].co = Vector((co.x * 1.18, co.y, co.z))
        if abs(rel.z) < 0.045 * s and rel.y > 0.0:
            cheek_key.data[idx].co = Vector((co.x * 1.14, co.y + 0.008 * s, co.z))
        if abs(rel.x) > p["head_rx"] * 0.92:
            sign = 1.0 if rel.x > 0.0 else -1.0
            ear_key.data[idx].co = Vector((co.x + sign * 0.032 * s, co.y - 0.01 * s, co.z + 0.018 * s))
        if rel.y > p["head_ry"] * 0.65 and -0.075 * s < rel.z < -0.025 * s and abs(rel.x) > 0.02 * s:
            smile_key.data[idx].co = Vector((co.x * 1.06, co.y, co.z + 0.014 * s))


def key_pose_bones(arm_obj, action_name, frames_spec):
    """Creates a clean Blender 5.2 Action with rotation_quaternion keyframes on pose bones."""
    action = bpy.data.actions.new(name=action_name)
    arm_obj.animation_data_create()
    arm_obj.animation_data.action = action

    for pbone in arm_obj.pose.bones:
        pbone.rotation_mode = "QUATERNION"
        pbone.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pbone.location = (0.0, 0.0, 0.0)

    for frame, bone_eulers in frames_spec:
        bpy.context.scene.frame_set(frame)
        for pbone in arm_obj.pose.bones:
            euler = bone_eulers.get(pbone.name)
            if euler is not None:
                pbone.rotation_quaternion = Euler(euler, "XYZ").to_quaternion()
            else:
                pbone.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        for bone_name in set().union(*(spec.keys() for _, spec in frames_spec)):
            pbone = arm_obj.pose.bones.get(bone_name)
            if pbone is not None:
                pbone.keyframe_insert(data_path="rotation_quaternion", frame=frame)

    # Reset back to rest pose
    for pbone in arm_obj.pose.bones:
        pbone.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)

    action.use_fake_user = True
    return action


def add_starter_animations(arm_obj):
    bpy.context.scene.render.fps = 30
    key_pose_bones(
        arm_obj,
        "Idle",
        [
            (1, {"spine": (0.0, 0.0, 0.0), "chest": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0)}),
            (20, {"spine": (0.03, 0.0, 0.0), "chest": (-0.02, 0.0, 0.0), "head": (0.02, 0.0, 0.03)}),
            (40, {"spine": (0.0, 0.0, 0.0), "chest": (0.0, 0.0, 0.0), "head": (0.0, 0.0, 0.0)}),
        ],
    )
    key_pose_bones(
        arm_obj,
        "Walk",
        [
            (
                1,
                {
                    "leftUpperLeg": (0.45, 0.0, 0.0),
                    "leftLowerLeg": (-0.15, 0.0, 0.0),
                    "rightUpperLeg": (-0.40, 0.0, 0.0),
                    "rightLowerLeg": (-0.35, 0.0, 0.0),
                    "leftUpperArm": (-0.35, 0.0, 0.0),
                    "rightUpperArm": (0.35, 0.0, 0.0),
                    "spine": (0.05, 0.0, 0.06),
                },
            ),
            (
                16,
                {
                    "leftUpperLeg": (-0.40, 0.0, 0.0),
                    "leftLowerLeg": (-0.35, 0.0, 0.0),
                    "rightUpperLeg": (0.45, 0.0, 0.0),
                    "rightLowerLeg": (-0.15, 0.0, 0.0),
                    "leftUpperArm": (0.35, 0.0, 0.0),
                    "rightUpperArm": (-0.35, 0.0, 0.0),
                    "spine": (0.05, 0.0, -0.06),
                },
            ),
            (
                31,
                {
                    "leftUpperLeg": (0.45, 0.0, 0.0),
                    "leftLowerLeg": (-0.15, 0.0, 0.0),
                    "rightUpperLeg": (-0.40, 0.0, 0.0),
                    "rightLowerLeg": (-0.35, 0.0, 0.0),
                    "leftUpperArm": (-0.35, 0.0, 0.0),
                    "rightUpperArm": (0.35, 0.0, 0.0),
                    "spine": (0.05, 0.0, 0.06),
                },
            ),
        ],
    )
    key_pose_bones(
        arm_obj,
        "Swing",
        [
            (1, {"spine": (0.0, 0.0, -0.25), "rightUpperArm": (-1.1, 0.0, -0.3), "rightLowerArm": (-0.4, 0.0, 0.0)}),
            (10, {"spine": (0.08, 0.0, 0.35), "rightUpperArm": (0.7, 0.0, 0.4), "rightLowerArm": (-0.15, 0.0, 0.0)}),
            (20, {"spine": (0.0, 0.0, 0.0), "rightUpperArm": (0.0, 0.0, 0.0), "rightLowerArm": (0.0, 0.0, 0.0)}),
        ],
    )


def build_archetype(name, out_dir):
    common.reset_scene()
    params = ARCHETYPES[name]
    spec = build_skeleton_spec(params)
    arm_obj = create_armature(f"{name}_armature", spec)
    regions = build_region_meshes(arm_obj, params)
    add_starter_animations(arm_obj)

    out_path = os.path.join(out_dir, f"{name}.glb")
    common.export_glb([arm_obj] + regions, out_path, export_animations=True)
    tris = common.triangle_count(regions)
    print(f"[mannequin] built {out_path} ({len(spec)} bones, {len(regions)} regions, {tris} tris)")


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Build Cauldron Golden Mannequin GLB bases.")
    parser.add_argument("--out", required=True, help="Output directory for mannequin GLBs")
    parser.add_argument(
        "--archetypes",
        nargs="+",
        default=list(ARCHETYPES.keys()),
        choices=list(ARCHETYPES.keys()),
        help="Archetypes to build",
    )
    return parser.parse_args(argv)


def main():
    args = parse_args()
    for name in args.archetypes:
        build_archetype(name, args.out)


if __name__ == "__main__":
    main()
