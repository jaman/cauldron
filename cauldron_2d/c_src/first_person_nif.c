#include <erl_nif.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define KIND_WALL 0
#define KIND_CAP 1
#define KIND_SPRITE 2

#define CODE_NONE 0
#define CODE_FLAT 1
#define CODE_TOP 2
#define CODE_EAST 3
#define CODE_WEST 4
#define CODE_SOUTH 5
#define CODE_NORTH 6
#define CODE_UPRIGHT 7

#define FACE_NORTH 1
#define FACE_EAST 2
#define FACE_SOUTH 3
#define FACE_WEST 4
#define FACE_TOP 5

#define CELL_BYTES 8
#define STACK_BYTES 12
#define FAR 1.0e30
#define TINY 1.0e-6
#define NO_DEPTH 1.0e18
#define WHERE_MOST 65535

typedef struct {
  int width, height, tile, levels, max_steps, lit;
  unsigned char void_color[3];
  double horizon, projection, vertical, eye, range, px, py, dx, dy, rx, ry, tan_half;
} view;

typedef struct {
  int left, top, width, height;
  const unsigned char *cells;
  const unsigned char *stacks;
  size_t stack_count;
  const unsigned char *textures;
  size_t texture_count;
} world;

typedef struct {
  double depth, left, scale, top, bottom, tall;
  int width, height;
  const unsigned char *rgba;
} sprite;

typedef struct {
  int kind, texture, u, code, level, sprite, cell_x, cell_y;
  double distance, top, bottom, factor, shade, lift, ray_x, ray_y;
} span;

typedef struct {
  span *items;
  size_t count, capacity;
} spans;

static int get_double(ErlNifEnv *env, ERL_NIF_TERM term, double *out) {
  long value;

  if (enif_get_double(env, term, out)) return 1;

  if (enif_get_long(env, term, &value)) {
    *out = (double)value;
    return 1;
  }

  return 0;
}

static int get_view(ErlNifEnv *env, ERL_NIF_TERM term, view *out) {
  const ERL_NIF_TERM *field, *color, *number;
  double *slot[12];
  int arity, index, value;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 8) return 0;
  if (!enif_get_int(env, field[0], &out->width) || out->width <= 0) return 0;
  if (!enif_get_int(env, field[1], &out->height) || out->height <= 0) return 0;
  if (!enif_get_int(env, field[2], &out->tile) || out->tile <= 0) return 0;
  if (!enif_get_int(env, field[3], &out->levels) || out->levels <= 0) return 0;
  if (!enif_get_int(env, field[4], &out->max_steps) || out->max_steps < 0) return 0;
  if (!enif_get_int(env, field[5], &out->lit)) return 0;
  if (!enif_get_tuple(env, field[6], &arity, &color) || arity != 3) return 0;

  for (index = 0; index < 3; index++) {
    if (!enif_get_int(env, color[index], &value) || value < 0 || value > 255) return 0;
    out->void_color[index] = (unsigned char)value;
  }

  if (!enif_get_tuple(env, field[7], &arity, &number) || arity != 12) return 0;

  slot[0] = &out->horizon;
  slot[1] = &out->projection;
  slot[2] = &out->vertical;
  slot[3] = &out->eye;
  slot[4] = &out->range;
  slot[5] = &out->px;
  slot[6] = &out->py;
  slot[7] = &out->dx;
  slot[8] = &out->dy;
  slot[9] = &out->rx;
  slot[10] = &out->ry;
  slot[11] = &out->tan_half;

  for (index = 0; index < 12; index++) {
    if (!get_double(env, number[index], slot[index])) return 0;
  }

  return out->range > 0.0 && out->vertical != 0.0;
}

