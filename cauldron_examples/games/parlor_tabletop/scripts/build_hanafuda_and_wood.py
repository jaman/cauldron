"""
Blender 5.2 headless script:
1. Re-exports letter_tile.glb with imachine maple_wood.png PBR wood texture.
2. Models a thick black-wrapped Japanese Hanafuda card (hanafuda_card.glb) and renders the
   5 Hanafuda Bright cards + traditional black-lacquer back to priv/assets/hanafuda/.
"""

import glob
import math
import os
import bmesh
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
BASE_DIR = os.path.dirname(SCRIPT_DIR)
ASSETS_DIR = os.path.join(BASE_DIR, "priv", "assets")
TEX_DIR = os.path.join(ASSETS_DIR, "textures")
HANA_FACES = os.path.join(ASSETS_DIR, "hanafuda_faces")
OUT_HANA = os.path.join(ASSETS_DIR, "hanafuda")
OUT_MODELS = os.path.join(ASSETS_DIR, "models")

os.makedirs(OUT_HANA, exist_ok=True)
os.makedirs(OUT_MODELS, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_beveled_box(name, sx, sy, sz, bevel_width, segments=4):
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(sx, sy, sz), verts=bm.verts)
    bmesh.ops.bevel(
        bm,
        geom=list(bm.edges) + list(bm.verts),
        offset=bevel_width,
        offset_type="OFFSET",
        segments=segments,
        profile=0.55,
        affect="EDGES",
        clamp_overlap=True,
    )
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    return obj


def setup_studio(scene):
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        metal_devs = [d for d in prefs.devices if d.type == "METAL"]
        if metal_devs:
            for d in metal_devs:
                d.use = True
            scene.cycles.device = "GPU"
    except Exception:
        scene.cycles.device = "CPU"

    scene.cycles.samples = 28
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 240
    scene.render.resolution_y = 360
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.exposure = 0.35

    world = bpy.data.worlds.new("HanaWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (1.0, 0.97, 0.92, 1.0)
    bg.inputs["Strength"].default_value = 0.72

    key_data = bpy.data.lights.new("KeyLight", type="AREA")
    key_data.energy = 135.0
    key_data.size = 4.5
    key_data.color = (1.0, 0.97, 0.91)
    key = bpy.data.objects.new("KeyLight", key_data)
    bpy.context.collection.objects.link(key)
    key.location = (-2.4, 2.8, 5.5)
    key.rotation_euler = (math.radians(-24), math.radians(-20), 0.0)

    rim_data = bpy.data.lights.new("RimLight", type="AREA")
    rim_data.energy = 68.0
    rim_data.size = 3.5
    rim_data.color = (1.0, 0.96, 0.88)
    rim = bpy.data.objects.new("RimLight", rim_data)
    bpy.context.collection.objects.link(rim)
    rim.location = (3.0, -2.0, 4.2)
    rim.rotation_euler = (math.radians(20), math.radians(32), 0.0)

    cam_data = bpy.data.cameras.new("HanaCam")
    cam_data.lens = 80.0
    cam = bpy.data.objects.new("HanaCam", cam_data)
    bpy.context.collection.objects.link(cam)
    cam.location = (0.36, -0.78, 8.15)
    cam.rotation_euler = (math.radians(5.4), math.radians(2.5), 0.0)
    scene.camera = cam


def export_selected_glb(objects, filepath):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format="GLB",
        use_selection=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
    )


