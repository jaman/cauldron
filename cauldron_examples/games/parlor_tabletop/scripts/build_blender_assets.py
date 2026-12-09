"""
Blender 5.2 headless script:
1. Models a beveled, two-tone 3D Japanese Riichi Mahjong tile (warm ivory body + jade-green
   backing shell, UV-mapped front face with carved bump relief), a beveled wooden letter tile,
   and a rounded playing card, exporting GLB models to priv/assets/models/.
2. Batch-renders all 34 Mahjong tiles + tile back as studio-lit RGBA PNGs to
   priv/assets/mahjong/.
"""

import glob
import math
import os
import bmesh
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
BASE_DIR = os.path.dirname(SCRIPT_DIR)
ASSETS_DIR = os.path.join(BASE_DIR, "priv", "assets")
FACES_DIR = os.path.join(ASSETS_DIR, "mahjong_faces")
TEX_DIR = os.path.join(ASSETS_DIR, "textures")
OUT_MAHJONG = os.path.join(ASSETS_DIR, "mahjong")
OUT_MODELS = os.path.join(ASSETS_DIR, "models")

os.makedirs(OUT_MAHJONG, exist_ok=True)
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


def make_mahjong_tile_object():
    # Two-part beveled Mahjong tile: ivory body (front 64%) + jade back shell (rear 36%)
    # Tile dimensions: X=2.0 (width), Y=2.72 (height), Z=1.34 (depth)
    w, h, d_ivory, d_jade = 2.0, 2.72, 0.86, 0.48
    bevel = 0.14

    ivory = make_beveled_box("MahjongIvory", w, h, d_ivory, bevel, segments=5)
    ivory.location = (0.0, 0.0, d_jade * 0.46)

    jade = make_beveled_box("MahjongJade", w * 0.996, h * 0.996, d_jade, bevel * 0.85, segments=4)
    jade.location = (0.0, 0.0, -d_ivory * 0.46)

    # Create materials
    mat_ivory_body = bpy.data.materials.new("IvoryBody")
    mat_ivory_body.use_nodes = True
    nt = mat_ivory_body.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    ivory_img = bpy.data.images.load(os.path.join(TEX_DIR, "ivory_texture.png"))
    tex_node = nt.nodes.new("ShaderNodeTexImage")
    tex_node.image = ivory_img
    nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.14
    bsdf.inputs["Coat Weight"].default_value = 0.85
    bsdf.inputs["Coat Roughness"].default_value = 0.05
    if "Subsurface Weight" in bsdf.inputs:
        bsdf.inputs["Subsurface Weight"].default_value = 0.18
        bsdf.inputs["Subsurface Scale"].default_value = 0.06

    mat_face = bpy.data.materials.new("IvoryFace")
    mat_face.use_nodes = True
    fnt = mat_face.node_tree
    fbsdf = fnt.nodes["Principled BSDF"]
    face_albedo = fnt.nodes.new("ShaderNodeTexImage")
    face_albedo.name = "FaceAlbedo"
    face_albedo.extension = "EXTEND"
    face_bump_img = fnt.nodes.new("ShaderNodeTexImage")
    face_bump_img.name = "FaceBumpImg"
    face_bump_img.extension = "EXTEND"
    bump = fnt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.65
    bump.inputs["Distance"].default_value = 0.032

    fnt.links.new(face_albedo.outputs["Color"], fbsdf.inputs["Base Color"])
    fnt.links.new(face_bump_img.outputs["Color"], bump.inputs["Height"])
    fnt.links.new(bump.outputs["Normal"], fbsdf.inputs["Normal"])
    fbsdf.inputs["Roughness"].default_value = 0.13
    fbsdf.inputs["Coat Weight"].default_value = 0.85
    fbsdf.inputs["Coat Roughness"].default_value = 0.05
    if "Subsurface Weight" in fbsdf.inputs:
        fbsdf.inputs["Subsurface Weight"].default_value = 0.14
        fbsdf.inputs["Subsurface Scale"].default_value = 0.04

    mat_jade = bpy.data.materials.new("JadeBack")
    mat_jade.use_nodes = True
    jnt = mat_jade.node_tree
    jbsdf = jnt.nodes["Principled BSDF"]
    jade_path = os.path.join(TEX_DIR, "jade_back.png")
    if os.path.exists(jade_path):
        jimg = bpy.data.images.load(jade_path)
        jtex = jnt.nodes.new("ShaderNodeTexImage")
        jtex.image = jimg
        jnt.links.new(jtex.outputs["Color"], jbsdf.inputs["Base Color"])
    else:
        jbsdf.inputs["Base Color"].default_value = (0.09, 0.38, 0.24, 1.0)
    jbsdf.inputs["Roughness"].default_value = 0.14
    jbsdf.inputs["Coat Weight"].default_value = 0.85
    jbsdf.inputs["Coat Roughness"].default_value = 0.05

    ivory.data.materials.append(mat_ivory_body)
    ivory.data.materials.append(mat_face)
    jade.data.materials.append(mat_jade)

    # Assign flat front face polygons (+Z) to IvoryFace and planar-project UVs [0..1]
    mesh = ivory.data
    uv_layer = mesh.uv_layers.new(name="UVMap")
    face_w = w - bevel * 2.0
    face_h = h - bevel * 2.0
    z_top = d_ivory * 0.5 - 0.015

    for poly in mesh.polygons:
        is_front = poly.normal.z > 0.96 and poly.center.z > z_top
        poly.material_index = 1 if is_front else 0
        for li in poly.loop_indices:
            v = mesh.vertices[mesh.loops[li].vertex_index].co
            if is_front:
                u = (v.x / face_w) + 0.5
                vv = (v.y / face_h) + 0.5
                uv_layer.data[li].uv = (max(0.0, min(1.0, u)), max(0.0, min(1.0, vv)))
            else:
                uv_layer.data[li].uv = ((v.x / w) + 0.5, (v.y / h) + 0.5)

    jmesh = jade.data
    juv = jmesh.uv_layers.new(name="UVMap")
    for poly in jmesh.polygons:
        for li in poly.loop_indices:
            v = jmesh.vertices[jmesh.loops[li].vertex_index].co
            juv.data[li].uv = ((v.x / w) + 0.5, (v.y / h) + 0.5)

    # Parent under root empty for clean rotation/export
    root = bpy.data.objects.new("MahjongTileRoot", None)
    bpy.context.collection.objects.link(root)
    ivory.parent = root
    jade.parent = root
    return root, ivory, jade, face_albedo, face_bump_img


