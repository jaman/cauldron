#include <algorithm>
#include <cmath>
#include <cstring>

#include "scene.h"

namespace cg {

namespace {

enum Op : uint8_t {
  OpTick = 1,
  OpMeshPut = 2,
  OpMeshDrop = 3,
  OpTexturePut = 4,
  OpTextureDrop = 5,
  OpMaterialPut = 6,
  OpMaterialDrop = 7,
  OpInstancePut = 8,
  OpInstanceMove = 9,
  OpInstanceDrop = 10,
  OpLightPut = 11,
  OpLightDrop = 12,
  OpCamera = 13,
  OpEnvironment = 14,
  OpEffects = 15,
  OpMeshPutSkinned = 16,
  OpInstancePose = 17,
  OpLightStyles = 18,
  OpOverlay = 19,
  OpScreenTint = 20,
  OpCanvas = 21,
  OpLayers = 22,
  OpMeshMorphs = 24,
  OpInstanceMorphs = 25,
  OpScatterPut = 30,
  OpScatterDrop = 31,
  OpInstanceScatter = 32,
  OpMaterialLayers = 33,
  OpMaterialLiquid = 34,
  OpLook = 35,
  OpWind = 36,
  OpPushers = 37
};

class Reader {
 public:
  Reader(const uint8_t *data, size_t size) : data_(data), size_(size) {}

  bool done() const { return at_ >= size_; }
  bool failed() const { return failed_; }

  template <typename T>
  T read() {
    T value{};
    bytes(&value, sizeof(T));
    return value;
  }

  void bytes(void *out, size_t count) {
    if (failed_ || count > size_ - at_) {
      failed_ = true;
      std::memset(out, 0, count);
      return;
    }
    std::memcpy(out, data_ + at_, count);
    at_ += count;
  }

  Vec3 vec3() { return {read<float>(), read<float>(), read<float>()}; }
  Quat quat() { return normalize(Quat{read<float>(), read<float>(), read<float>(), read<float>()}); }

  Transform transform() {
    Transform result;
    result.position = vec3();
    result.rotation = quat();
    result.scale = vec3();
    return result;
  }

  bool fits(size_t count, size_t element) const {
    return !failed_ && element != 0 && count <= (size_ - at_) / element;
  }

  void fail() { failed_ = true; }