def build_letter_tile_glb():
    clear_scene()
    w, h, d = 1.9, 1.9, 0.42
    tile = make_beveled_box("LetterTile", w, h, d, 0.11, segments=4)
    mesh = tile.data
    uv = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            v = mesh.vertices[mesh.loops[li].vertex_index].co
            uv.data[li].uv = ((v.x / w) + 0.5, (v.y / h) + 0.5)

    mat = bpy.data.materials.new("MapleWood")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    maple_path = os.path.join(TEX_DIR, "maple_wood.png")
    if os.path.exists(maple_path):
        img = bpy.data.images.load(maple_path)
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (0.76, 0.58, 0.34, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.28
    bsdf.inputs["Coat Weight"].default_value = 0.45
    bsdf.inputs["Coat Roughness"].default_value = 0.12
    tile.data.materials.append(mat)
    export_selected_glb([tile], os.path.join(OUT_MODELS, "letter_tile.glb"))


def build_hanafuda_cards():
    clear_scene()
    scene = bpy.context.scene
    setup_studio(scene)

    # Authentic thick Hanafuda card proportion: 32mm x 54mm x ~1.4mm (scaled up cleanly)
    w, h, d = 1.96, 3.02, 0.14
    bevel = 0.045
    card = make_beveled_box("HanafudaCard", w, h, d, bevel, segments=4)

    # Black lacquer back/wrap (kuro-ura)
    mat_back = bpy.data.materials.new("KuroUraLacquer")
    mat_back.use_nodes = True
    bbsdf = mat_back.node_tree.nodes["Principled BSDF"]
    bbsdf.inputs["Base Color"].default_value = (0.045, 0.042, 0.048, 1.0)
    bbsdf.inputs["Roughness"].default_value = 0.22
    bbsdf.inputs["Coat Weight"].default_value = 0.72
    bbsdf.inputs["Coat Roughness"].default_value = 0.08

    # Washi woodblock front face
    mat_face = bpy.data.materials.new("HanafudaFace")
    mat_face.use_nodes = True
    fnt = mat_face.node_tree
    fbsdf = fnt.nodes["Principled BSDF"]
    face_tex = fnt.nodes.new("ShaderNodeTexImage")
    face_tex.extension = "EXTEND"
    fnt.links.new(face_tex.outputs["Color"], fbsdf.inputs["Base Color"])
    fbsdf.inputs["Roughness"].default_value = 0.34
    fbsdf.inputs["Coat Weight"].default_value = 0.25
    fbsdf.inputs["Coat Roughness"].default_value = 0.18

    card.data.materials.append(mat_back)
    card.data.materials.append(mat_face)

    mesh = card.data
    uv = mesh.uv_layers.new(name="UVMap")
    face_w = w - bevel * 2.0
    face_h = h - bevel * 2.0
    z_top = d * 0.5 - 0.008
    for poly in mesh.polygons:
        is_front = poly.normal.z > 0.96 and poly.center.z > z_top
        poly.material_index = 1 if is_front else 0
        for li in poly.loop_indices:
            v = mesh.vertices[mesh.loops[li].vertex_index].co
            if is_front:
                u = (v.x / face_w) + 0.5
                vv = (v.y / face_h) + 0.5
                uv.data[li].uv = (max(0.0, min(1.0, u)), max(0.0, min(1.0, vv)))
            else:
                uv.data[li].uv = ((v.x / w) + 0.5, (v.y / h) + 0.5)

    faces = sorted(glob.glob(os.path.join(HANA_FACES, "*.png")))
    for idx, fp in enumerate(faces, 1):
        name = os.path.splitext(os.path.basename(fp))[0]
        img = bpy.data.images.load(fp, check_existing=True)
        face_tex.image = img
        if name == "month_8_bright":
            export_selected_glb([card], os.path.join(OUT_MODELS, "hanafuda_card.glb"))
        scene.render.filepath = os.path.join(OUT_HANA, f"{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[{idx}/{len(faces)}] Rendered hanafuda/{name}.png")

    # Render black-lacquer back
    card.rotation_euler = (0.0, math.pi, 0.0)
    scene.render.filepath = os.path.join(OUT_HANA, "back.png")
    bpy.ops.render.render(write_still=True)
    print("Rendered hanafuda/back.png and exported hanafuda_card.glb + letter_tile.glb")


if __name__ == "__main__":
    build_letter_tile_glb()
    build_hanafuda_cards()