def setup_studio(scene):
    # Use Cycles with CPU + OpenImageDenoise (or Metal if available) for crisp ivory PBR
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
    scene.render.resolution_x = 220
    scene.render.resolution_y = 300
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.exposure = 0.45

    # Warm museum studio world fill
    world = bpy.data.worlds.new("StudioWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (1.0, 0.96, 0.89, 1.0)
    bg.inputs["Strength"].default_value = 0.78

    # Warm overhead-left key softbox
    key_data = bpy.data.lights.new("KeyLight", type="AREA")
    key_data.energy = 145.0
    key_data.size = 4.6
    key_data.color = (1.0, 0.96, 0.88)
    key = bpy.data.objects.new("KeyLight", key_data)
    bpy.context.collection.objects.link(key)
    key.location = (-2.6, 3.1, 5.4)
    key.rotation_euler = (math.radians(-26), math.radians(-22), math.radians(-16))

    # Warm ivory rim light catching the beveled top/right edge and jade shell
    rim_data = bpy.data.lights.new("RimLight", type="AREA")
    rim_data.energy = 82.0
    rim_data.size = 3.8
    rim_data.color = (1.0, 0.98, 0.93)
    rim = bpy.data.objects.new("RimLight", rim_data)
    bpy.context.collection.objects.link(rim)
    rim.location = (3.6, -1.9, 3.6)
    rim.rotation_euler = (math.radians(22), math.radians(40), math.radians(15))

    # Gentle warm bottom bounce fill illuminating the jade underside bevel
    fill_data = bpy.data.lights.new("FillLight", type="AREA")
    fill_data.energy = 48.0
    fill_data.size = 5.0
    fill_data.color = (1.0, 0.95, 0.85)
    fill = bpy.data.objects.new("FillLight", fill_data)
    bpy.context.collection.objects.link(fill)
    fill.location = (0.5, -3.6, 3.4)
    fill.rotation_euler = (math.radians(42), 0.0, 0.0)

    # Studio macro camera: dead-upright framing with slight elevation tilt showing ivory + emerald jade 3D lip
    cam_data = bpy.data.cameras.new("TileCam")
    cam_data.lens = 80.0
    cam = bpy.data.objects.new("TileCam", cam_data)
    bpy.context.collection.objects.link(cam)
    cam.location = (0.62, -1.32, 8.10)
    cam.rotation_euler = (math.radians(9.2), math.radians(4.4), 0.0)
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


def build_extra_glbs():
    # Wooden Lettercraft tile GLB
    clear_scene()
    tile = make_beveled_box("LetterTile", 1.0, 1.0, 0.24, 0.06, segments=4)
    mat = bpy.data.materials.new("MapleWood")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.76, 0.56, 0.34, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.42
    bsdf.inputs["Coat Weight"].default_value = 0.25
    tile.data.materials.append(mat)
    export_selected_glb([tile], os.path.join(OUT_MODELS, "letter_tile.glb"))

    # Playing Card GLB with filigree card back texture
    clear_scene()
    card = make_beveled_box("PlayingCard", 0.9, 1.26, 0.022, 0.01, segments=2)
    cmat = bpy.data.materials.new("CardFiligree")
    cmat.use_nodes = True
    cnt = cmat.node_tree
    cbsdf = cnt.nodes["Principled BSDF"]
    back_path = os.path.join(TEX_DIR, "card_back_filigree.png")
    if os.path.exists(back_path):
        cimg = bpy.data.images.load(back_path)
        ctex = cnt.nodes.new("ShaderNodeTexImage")
        ctex.image = cimg
        cnt.links.new(ctex.outputs["Color"], cbsdf.inputs["Base Color"])
    cbsdf.inputs["Roughness"].default_value = 0.35
    card.data.materials.append(cmat)
    export_selected_glb([card], os.path.join(OUT_MODELS, "playing_card.glb"))


def main():
    clear_scene()
    scene = bpy.context.scene
    setup_studio(scene)
    root, ivory, jade, face_albedo, face_bump_img = make_mahjong_tile_object()

    # Load all 34 face pairs and render
    albedo_files = sorted(glob.glob(os.path.join(FACES_DIR, "*_albedo.png")))
    assert len(albedo_files) == 34, f"Expected 34 faces, found {len(albedo_files)}"

    for idx, albedo_path in enumerate(albedo_files):
        tile_name = os.path.basename(albedo_path).replace("_albedo.png", "")
        bump_path = os.path.join(FACES_DIR, f"{tile_name}_bump.png")

        a_img = bpy.data.images.load(albedo_path, check_existing=True)
        b_img = bpy.data.images.load(bump_path, check_existing=True)
        b_img.colorspace_settings.name = "Non-Color"

        face_albedo.image = a_img
        face_bump_img.image = b_img

        # Export the master 3D GLB using sou_1 (iconic peacock) as default texture
        if tile_name == "sou_1":
            export_selected_glb([root, ivory, jade], os.path.join(OUT_MODELS, "mahjong_tile.glb"))

        scene.render.filepath = os.path.join(OUT_MAHJONG, f"{tile_name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[{idx + 1}/34] Rendered {tile_name}.png")

    # Render glossy jade-green back tile
    root.rotation_euler = (0.0, math.pi, 0.0)
    scene.render.filepath = os.path.join(OUT_MAHJONG, "back.png")
    bpy.ops.render.render(write_still=True)
    print("[35/35] Rendered back.png")

    build_extra_glbs()
    print("Exported 3D GLB models to", OUT_MODELS)


if __name__ == "__main__":
    main()