 private:
  const uint8_t *data_;
  size_t size_;
  size_t at_ = 0;
  bool failed_ = false;
};

void read_mesh(Reader &in, Changes &changes, bool skinned) {
  uint32_t id = in.read<uint32_t>();
  uint32_t vertex_count = in.read<uint32_t>();
  uint32_t index_count = in.read<uint32_t>();
  uint32_t part_count = in.read<uint32_t>();
  MeshData mesh;
  if (!in.fits(part_count, sizeof(MeshPart))) return in.fail();
  mesh.parts.resize(part_count);
  in.bytes(mesh.parts.data(), part_count * sizeof(MeshPart));
  if (!in.fits(vertex_count, sizeof(Vertex))) return in.fail();
  mesh.vertices.resize(vertex_count);
  in.bytes(mesh.vertices.data(), vertex_count * sizeof(Vertex));
  if (!in.fits(index_count, sizeof(uint32_t))) return in.fail();
  mesh.indices.resize(index_count);
  in.bytes(mesh.indices.data(), index_count * sizeof(uint32_t));
  if (skinned) {
    if (!in.fits(vertex_count, 8)) return in.fail();
    mesh.skin.resize(size_t(vertex_count) * 8);
    in.bytes(mesh.skin.data(), mesh.skin.size());
  }
  if (in.read<uint32_t>() != 0) {
    if (!in.fits(vertex_count, 4)) return in.fail();
    mesh.colors.resize(size_t(vertex_count) * 4);
    in.bytes(mesh.colors.data(), mesh.colors.size());
  }
  bool parts_fit = std::all_of(mesh.parts.begin(), mesh.parts.end(), [&](const MeshPart &part) {
    return part.first <= index_count && part.count <= index_count - part.first;
  });
  bool indices_fit = std::all_of(mesh.indices.begin(), mesh.indices.end(), [&](uint32_t index) { return index < vertex_count; });
  if (!parts_fit || !indices_fit) return in.fail();
  changes.meshes.emplace_back(id, std::move(mesh));
}

constexpr uint32_t MaxMorphTargets = 64;

void read_morphs(Reader &in, Changes &changes) {
  uint32_t id = in.read<uint32_t>();
  uint32_t target_count = in.read<uint32_t>();
  auto found = std::find_if(changes.meshes.rbegin(), changes.meshes.rend(), [&](const auto &entry) { return entry.first == id; });
  if (found == changes.meshes.rend() || target_count > MaxMorphTargets) return in.fail();
  MeshData &mesh = found->second;
  size_t vertex_count = mesh.vertices.size();
  if (!in.fits(size_t(target_count) * vertex_count, 6 * sizeof(float))) return in.fail();
  std::vector<float> positions(vertex_count * 3);
  std::vector<float> normals(vertex_count * 3);
  mesh.morphs.assign(size_t(target_count) * vertex_count * 8, 0.0f);
  for (uint32_t target = 0; target < target_count; target++) {
    in.bytes(positions.data(), positions.size() * sizeof(float));
    in.bytes(normals.data(), normals.size() * sizeof(float));
    float *out = mesh.morphs.data() + size_t(target) * vertex_count * 8;
    for (size_t vertex = 0; vertex < vertex_count; vertex++) {
      std::copy_n(positions.data() + vertex * 3, 3, out + vertex * 8);
      std::copy_n(normals.data() + vertex * 3, 3, out + vertex * 8 + 4);
    }
  }
  mesh.morph_count = target_count;
}

void read_instance_morphs(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  uint32_t count = in.read<uint32_t>();
  if (count > MaxMorphTargets || !in.fits(count, sizeof(float))) return in.fail();
  std::vector<float> weights(count);
  in.bytes(weights.data(), count * sizeof(float));
  if (in.failed()) return;
  auto found = scene.instances.find(id);
  if (found == scene.instances.end()) return;
  found->second.morph_weights = std::move(weights);
}

size_t bytes_per_pixel(TextureFormat format) {

  return format == TextureFormat::Rgba16Float ? 8 : format == TextureFormat::R8 ? 1 : 4;
}

void read_texture(Reader &in, Changes &changes) {
  uint32_t id = in.read<uint32_t>();
  TextureData texture;
  uint8_t format = in.read<uint8_t>();
  if (format > 3) return in.fail();
  texture.format = static_cast<TextureFormat>(format);
  texture.linear_filter = in.read<uint8_t>() != 0;
  texture.clamp = in.read<uint8_t>() != 0;
  texture.mips = in.read<uint8_t>() != 0;
  texture.width = in.read<uint32_t>();
  texture.height = in.read<uint32_t>();
  if (texture.width == 0 || texture.height == 0 || texture.width > 16384 || texture.height > 16384) return in.fail();
  size_t pixel_count = size_t(texture.width) * texture.height;
  size_t element = bytes_per_pixel(texture.format);
  if (!in.fits(pixel_count, element)) return in.fail();
  texture.pixels.resize(pixel_count * element);
  in.bytes(texture.pixels.data(), texture.pixels.size());
  changes.textures.emplace_back(id, std::move(texture));
}

void read_canvas(Reader &in, Changes &changes) {
  uint32_t id = in.read<uint32_t>();
  TextureData texture;
  texture.format = TextureFormat::Rgba8Linear;
  uint8_t flags = in.read<uint8_t>();
  texture.linear_filter = (flags & 1) != 0;
  texture.srgb = (flags & 2) != 0;
  texture.clamp = true;
  texture.mips = false;
  texture.canvas = true;
  texture.width = in.read<uint32_t>();
  texture.height = in.read<uint32_t>();
  if (texture.width == 0 || texture.height == 0 || texture.width > 16384 || texture.height > 16384) return in.fail();
  changes.textures.emplace_back(id, std::move(texture));
}

bool read_tiles(Reader &in, Layer &layer) {
  in.bytes(layer.view, sizeof(layer.view));
  layer.source = in.read<uint32_t>();
  layer.palette = in.read<uint32_t>();
  if (layer.kind == LayerKind::Shadows || layer.kind == LayerKind::Priority || layer.kind == LayerKind::PriorityShadows) layer.count = in.read<uint32_t>();
  if (layer.kind == LayerKind::PriorityShadows) layer.coverage = in.read<uint32_t>();
  layer.transparent = in.read<uint16_t>();
  layer.pens = in.read<uint16_t>();
  uint32_t count = in.read<uint32_t>();
  if (count > 1000000 || !in.fits(count, 13)) return false;
  layer.tiles.resize(count);
  for (Tile &tile : layer.tiles) {
    tile.source_x = in.read<uint16_t>();
    tile.source_y = in.read<uint16_t>();
    tile.width = in.read<uint8_t>();
    tile.height = in.read<uint8_t>();
    tile.x = in.read<int16_t>();
    tile.y = in.read<int16_t>();
    tile.flags = in.read<uint8_t>();
    tile.base = in.read<uint16_t>();
  }
  return !in.failed();
}

bool read_layer(Reader &in, Layer &layer) {

  uint8_t kind = in.read<uint8_t>();
  if (kind > 5) return false;
  layer.kind = static_cast<LayerKind>(kind);
  layer.target = in.read<uint32_t>();
  layer.clear = in.read<uint8_t>() != 0;
  in.bytes(layer.clear_color, sizeof(layer.clear_color));
  in.bytes(layer.port, sizeof(layer.port));
  if (layer.kind == LayerKind::Sprites) {
    in.bytes(layer.view, sizeof(layer.view));
    uint32_t count = in.read<uint32_t>();
    if (!in.fits(count, sizeof(Sprite))) return false;
    layer.sprites.resize(count);
    in.bytes(layer.sprites.data(), size_t(count) * sizeof(Sprite));
    return std::all_of(layer.sprites.begin(), layer.sprites.end(), [](const Sprite &sprite) { return sprite.mode <= 2; });
  }
  if (layer.kind == LayerKind::Tiles || layer.kind == LayerKind::Shadows || layer.kind == LayerKind::Priority || layer.kind == LayerKind::PriorityShadows) return read_tiles(in, layer);
  layer.source = in.read<uint32_t>();
  uint32_t count = in.read<uint32_t>();
  if (count > 16384 || !in.fits(count, 3 * sizeof(float))) return false;
  layer.columns.resize(size_t(count) * 3);
  in.bytes(layer.columns.data(), layer.columns.size() * sizeof(float));
  return true;
}

void read_layers(Reader &in, Scene &scene) {
  uint32_t count = in.read<uint32_t>();
  if (count > 4096) return in.fail();
  std::vector<Layer> layers(count);
  for (Layer &layer : layers)
    if (!read_layer(in, layer)) return in.fail();
  if (in.failed()) return;
  scene.layers = std::move(layers);
}

void read_material(Reader &in, Scene &scene) {

  uint32_t id = in.read<uint32_t>();
  MaterialData material;
  in.bytes(material.base_color, sizeof(material.base_color));
  in.bytes(material.emissive, sizeof(material.emissive));
  material.emissive_strength = in.read<float>();
  material.metallic = in.read<float>();
  material.roughness = in.read<float>();
  material.alpha_cutoff = in.read<float>();
  material.flags = in.read<uint32_t>();
  material.base_texture = in.read<uint32_t>();
  material.metallic_roughness_texture = in.read<uint32_t>();
  material.emissive_texture = in.read<uint32_t>();
  material.lightmap_texture = in.read<uint32_t>();
  material.lightmap_scale = in.read<float>();
  material.normal_texture = in.read<uint32_t>();
  material.occlusion_texture = in.read<uint32_t>();
  material.normal_scale = in.read<float>();
  material.smear = std::max(in.read<float>(), 0.0f);
  material.uv_scroll[0] = in.read<float>();
  material.uv_scroll[1] = in.read<float>();
  if (in.failed()) return;
  scene.materials[id] = material;
  scene.materials_changed = true;
}

void read_instance(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  Instance instance;
  instance.mesh = in.read<uint32_t>();
  instance.flags = in.read<uint32_t>();
  instance.current = in.transform();
  uint32_t material_count = in.read<uint32_t>();
  if (!in.fits(material_count, sizeof(uint32_t))) return in.fail();
  instance.materials.resize(material_count);
  in.bytes(instance.materials.data(), material_count * sizeof(uint32_t));
  instance.shaded = in.read<uint32_t>() != 0;
  in.bytes(instance.shading, sizeof(instance.shading));
  in.bytes(instance.swell, sizeof(instance.swell));
  in.bytes(instance.standing, sizeof(instance.standing));
  if (in.failed()) return;
  auto existing = scene.instances.find(id);
  bool snap = existing == scene.instances.end() || (instance.flags & InstanceSnap);
  instance.previous = snap ? instance.current : existing->second.current;
  if (existing != scene.instances.end()) {
    instance.blend_mesh = existing->second.blend_mesh;
    instance.blend = existing->second.blend;
    instance.bones = existing->second.bones;
    instance.morph_weights = existing->second.morph_weights;
  }
  scene.instances[id] = std::move(instance);
}

bool vec3_differs(const Vec3 &a, const Vec3 &b) {
  return a.x != b.x || a.y != b.y || a.z != b.z;
}

bool transform_differs(const Transform &a, const Transform &b) {
  return a.position.x != b.position.x || a.position.y != b.position.y || a.position.z != b.position.z ||
         a.rotation.x != b.rotation.x || a.rotation.y != b.rotation.y || a.rotation.z != b.rotation.z || a.rotation.w != b.rotation.w ||
         a.scale.x != b.scale.x || a.scale.y != b.scale.y || a.scale.z != b.scale.z;
}

bool light_differs(const Light &a, const Light &b) {
  return a.kind != b.kind || a.shadows != b.shadows || vec3_differs(a.color, b.color) || a.intensity != b.intensity ||
         vec3_differs(a.position, b.position) || vec3_differs(a.direction, b.direction) || a.range != b.range ||
         a.inner_cone != b.inner_cone || a.outer_cone != b.outer_cone;
}

bool env_differs(const Environment &a, const Environment &b) {
  return vec3_differs(a.sky_top, b.sky_top) || vec3_differs(a.sky_horizon, b.sky_horizon) ||
         vec3_differs(a.sky_ground, b.sky_ground) || vec3_differs(a.ambient, b.ambient) ||
         a.ambient_intensity != b.ambient_intensity || vec3_differs(a.fog_color, b.fog_color) ||
         a.fog_density != b.fog_density || a.exposure != b.exposure || a.shadow_distance != b.shadow_distance ||
         a.reflections != b.reflections || a.ao_radius != b.ao_radius || a.ao_strength != b.ao_strength ||
         a.render_scale != b.render_scale || a.bloom_strength != b.bloom_strength ||
         a.bloom_threshold != b.bloom_threshold || a.tone_map != b.tone_map || a.sky_picture != b.sky_picture ||
         std::memcmp(a.sky_textures, b.sky_textures, sizeof(a.sky_textures)) != 0 ||
         a.sky_scroll[0] != b.sky_scroll[0] || a.sky_scroll[1] != b.sky_scroll[1] ||
         a.display_light != b.display_light || a.gamma != b.gamma || a.contrast != b.contrast ||
         a.brightness != b.brightness || a.light_table != b.light_table || a.light_reach != b.light_reach ||
         a.shading != b.shading || std::memcmp(a.toon, b.toon, sizeof(a.toon)) != 0 ||
         vec3_differs(a.shade, b.shade) || vec3_differs(a.outline, b.outline) ||
         a.outline_width != b.outline_width || a.outline_reach != b.outline_reach ||
         std::memcmp(a.wind, b.wind, sizeof(a.wind)) != 0;
}

bool read_move(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  uint32_t flags = in.read<uint32_t>();
  Transform transform = in.transform();
  if (in.failed()) return false;
  auto found = scene.instances.find(id);
  if (found == scene.instances.end()) return false;
  Transform next_prev = (flags & InstanceSnap) ? transform : found->second.current;
  if (!transform_differs(found->second.current, transform) && !transform_differs(found->second.previous, next_prev)) return false;
  found->second.previous = next_prev;
  found->second.current = transform;
  return true;
}

void read_pose(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  uint32_t blend_mesh = in.read<uint32_t>();
  float blend = in.read<float>();
  uint32_t bone_count = in.read<uint32_t>();
  if (bone_count > 255 || !in.fits(bone_count, 12 * sizeof(float))) return in.fail();
  std::vector<float> bones(size_t(bone_count) * 12);
  in.bytes(bones.data(), bones.size() * sizeof(float));
  if (in.failed()) return;
  auto found = scene.instances.find(id);
  if (found == scene.instances.end()) return;
  found->second.blend_mesh = blend_mesh;
  found->second.blend = std::clamp(blend, 0.0f, 1.0f);
  found->second.bones = std::move(bones);
  found->second.morph_weights.clear();
}

bool read_light_styles(Reader &in, Scene &scene) {
  uint32_t count = in.read<uint32_t>();
  if (count > 64 || !in.fits(count, 3 * sizeof(float))) {
    in.fail();
    return false;
  }
  std::vector<float> scales(size_t(count) * 3);
  in.bytes(scales.data(), scales.size() * sizeof(float));
  if (in.failed()) return false;
  bool differs = !std::equal(scales.begin(), scales.end(), scene.light_styles.begin());
  if (differs) std::copy(scales.begin(), scales.end(), scene.light_styles.begin());
  return differs;
}

bool read_light(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  Light light;
  uint8_t kind = in.read<uint8_t>();
  if (kind > 2) {
    in.fail();
    return false;
  }
  light.kind = static_cast<LightKind>(kind);
  light.shadows = in.read<uint8_t>() != 0;
  in.read<uint16_t>();
  light.color = in.vec3();
  light.intensity = in.read<float>();
  light.position = in.vec3();
  light.direction = normalize(in.vec3());
  light.range = in.read<float>();
  light.inner_cone = in.read<float>();
  light.outer_cone = in.read<float>();
  if (in.failed()) return false;
  auto found = scene.lights.find(id);
  if (found != scene.lights.end() && !light_differs(found->second, light)) return false;
  scene.lights[id] = light;
  return true;
}

bool read_camera(Reader &in, Scene &scene) {
  Transform transform;
  transform.position = in.vec3();
  transform.rotation = in.quat();
  float fov_y = in.read<float>();
  float near_plane = in.read<float>();
  float far_plane = in.read<float>();
  uint32_t flags = in.read<uint32_t>();
  float viewport[4];
  in.bytes(viewport, sizeof(viewport));
  float aspect = in.read<float>();
  float resolution[2];
  in.bytes(resolution, sizeof(resolution));
  if (in.failed() || near_plane <= 0 || far_plane <= near_plane || fov_y <= 0 || viewport[2] <= 0 || viewport[3] <= 0) {
    in.fail();
    return false;
  }
  float clamped_aspect = std::max(aspect, 0.0f);
  float res0 = std::max(std::floor(resolution[0]), 0.0f);
  float res1 = std::max(std::floor(resolution[1]), 0.0f);
  Transform next_prev = (flags & InstanceSnap) ? transform : scene.camera.current;
  bool same = scene.camera_set && !transform_differs(scene.camera.current, transform) &&
              !transform_differs(scene.camera.previous, next_prev) && scene.camera.fov_y == fov_y &&
              scene.camera.near_plane == near_plane && scene.camera.far_plane == far_plane &&
              std::memcmp(scene.camera.viewport, viewport, sizeof(viewport)) == 0 &&
              scene.camera.aspect == clamped_aspect && scene.camera.resolution[0] == res0 &&
              scene.camera.resolution[1] == res1;
  if (same) return false;
  std::copy(std::begin(viewport), std::end(viewport), scene.camera.viewport);
  scene.camera.aspect = clamped_aspect;
  scene.camera.resolution[0] = res0;
  scene.camera.resolution[1] = res1;
  scene.camera.previous = next_prev;
  scene.camera.current = transform;
  scene.camera.fov_y = fov_y;
  scene.camera.near_plane = near_plane;
  scene.camera.far_plane = far_plane;
  scene.camera_set = true;
  return true;
}

bool read_environment(Reader &in, Scene &scene) {
  Environment environment;
  environment.sky_top = in.vec3();
  environment.sky_horizon = in.vec3();
  environment.sky_ground = in.vec3();
  environment.ambient = in.vec3();
  environment.ambient_intensity = in.read<float>();
  environment.fog_color = in.vec3();
  environment.fog_density = in.read<float>();
  environment.exposure = in.read<float>();
  environment.shadow_distance = in.read<float>();
  environment.reflections = in.read<float>();
  environment.ao_radius = in.read<float>();
  environment.ao_strength = in.read<float>();
  environment.render_scale = in.read<float>();
  environment.bloom_strength = in.read<float>();
  environment.bloom_threshold = in.read<float>();
  environment.tone_map = std::min(in.read<uint32_t>(), 2u);
  environment.sky_picture = std::min(in.read<uint32_t>(), 2u);
  for (uint32_t &texture : environment.sky_textures) texture = in.read<uint32_t>();
  environment.sky_scroll[0] = in.read<float>();
  environment.sky_scroll[1] = in.read<float>();
  environment.display_light = in.read<uint32_t>() != 0;
  environment.gamma = std::max(in.read<float>(), 0.01f);
  environment.contrast = in.read<float>();
  environment.brightness = in.read<float>();
  environment.light_table = in.read<uint32_t>();
  environment.light_reach = std::max(in.read<float>(), 1e-6f);
  if (in.failed()) return false;
  if (!env_differs(scene.environment, environment)) return false;
  scene.environment = environment;
  return true;
}

constexpr uint32_t MaxPlacements = 4000000;
constexpr uint32_t MaxPushers = 8;

void read_scatter(Reader &in, Changes &changes) {
  uint32_t id = in.read<uint32_t>();
  ScatterData scatter;
  scatter.count = in.read<uint32_t>();
  in.bytes(scatter.center, sizeof(scatter.center));
  scatter.radius = in.read<float>();
  if (scatter.count > MaxPlacements || !in.fits(scatter.count, 32)) return in.fail();
  scatter.placements.resize(size_t(scatter.count) * 32);
  in.bytes(scatter.placements.data(), scatter.placements.size());
  if (in.failed()) return;
  scatter.largest = 0;
  for (uint32_t index = 0; index < scatter.count; index++) {
    float scale;
    std::memcpy(&scale, scatter.placements.data() + size_t(index) * 32 + 12, sizeof(scale));
    scatter.largest = std::max(scatter.largest, std::fabs(scale));
  }
  changes.scatters.emplace_back(id, std::move(scatter));
}

void read_instance_scatter(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  uint32_t scatter = in.read<uint32_t>();
  float sway[4], fade[2];
  in.bytes(sway, sizeof(sway));
  in.bytes(fade, sizeof(fade));
  if (in.failed()) return;
  auto found = scene.instances.find(id);
  if (found == scene.instances.end()) return;
  found->second.scatter = scatter;
  std::copy(std::begin(sway), std::end(sway), found->second.sway);
  std::copy(std::begin(fade), std::end(fade), found->second.fade);
}

void read_material_layers(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  uint32_t layers[4];
  in.bytes(layers, sizeof(layers));
  float scale = in.read<float>();
  if (in.failed()) return;
  auto found = scene.materials.find(id);
  if (found == scene.materials.end()) return;
  std::copy(std::begin(layers), std::end(layers), found->second.layers);
  found->second.layer_scale = scale;
  scene.materials_changed = true;
}

void read_material_liquid(Reader &in, Scene &scene) {
  uint32_t id = in.read<uint32_t>();
  float shallow[4], deep[4], foam[4], waves[4];
  in.bytes(shallow, sizeof(shallow));
  in.bytes(deep, sizeof(deep));
  in.bytes(foam, sizeof(foam));
  in.bytes(waves, sizeof(waves));
  if (in.failed()) return;
  auto found = scene.materials.find(id);
  if (found == scene.materials.end()) return;
  MaterialData &material = found->second;
  material.liquid = true;
  std::copy(std::begin(shallow), std::end(shallow), material.liquid_shallow);
  std::copy(std::begin(deep), std::end(deep), material.liquid_deep);
  std::copy(std::begin(foam), std::end(foam), material.liquid_foam);
  std::copy(std::begin(waves), std::end(waves), material.liquid_waves);
  scene.materials_changed = true;
}

void read_look(Reader &in, Scene &scene) {
  uint32_t shading = std::min(in.read<uint32_t>(), 1u);
  float toon[3];
  in.bytes(toon, sizeof(toon));
  Vec3 shade = in.vec3();
  Vec3 outline = in.vec3();
  float width = in.read<float>();
  float reach = in.read<float>();
  if (in.failed()) return;
  Environment &environment = scene.environment;
  environment.shading = shading;
  std::copy(std::begin(toon), std::end(toon), environment.toon);
  environment.shade = shade;
  environment.outline = outline;
  environment.outline_width = std::max(width, 0.0f);
  environment.outline_reach = std::max(reach, 1e-3f);
}

void read_pushers(Reader &in, Scene &scene) {
  uint32_t count = in.read<uint32_t>();
  if (count > MaxPushers || !in.fits(count, 4 * sizeof(float))) return in.fail();
  std::vector<float> pushers(size_t(count) * 4);
  in.bytes(pushers.data(), pushers.size() * sizeof(float));
  if (in.failed()) return;
  scene.pushers = std::move(pushers);
}

void settle_moves(Scene &scene) {
  for (auto &[id, instance] : scene.instances) instance.previous = instance.current;
  scene.camera.previous = scene.camera.current;
}

bool read_op(Reader &in, Scene &scene, Changes &changes, double now, bool &changed) {
  switch (in.read<uint8_t>()) {
    case OpTick:
      if (scene.has_motion()) changed = true;
      settle_moves(scene);
      scene.begin_tick(now);
      break;
    case OpMeshPut: read_mesh(in, changes, false); changed = true; break;
    case OpMeshPutSkinned: read_mesh(in, changes, true); changed = true; break;
    case OpInstancePose: read_pose(in, scene); changed = true; break;
    case OpMeshMorphs: read_morphs(in, changes); changed = true; break;
    case OpInstanceMorphs: read_instance_morphs(in, scene); changed = true; break;
    case OpLightStyles: if (read_light_styles(in, scene)) changed = true; break;
    case OpOverlay: {
      uint32_t next_overlay = in.read<uint32_t>();
      bool next_premul = in.read<uint8_t>() != 0;
      if (!in.failed() && (next_overlay != scene.overlay || next_premul != scene.overlay_premultiplied)) {
        scene.overlay = next_overlay;
        scene.overlay_premultiplied = next_premul;
        changed = true;
      }
      break;
    }
    case OpScreenTint: {
      float tint[4];
      in.bytes(tint, sizeof(tint));
      if (!in.failed() && std::memcmp(tint, scene.screen_tint, sizeof(tint)) != 0) {
        std::memcpy(scene.screen_tint, tint, sizeof(tint));
        changed = true;
      }
      break;
    }
    case OpCanvas: read_canvas(in, changes); changed = true; break;
    case OpLayers: read_layers(in, scene); changed = true; break;
    case OpMeshDrop: scene.released_meshes.insert(in.read<uint32_t>()); break;
    case OpTexturePut: read_texture(in, changes); changed = true; break;
    case OpTextureDrop: scene.released_textures.insert(in.read<uint32_t>()); break;
    case OpMaterialPut: read_material(in, scene); changed = true; break;
    case OpMaterialDrop: scene.released_materials.insert(in.read<uint32_t>()); break;
    case OpInstancePut: read_instance(in, scene); changed = true; break;
    case OpInstanceMove: if (read_move(in, scene)) changed = true; break;
    case OpInstanceDrop: if (scene.instances.erase(in.read<uint32_t>()) > 0) changed = true; break;
    case OpLightPut: if (read_light(in, scene)) changed = true; break;
    case OpLightDrop: if (scene.lights.erase(in.read<uint32_t>()) > 0) changed = true; break;
    case OpCamera: if (read_camera(in, scene)) changed = true; break;
    case OpEnvironment: if (read_environment(in, scene)) changed = true; break;
    case OpEffects: {
      uint32_t next_effects = in.read<uint32_t>();
      if (!in.failed() && next_effects != scene.requested_effects) {
        scene.requested_effects = next_effects;
        changed = true;
      }
      break;
    }
    case OpScatterPut: read_scatter(in, changes); changed = true; break;
    case OpScatterDrop: scene.released_scatters.insert(in.read<uint32_t>()); break;
    case OpInstanceScatter: read_instance_scatter(in, scene); changed = true; break;
    case OpMaterialLayers: read_material_layers(in, scene); changed = true; break;
    case OpMaterialLiquid: read_material_liquid(in, scene); changed = true; break;
    case OpLook: read_look(in, scene); changed = true; break;
    case OpWind: {
      float wind[4];
      in.bytes(wind, sizeof(wind));
      if (!in.failed() && std::memcmp(wind, scene.environment.wind, sizeof(wind)) != 0) {
        std::memcpy(scene.environment.wind, wind, sizeof(wind));
        changed = true;
      }
      break;
    }
    case OpPushers: read_pushers(in, scene); changed = true; break;
    default: in.fail(); break;
  }
  return !in.failed();
}

}

void Scene::begin_tick(double now) {
  previous_tick = current_tick;
  current_tick = now;
}

void Scene::collect_released(Changes &changes) {
  if (released_meshes.empty() && released_textures.empty() && released_materials.empty() && released_scatters.empty()) return;
  std::unordered_set<uint32_t> used_meshes, used_materials, used_textures, used_scatters;
  for (auto &[id, instance] : instances) {
    used_meshes.insert(instance.mesh);
    if (instance.scatter) used_scatters.insert(instance.scatter);
    if (instance.blend_mesh) used_meshes.insert(instance.blend_mesh);
    used_materials.insert(instance.materials.begin(), instance.materials.end());
  }
  for (auto released = released_materials.begin(); released != released_materials.end();) {
    if (used_materials.count(*released)) {
      ++released;
      continue;
    }
    materials.erase(*released);
    materials_changed = true;
    released = released_materials.erase(released);
  }
  used_textures.insert(overlay);
  used_textures.insert(std::begin(environment.sky_textures), std::end(environment.sky_textures));
  used_textures.insert(environment.light_table);
  for (const Layer &layer : layers) {
    used_textures.insert(layer.target);
    used_textures.insert(layer.source);
    for (const Sprite &sprite : layer.sprites) used_textures.insert(sprite.texture);
  }
  for (auto &[id, material] : materials)
    for (uint32_t texture : {material.base_texture, material.metallic_roughness_texture, material.emissive_texture, material.lightmap_texture,
                             material.normal_texture, material.occlusion_texture, material.layers[0], material.layers[1], material.layers[2],
                             material.layers[3]})
      used_textures.insert(texture);
  auto sweep = [](std::unordered_set<uint32_t> &released, const std::unordered_set<uint32_t> &used, std::vector<uint32_t> &dropped) {
    for (auto id = released.begin(); id != released.end();) {
      if (used.count(*id)) {
        ++id;
        continue;
      }
      dropped.push_back(*id);
      id = released.erase(id);
    }
  };
  sweep(released_meshes, used_meshes, changes.dropped_meshes);
  sweep(released_textures, used_textures, changes.dropped_textures);
  sweep(released_scatters, used_scatters, changes.dropped_scatters);
}

float Scene::tick_progress(double now) const {
  double span = current_tick - previous_tick;
  if (previous_tick == 0 || span <= 0) return 1.0f;
  return static_cast<float>(std::clamp((now - current_tick) / span, 0.0, 1.0));
}

bool Scene::has_motion() const {
  if (camera_set && transform_differs(camera.previous, camera.current)) return true;
  for (const auto &[id, instance] : instances) {
    if (instance.flags & InstanceHidden) continue;
    if (transform_differs(instance.previous, instance.current)) return true;
  }
  return false;
}

bool Scene::has_continuous_animation() const {
  if (!camera_set) return false;
  if (environment.sky_picture == 1 && (environment.sky_scroll[0] != 0.0f || environment.sky_scroll[1] != 0.0f)) return true;
  bool wind_active = environment.wind[2] != 0.0f;
  for (const auto &[id, instance] : instances) {
    if (instance.flags & InstanceHidden) continue;
    if (instance.swell[1] != 0.0f && instance.swell[2] != 0.0f) return true;
    if (wind_active && (instance.sway[0] != 0.0f || instance.sway[1] != 0.0f)) return true;
    for (uint32_t material_id : instance.materials) {
      auto found = materials.find(material_id);
      if (found == materials.end()) continue;
      const MaterialData &m = found->second;
      if ((m.flags & MaterialWarp) != 0 || m.liquid || m.smear > 0.0f || m.uv_scroll[0] != 0.0f || m.uv_scroll[1] != 0.0f) return true;
    }
  }
  return false;
}

bool apply_stream(Scene &scene, Changes &changes, const uint8_t *data, size_t size, double now, std::string &error, bool &changed) {
  Reader in(data, size);
  while (!in.done())
    if (!read_op(in, scene, changes, now, changed)) {
      error = "malformed change stream";
      return false;
    }
  return true;
}

}