static int get_world(ErlNifEnv *env, ERL_NIF_TERM term, ERL_NIF_TERM textures, int tile,
                     world *out) {
  const ERL_NIF_TERM *field;
  ErlNifBinary cells, stacks, texels;
  int arity;
  size_t texture_bytes = (size_t)tile * tile * 4;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 6) return 0;
  if (!enif_get_int(env, field[0], &out->left)) return 0;
  if (!enif_get_int(env, field[1], &out->top)) return 0;
  if (!enif_get_int(env, field[2], &out->width) || out->width <= 0) return 0;
  if (!enif_get_int(env, field[3], &out->height) || out->height <= 0) return 0;
  if (!enif_inspect_binary(env, field[4], &cells)) return 0;
  if (cells.size != (size_t)out->width * out->height * CELL_BYTES) return 0;
  if (!enif_inspect_binary(env, field[5], &stacks) || stacks.size % STACK_BYTES != 0) return 0;
  if (!enif_inspect_binary(env, textures, &texels) || texels.size % texture_bytes != 0) return 0;

  out->cells = cells.data;
  out->stacks = stacks.data;
  out->stack_count = stacks.size / STACK_BYTES;
  out->textures = texels.data;
  out->texture_count = texels.size / texture_bytes;
  return 1;
}

static int get_sprite(ErlNifEnv *env, ERL_NIF_TERM term, sprite *out) {
  const ERL_NIF_TERM *field;
  ErlNifBinary rgba;
  double *slot[6];
  int arity, index;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 9) return 0;

  slot[0] = &out->depth;
  slot[1] = &out->left;
  slot[2] = &out->scale;
  slot[3] = &out->top;
  slot[4] = &out->bottom;
  slot[5] = &out->tall;

  for (index = 0; index < 6; index++) {
    if (!get_double(env, field[index], slot[index])) return 0;
  }

  if (!enif_get_int(env, field[6], &out->width) || out->width <= 0) return 0;
  if (!enif_get_int(env, field[7], &out->height) || out->height <= 0) return 0;
  if (!enif_inspect_binary(env, field[8], &rgba)) return 0;
  if (rgba.size != (size_t)out->width * out->height * 4) return 0;

  out->rgba = rgba.data;
  return out->scale != 0.0 && out->tall != 0.0;
}

static inline uint16_t read16(const unsigned char *at) {
  uint16_t value;
  memcpy(&value, at, 2);
  return value;
}

static inline uint32_t read32(const unsigned char *at) {
  uint32_t value;
  memcpy(&value, at, 4);
  return value;
}

static int cell_at(const world *w, int x, int y, uint16_t *floor_texture, uint16_t *count,
                   uint32_t *offset) {
  int column = x - w->left;
  int row = y - w->top;
  const unsigned char *record;

  if (column < 0 || row < 0 || column >= w->width || row >= w->height) return 0;

  record = w->cells + ((size_t)row * w->width + column) * CELL_BYTES;
  *floor_texture = read16(record);
  *count = read16(record + 2);
  *offset = read32(record + 4);
  return *floor_texture != 0;
}

static inline uint16_t stack_field(const world *w, size_t entry, int field) {
  return read16(w->stacks + entry * STACK_BYTES + (size_t)field * 2);
}

static inline const unsigned char *texel_of(const world *w, int tile, int texture, int row,
                                            int column) {
  return w->textures + (((size_t)(texture - 1) * tile + row) * tile + column) * 4;
}

static inline unsigned char channel(double value, unsigned char fog, double mix) {
  long rounded = lround(value + ((double)fog - value) * mix);

  if (rounded > 255) return 255;
  if (rounded < 0) return 0;
  return (unsigned char)rounded;
}

static void shaded(const unsigned char *texel, double factor, const view *v, int level,
                   unsigned char *out) {
  double mix = (double)level / (double)v->levels;
  int index;

  if (texel[3] < 128) {
    memcpy(out, texel, 4);
    return;
  }

  for (index = 0; index < 3; index++) {
    out[index] = channel((double)texel[index] * factor, v->void_color[index], mix);
  }

  out[3] = 255;
}

static int fog_level(const view *v, double distance) {
  int level;

  if (v->lit) return 0;
  level = (int)(distance / v->range * (double)v->levels);
  return level > v->levels ? v->levels : level;
}

static int pushed(spans *list, const span *item) {
  span *grown;

  if (list->count == list->capacity) {
    list->capacity = list->capacity == 0 ? 16 : list->capacity * 2;
    grown = enif_realloc(list->items, sizeof(span) * list->capacity);
    if (grown == NULL) return 0;
    list->items = grown;
  }

  list->items[list->count++] = *item;
  return 1;
}

static int face_code(int side, double ray_x, double ray_y, int *face) {
  if (side == 0) {
    *face = ray_x > 0.0 ? FACE_WEST : FACE_EAST;
    return ray_x > 0.0 ? CODE_WEST : CODE_EAST;
  }

  *face = ray_y > 0.0 ? FACE_NORTH : FACE_SOUTH;
  return ray_y > 0.0 ? CODE_NORTH : CODE_SOUTH;
}

static span wall_span(const view *v, const world *w, size_t entry, int from, int stories,
                      int side, double distance, double ray_x, double ray_y) {
  span s;
  double scale = v->vertical / (distance > TINY ? distance : TINY);
  double hit = side == 0 ? v->py + distance * ray_y : v->px + distance * ray_x;
  double fraction = hit - floor(hit);
  int face, u;

  if ((side == 0 && ray_x > 0.0) || (side == 1 && ray_y < 0.0)) fraction = 1.0 - fraction;

  memset(&s, 0, sizeof(s));
  s.kind = KIND_WALL;
  s.code = face_code(side, ray_x, ray_y, &face);
  s.texture = stack_field(w, entry, face);
  s.distance = distance;
  s.top = v->horizon - ((double)(from + stories) - v->eye) * scale;
  s.bottom = v->horizon - ((double)from - v->eye) * scale;
  u = (int)(fraction * (double)v->tile);
  s.u = u < v->tile - 1 ? u : v->tile - 1;
  s.factor = distance / v->vertical;
  s.shade = side == 0 ? 0.72 : 1.0;
  s.level = fog_level(v, distance);
  return s;
}

static int kept(spans *blocks, const span *item, double top, double *lowest) {
  if (item->top < *lowest) *lowest = item->top;
  return item->top < top ? pushed(blocks, item) : 1;
}

static int stacked(const view *v, const world *w, uint16_t count, uint32_t offset, int side,
                   double distance, double leaving, int cell_x, int cell_y, double ray_x,
                   double ray_y, double *top, spans *blocks) {
  span item;
  int stories = 0, from, index;
  double lowest = *top;

  if ((size_t)offset + count > w->stack_count) return 0;

  for (index = 0; index < count; index++) stories += stack_field(w, offset + index, 0);

  if (v->eye > (double)stories) {
    double near = distance > TINY ? distance : TINY;
    double far = leaving > near ? leaving : near;

    memset(&item, 0, sizeof(item));
    item.kind = KIND_CAP;
    item.code = CODE_TOP;
    item.distance = distance;
    item.lift = v->eye - (double)stories;
    item.top = v->horizon + item.lift * v->vertical / far;
    item.bottom = v->horizon + item.lift * v->vertical / near;
    item.texture = stack_field(w, offset + count - 1, FACE_TOP);
    item.ray_x = ray_x;
    item.ray_y = ray_y;
    item.cell_x = cell_x;
    item.cell_y = cell_y;
    if (!kept(blocks, &item, *top, &lowest)) return 0;
  }

  for (index = count - 1, from = stories; index >= 0; index--) {
    int height = stack_field(w, offset + index, 0);
    from -= height;
    item = wall_span(v, w, offset + index, from, height, side, distance, ray_x, ray_y);
    if (!kept(blocks, &item, *top, &lowest)) return 0;
  }

  *top = lowest;
  return 1;
}

static int walked(const view *v, const world *w, double ray_x, double ray_y, spans *blocks,
                  size_t *starts, size_t *block_count) {
  int map_x = (int)floor(v->px), map_y = (int)floor(v->py);
  double delta_x = ray_x == 0.0 ? FAR : fabs(1.0 / ray_x);
  double delta_y = ray_y == 0.0 ? FAR : fabs(1.0 / ray_y);
  int step_x, step_y, steps = 0, side;
  double side_x, side_y, distance, top = (double)v->height;
  uint16_t floor_texture, count;
  uint32_t offset;

  if (ray_x < 0.0) {
    step_x = -1;
    side_x = (v->px - (double)map_x) * delta_x;
  } else {
    step_x = 1;
    side_x = ((double)(map_x + 1) - v->px) * delta_x;
  }

  if (ray_y < 0.0) {
    step_y = -1;
    side_y = (v->py - (double)map_y) * delta_y;
  } else {
    step_y = 1;
    side_y = ((double)(map_y + 1) - v->py) * delta_y;
  }

  *block_count = 0;

  while (steps < v->max_steps) {
    if (side_x < side_y) {
      distance = side_x;
      side_x += delta_x;
      map_x += step_x;
      side = 0;
    } else {
      distance = side_y;
      side_y += delta_y;
      map_y += step_y;
      side = 1;
    }

    if (distance > v->range || top <= 0.0) break;
    if (!cell_at(w, map_x, map_y, &floor_texture, &count, &offset)) break;

    if (count > 0) {
      starts[(*block_count)++] = blocks->count;

      if (!stacked(v, w, count, offset, side, distance, side_x < side_y ? side_x : side_y,
                   map_x, map_y, ray_x, ray_y, &top, blocks))
        return 0;
    }

    steps++;
  }

  return 1;
}

static void sort_by_distance(span *items, size_t count) {
  size_t index, back;

  for (index = 1; index < count; index++) {
    span held = items[index];
    back = index;

    while (back > 0 && items[back - 1].distance > held.distance) {
      items[back] = items[back - 1];
      back--;
    }

    items[back] = held;
  }
}

static int column_spans(const view *v, const world *w, const sprite *sprites, size_t sprite_count,
                        int x, double ray_x, double ray_y, spans *blocks, size_t *starts,
                        spans *out) {
  size_t block_count, index, block, from, to;

  blocks->count = 0;
  out->count = 0;

  if (!walked(v, w, ray_x, ray_y, blocks, starts, &block_count)) return 0;

  for (index = sprite_count; index > 0; index--) {
    const sprite *s = &sprites[index - 1];
    int first = (int)floor(s->left), last = (int)ceil(s->left + s->scale) - 1, u;
    span item;

    if (first < 0) first = 0;
    if (last > v->width - 1) last = v->width - 1;
    if (x < first || x > last) continue;

    u = (int)(((double)x + 0.5 - s->left) / s->scale * (double)s->width);
    if (u > s->width - 1) u = s->width - 1;
    if (u < 0) u = 0;

    memset(&item, 0, sizeof(item));
    item.kind = KIND_SPRITE;
    item.code = CODE_UPRIGHT;
    item.distance = s->depth;
    item.top = s->top;
    item.bottom = s->bottom;
    item.u = u;
    item.sprite = (int)(index - 1);
    if (!pushed(out, &item)) return 0;
  }

  for (block = block_count; block > 0; block--) {
    from = starts[block - 1];
    to = block == block_count ? blocks->count : starts[block];

    for (index = from; index < to; index++) {
      if (!pushed(out, &blocks->items[index])) return 0;
    }
  }

  sort_by_distance(out->items, out->count);
  return 1;
}

static int span_texel(const view *v, const world *w, const sprite *sprites, const span *s,
                      double yc, unsigned char *pixel, double *distance) {
  const unsigned char *texel;

  switch (s->kind) {
    case KIND_WALL: {
      double z = v->eye + (v->horizon - yc) * s->factor;
      int story = (int)z, depth = (int)((z - (double)story) * (double)v->tile);
      int row = v->tile - 1 - (depth < v->tile - 1 ? depth : v->tile - 1);

      if (s->texture <= 0 || (size_t)s->texture > w->texture_count) return 0;
      texel = texel_of(w, v->tile, s->texture, row, s->u);
      if (texel[3] < 128) return 0;
      shaded(texel, s->shade, v, s->level, pixel);
      *distance = s->distance;
      return 1;
    }

    case KIND_CAP: {
      double below = yc - v->horizon;
      double away = s->lift * v->vertical / (below > TINY ? below : TINY);
      int u = (int)((v->px + s->ray_x * away - (double)s->cell_x) * (double)v->tile);
      int row = (int)((v->py + s->ray_y * away - (double)s->cell_y) * (double)v->tile);

      if (u > v->tile - 1) u = v->tile - 1;
      if (u < 0) u = 0;
      if (row > v->tile - 1) row = v->tile - 1;
      if (row < 0) row = 0;
      if (s->texture <= 0 || (size_t)s->texture > w->texture_count) return 0;

      texel = texel_of(w, v->tile, s->texture, row, u);
      if (texel[3] < 128) return 0;
      shaded(texel, 1.0, v, fog_level(v, away < v->range ? away : v->range), pixel);
      *distance = away;
      return 1;
    }

    default: {
      const sprite *image = &sprites[s->sprite];
      int row = (int)((yc - s->top) / image->tall * (double)image->height);

      if (row > image->height - 1) row = image->height - 1;
      if (row < 0) row = 0;

      texel = image->rgba + ((size_t)row * image->width + s->u) * 4;
      if (texel[3] < 128) return 0;
      memcpy(pixel, texel, 4);
      *distance = s->distance;
      return 1;
    }
  }
}

static int floor_texel(const view *v, const world *w, double ray_x, double ray_y, double yc,
                       unsigned char *pixel, double *distance) {
  double away = v->eye * v->vertical / (yc - v->horizon);
  double wx = v->px + ray_x * away, wy = v->py + ray_y * away;
  double cx = floor(wx), cy = floor(wy);
  int level = fog_level(v, away < v->range ? away : v->range);
  uint16_t floor_texture, count;
  uint32_t offset;

  *distance = away;

  if (!cell_at(w, (int)cx, (int)cy, &floor_texture, &count, &offset) ||
      (size_t)floor_texture > w->texture_count) {
    pixel[0] = v->void_color[0];
    pixel[1] = v->void_color[1];
    pixel[2] = v->void_color[2];
    pixel[3] = 255;
    return CODE_NONE;
  }

  shaded(texel_of(w, v->tile, floor_texture, (int)((wy - cy) * (double)v->tile),
                  (int)((wx - cx) * (double)v->tile)),
         1.0, v, level, pixel);
  return CODE_FLAT;
}

static void where_of(unsigned char *out, int code, double distance) {
  long value;

  if (code == CODE_NONE) {
    memset(out, 0, 4);
    return;
  }

  if (distance <= 0.0)
    value = 0;
  else if (distance >= (double)WHERE_MOST / 256.0)
    value = WHERE_MOST;
  else
    value = lround(distance * 256.0);

  out[0] = (unsigned char)code;
  out[1] = (unsigned char)(value >> 8);
  out[2] = (unsigned char)(value & 255);
  out[3] = 255;
}

static ERL_NIF_TERM render(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  ErlNifBinary sky;
  ERL_NIF_TERM pixels_term, limits_term, where_term, head, tail;
  const ERL_NIF_TERM *wanted;
  view v;
  world w;
  sprite *sprites = NULL;
  spans blocks = {NULL, 0, 0}, column = {NULL, 0, 0};
  size_t *starts = NULL;
  unsigned int sprite_count = 0, index = 0;
  unsigned char *pixels, *limits = NULL, *where = NULL;
  int arity, want_limits, want_where, x, y, ok = 1;

  if (argc != 6) return enif_make_badarg(env);
  if (!get_view(env, argv[0], &v)) return enif_make_badarg(env);
  if (!get_world(env, argv[1], argv[2], v.tile, &w)) return enif_make_badarg(env);
  if (!enif_inspect_binary(env, argv[4], &sky) || sky.size != (size_t)v.height * 4)
    return enif_make_badarg(env);
  if (!enif_get_tuple(env, argv[5], &arity, &wanted) || arity != 2) return enif_make_badarg(env);
  if (!enif_get_int(env, wanted[0], &want_limits)) return enif_make_badarg(env);
  if (!enif_get_int(env, wanted[1], &want_where)) return enif_make_badarg(env);
  if (!enif_get_list_length(env, argv[3], &sprite_count)) return enif_make_badarg(env);

  if (sprite_count > 0) {
    sprites = enif_alloc(sizeof(sprite) * sprite_count);
    tail = argv[3];

    while (ok && enif_get_list_cell(env, tail, &head, &tail)) {
      ok = get_sprite(env, head, &sprites[index]);
      index++;
    }
  }

  starts = enif_alloc(sizeof(size_t) * ((size_t)v.max_steps + 1));
  ok = ok && starts != NULL;

  pixels = enif_make_new_binary(env, (size_t)v.width * v.height * 4, &pixels_term);
  limits = enif_make_new_binary(env, want_limits ? (size_t)v.width * v.height * 4 : 0,
                                &limits_term);
  where = enif_make_new_binary(env, want_where ? (size_t)v.width * v.height * 4 : 0, &where_term);

  for (x = 0; ok && x < v.width; x++) {
    double camera_x = 2.0 * ((double)x + 0.5) / (double)v.width - 1.0;
    double ray_x = v.dx + v.rx * v.tan_half * camera_x;
    double ray_y = v.dy + v.ry * v.tan_half * camera_x;

    ok = column_spans(&v, &w, sprites, sprite_count, x, ray_x, ray_y, &blocks, starts, &column);

    for (y = 0; ok && y < v.height; y++) {
      size_t at = ((size_t)y * v.width + x) * 4, item;
      double yc = (double)y + 0.5, distance = NO_DEPTH;
      unsigned char *pixel = pixels + at;
      int code = CODE_NONE, found = 0;

      for (item = 0; item < column.count && !found; item++) {
        const span *s = &column.items[item];

        if (yc >= s->top && yc <= s->bottom &&
            span_texel(&v, &w, sprites, s, yc, pixel, &distance)) {
          code = s->code;
          found = 1;
        }
      }

      if (!found && yc <= v.horizon) {
        memcpy(pixel, sky.data + (size_t)y * 4, 4);
        distance = NO_DEPTH;
      } else if (!found) {
        code = floor_texel(&v, &w, ray_x, ray_y, yc, pixel, &distance);
      }

      if (want_limits) {
        float far = (float)distance;
        memcpy(limits + at, &far, 4);
      }

      if (want_where) where_of(where + at, distance >= NO_DEPTH ? CODE_NONE : code, distance);
    }
  }

  if (sprites != NULL) enif_free(sprites);
  if (starts != NULL) enif_free(starts);
  if (blocks.items != NULL) enif_free(blocks.items);
  if (column.items != NULL) enif_free(column.items);
  if (!ok) return enif_make_badarg(env);

  return enif_make_tuple3(env, pixels_term, limits_term, where_term);
}

static ERL_NIF_TERM available(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  (void)argc;
  (void)argv;
  return enif_make_atom(env, "true");
}

static ErlNifFunc funcs[] = {{"available?", 0, available, 0},
                             {"render", 6, render, ERL_NIF_DIRTY_JOB_CPU_BOUND}};

ERL_NIF_INIT(Elixir.Cauldron2D.Projection.FirstPerson.Native, funcs, NULL, NULL, NULL, NULL)
