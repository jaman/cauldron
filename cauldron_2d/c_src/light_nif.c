#include <erl_nif.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define CODE_NONE 0
#define CODE_FLAT 1
#define CODE_TOP 2
#define CODE_EAST 3
#define CODE_WEST 4
#define CODE_SOUTH 5
#define CODE_NORTH 6
#define CODE_UPRIGHT 7

#define FALLOFF_LINEAR 0
#define FALLOFF_SMOOTH 1
#define FALLOFF_SHARP 2
#define FALLOFF_CURVE 3

#define PLAN_GROUND 0
#define PLAN_EYE 1

#define VOID_HEIGHT 255
#define NO_CELL 0xFFFFFFFFu
#define NUDGE (1.0 / 1024.0)
#define SAMPLE_SCALE 4096.0
#define SAMPLE_MAX 65535
#define WHERE_SCALE 256.0
#define CURVE_POINTS 32
#define FAR 1.0e30

typedef struct {
  double x, y, z, red, green, blue, reach;
  int kind, shadow, points;
  double curve[CURVE_POINTS];
} light;

typedef struct {
  light *items;
  unsigned int count;
} lights;

typedef struct {
  int left, top, width, height, blend;
  const unsigned char *heights;
  const unsigned char *ambient;
  double constant[3];
} world;

typedef struct {
  double glow, shading;
  int bands, smooth, shadows;
} settings;

typedef struct {
  double level;
  int n, size, left, top, wide, tall;
  const unsigned char **chunks;
} lightmap;

typedef struct {
  int kind;
  double origin[3], origin_x[3], origin_y[3];
  double direction[3], direction_x[3], direction_y[3];
} plan;

typedef struct {
  int on;
  unsigned char color[3];
  double range;
  int levels;
} fog;

static const double normals[8][3] = {{0.0, 0.0, 0.0},  {0.0, 0.0, 1.0}, {0.0, 0.0, 1.0},
                                     {1.0, 0.0, 0.0},  {-1.0, 0.0, 0.0}, {0.0, 1.0, 0.0},
                                     {0.0, -1.0, 0.0}, {0.0, 0.0, 0.0}};

static int get_double(ErlNifEnv *env, ERL_NIF_TERM term, double *out) {
  long value;

  if (enif_get_double(env, term, out)) return 1;

  if (enif_get_long(env, term, &value)) {
    *out = (double)value;
    return 1;
  }

  return 0;
}

static int get_triple(ErlNifEnv *env, ERL_NIF_TERM term, double *out) {
  const ERL_NIF_TERM *field;
  int arity, index;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 3) return 0;

  for (index = 0; index < 3; index++) {
    if (!get_double(env, field[index], &out[index])) return 0;
  }

  return 1;
}

static int get_light(ErlNifEnv *env, ERL_NIF_TERM term, light *out) {
  const ERL_NIF_TERM *field;
  ErlNifBinary curve;
  double *slot[7];
  int arity, index;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 10) return 0;

  slot[0] = &out->x;
  slot[1] = &out->y;
  slot[2] = &out->z;
  slot[3] = &out->red;
  slot[4] = &out->green;
  slot[5] = &out->blue;
  slot[6] = &out->reach;

  for (index = 0; index < 7; index++) {
    if (!get_double(env, field[index], slot[index])) return 0;
  }

  if (out->reach <= 0.0) return 0;
  if (!enif_get_int(env, field[7], &out->kind)) return 0;
  if (out->kind < FALLOFF_LINEAR || out->kind > FALLOFF_CURVE) return 0;
  if (!enif_get_int(env, field[8], &out->shadow)) return 0;
  if (!enif_inspect_binary(env, field[9], &curve)) return 0;
  if (curve.size % sizeof(double) != 0) return 0;
  if (curve.size > sizeof(out->curve)) return 0;

  out->points = (int)(curve.size / sizeof(double));
  memcpy(out->curve, curve.data, curve.size);

  return out->kind != FALLOFF_CURVE || out->points > 0;
}

static int get_lights(ErlNifEnv *env, ERL_NIF_TERM list, lights *out) {
  ERL_NIF_TERM head, tail = list;
  unsigned int index = 0;

  out->items = NULL;
  out->count = 0;

  if (!enif_get_list_length(env, list, &out->count)) return 0;
  if (out->count == 0) return 1;

  out->items = enif_alloc(sizeof(light) * out->count);
  if (out->items == NULL) return 0;

  while (enif_get_list_cell(env, tail, &head, &tail)) {
    if (!get_light(env, head, &out->items[index])) return 0;
    index++;
  }

  return 1;
}

static void free_lights(lights *held) {
  if (held->items != NULL) enif_free(held->items);
  held->items = NULL;
}

static int get_world(ErlNifEnv *env, ERL_NIF_TERM term, world *out) {
  const ERL_NIF_TERM *field;
  ErlNifBinary heights, ambient;
  int arity;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 7) return 0;
  if (!enif_get_int(env, field[0], &out->left)) return 0;
  if (!enif_get_int(env, field[1], &out->top)) return 0;
  if (!enif_get_int(env, field[2], &out->width)) return 0;
  if (!enif_get_int(env, field[3], &out->height)) return 0;
  if (out->width <= 0 || out->height <= 0) return 0;
  if (!enif_inspect_binary(env, field[4], &heights)) return 0;
  if (heights.size != (size_t)out->width * out->height) return 0;
  out->heights = heights.data;

  if (enif_inspect_binary(env, field[5], &ambient)) {
    if (ambient.size != (size_t)out->width * out->height * 3) return 0;
    out->ambient = ambient.data;
  } else if (get_triple(env, field[5], out->constant)) {
    out->ambient = NULL;
  } else {
    return 0;
  }

  return enif_get_int(env, field[6], &out->blend);
}

static int get_settings(ErlNifEnv *env, ERL_NIF_TERM term, settings *out) {
  const ERL_NIF_TERM *field;
  int arity;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 5) return 0;
  if (!get_double(env, field[0], &out->glow)) return 0;
  if (!get_double(env, field[1], &out->shading)) return 0;
  if (!enif_get_int(env, field[2], &out->bands)) return 0;
  if (!enif_get_int(env, field[3], &out->smooth)) return 0;
  return enif_get_int(env, field[4], &out->shadows);
}

static int get_plan(ErlNifEnv *env, ERL_NIF_TERM term, plan *out) {
  const ERL_NIF_TERM *field;
  double *slot[6];
  int arity, index;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 7) return 0;
  if (!enif_get_int(env, field[0], &out->kind)) return 0;

  slot[0] = out->origin;
  slot[1] = out->origin_x;
  slot[2] = out->origin_y;
  slot[3] = out->direction;
  slot[4] = out->direction_x;
  slot[5] = out->direction_y;

  for (index = 0; index < 6; index++) {
    if (!get_triple(env, field[index + 1], slot[index])) return 0;
  }

  return 1;
}

static int get_fog(ErlNifEnv *env, ERL_NIF_TERM term, fog *out) {
  const ERL_NIF_TERM *field;
  int arity, index, value;

  out->on = 0;
  if (enif_is_atom(env, term)) return 1;
  if (!enif_get_tuple(env, term, &arity, &field) || arity != 5) return 0;

  for (index = 0; index < 3; index++) {
    if (!enif_get_int(env, field[index], &value) || value < 0 || value > 255) return 0;
    out->color[index] = (unsigned char)value;
  }

  if (!get_double(env, field[3], &out->range) || out->range <= 0.0) return 0;
  if (!enif_get_int(env, field[4], &out->levels) || out->levels <= 0) return 0;

  out->on = 1;
  return 1;
}

static int get_map(ErlNifEnv *env, ERL_NIF_TERM term, lightmap *out) {
  const ERL_NIF_TERM *field, *chunk;
  ErlNifBinary data;
  int arity, count, index;

  out->chunks = NULL;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 8) return 0;
  if (!get_double(env, field[0], &out->level)) return 0;
  if (!enif_get_int(env, field[1], &out->n) || out->n <= 0) return 0;
  if (!enif_get_int(env, field[2], &out->size) || out->size <= 0) return 0;
  if (!enif_get_int(env, field[3], &out->left)) return 0;
  if (!enif_get_int(env, field[4], &out->top)) return 0;
  if (!enif_get_int(env, field[5], &out->wide) || out->wide <= 0) return 0;
  if (!enif_get_int(env, field[6], &out->tall) || out->tall <= 0) return 0;
  if (!enif_get_tuple(env, field[7], &count, &chunk)) return 0;
  if (count != out->wide * out->tall) return 0;

  out->chunks = enif_alloc(sizeof(unsigned char *) * (size_t)count);
  if (out->chunks == NULL) return 0;

  for (index = 0; index < count; index++) {
    if (enif_inspect_binary(env, chunk[index], &data)) {
      if (data.size < (size_t)out->size * out->size * 4) return 0;
      out->chunks[index] = data.data;
    } else {
      out->chunks[index] = NULL;
    }
  }

  return 1;
}

static inline int clamp_int(int value, int low, int high) {
  if (value < low) return low;
  if (value > high) return high;
  return value;
}

static inline double clamp_unit(double value) {
  if (value < 0.0) return 0.0;
  if (value > 1.0) return 1.0;
  return value;
}

static inline unsigned char byte_of(double value) {
  long rounded = lround(value);

  if (rounded < 0) return 0;
  if (rounded > 255) return 255;
  return (unsigned char)rounded;
}

static inline int floor_div(int value, int divisor) {
  return (int)floor((double)value / (double)divisor);
}

static inline int raw_height(const world *w, int x, int y) {
  int column = x - w->left;
  int row = y - w->top;

  if (column < 0 || row < 0 || column >= w->width || row >= w->height) return 0;
  return w->heights[(size_t)row * w->width + column];
}

static inline int height_at(const world *w, int x, int y) {
  int value = raw_height(w, x, y);
  return value == VOID_HEIGHT ? 0 : value;
}

static inline int void_at(const world *w, int x, int y) {
  return raw_height(w, x, y) == VOID_HEIGHT;
}

static inline double ambient_cell(const world *w, int column, int row, int channel) {
  return (double)w->ambient[((size_t)row * w->width + column) * 3 + channel] / 255.0;
}

static void ambient_at(const world *w, double px, double py, double out[3]) {
  double gx, gy, x0, y0, fx, fy, a, b, c, d, upper, lower;
  int channel, c0, c1, r0, r1;

  if (w->ambient == NULL) {
    out[0] = w->constant[0];
    out[1] = w->constant[1];
    out[2] = w->constant[2];
    return;
  }

  if (!w->blend) {
    c0 = clamp_int((int)floor(px) - w->left, 0, w->width - 1);
    r0 = clamp_int((int)floor(py) - w->top, 0, w->height - 1);

    for (channel = 0; channel < 3; channel++) out[channel] = ambient_cell(w, c0, r0, channel);
    return;
  }

  gx = px - (double)w->left - 0.5;
  gy = py - (double)w->top - 0.5;
  x0 = floor(gx);
  y0 = floor(gy);
  fx = gx - x0;
  fy = gy - y0;
  c0 = clamp_int((int)x0, 0, w->width - 1);
  c1 = clamp_int((int)x0 + 1, 0, w->width - 1);
  r0 = clamp_int((int)y0, 0, w->height - 1);
  r1 = clamp_int((int)y0 + 1, 0, w->height - 1);

  for (channel = 0; channel < 3; channel++) {
    a = ambient_cell(w, c0, r0, channel);
    b = ambient_cell(w, c1, r0, channel);
    c = ambient_cell(w, c0, r1, channel);
    d = ambient_cell(w, c1, r1, channel);
    upper = a + (b - a) * fx;
    lower = c + (d - c) * fx;
    out[channel] = upper + (lower - upper) * fy;
  }
}

static double falloff(const light *l, double q) {
  double w, position;
  int index;

  switch (l->kind) {
    case FALLOFF_LINEAR:
      return 1.0 - q;

    case FALLOFF_SMOOTH:
      w = 1.0 - q * q;
      return w * w;

    case FALLOFF_SHARP:
      w = 1.0 - q;
      return w * w;

    default:
      if (l->points == 1) return l->curve[0];
      position = q * (double)(l->points - 1);
      index = (int)floor(position);
      if (index >= l->points - 1) return l->curve[l->points - 1];
      return l->curve[index] + (l->curve[index + 1] - l->curve[index]) * (position - (double)index);
  }
}

static int blocked(const world *w, double ax, double ay, double az, double bx, double by,
                   double bz) {
  int x = (int)floor(ax), y = (int)floor(ay);
  int end_x = (int)floor(bx), end_y = (int)floor(by);
  double dx = bx - ax, dy = by - ay, dz = bz - az;
  int step_x = dx > 0.0 ? 1 : -1;
  int step_y = dy > 0.0 ? 1 : -1;
  double delta_x = dx != 0.0 ? fabs(1.0 / dx) : FAR;
  double delta_y = dy != 0.0 ? fabs(1.0 / dy) : FAR;
  double max_x = dx > 0.0 ? ((double)(x + 1) - ax) * delta_x
                          : (dx < 0.0 ? (ax - (double)x) * delta_x : FAR);
  double max_y = dy > 0.0 ? ((double)(y + 1) - ay) * delta_y
                          : (dy < 0.0 ? (ay - (double)y) * delta_y : FAR);
  double t = 0.0, leave, enter_z, leave_z, low;
  int steps = abs(end_x - x) + abs(end_y - y) + 1, index;

  for (index = 0; index <= steps; index++) {
    if (x == end_x && y == end_y) return 0;

    leave = max_x < max_y ? max_x : max_y;
    if (leave > 1.0) leave = 1.0;
    enter_z = az + t * dz;
    leave_z = az + leave * dz;
    low = enter_z < leave_z ? enter_z : leave_z;

    if ((double)height_at(w, x, y) > low) return 1;
    if (leave >= 1.0) return 0;

    if (max_x < max_y) {
      t = max_x;
      max_x += delta_x;
      x += step_x;
    } else {
      t = max_y;
      max_y += delta_y;
      y += step_y;
    }
  }

  return 0;
}

static void gather(const lights *held, const world *w, const settings *s, const double p[3],
                   int code, double sum[3]) {
  const double *n = normals[code];
  int faced = code >= CODE_FLAT && code <= CODE_NORTH;
  unsigned int index;

  for (index = 0; index < held->count; index++) {
    const light *l = &held->items[index];
    double dx = l->x - p[0], dy = l->y - p[1], dz = l->z - p[2];
    double distance_squared = dx * dx + dy * dy + dz * dz;
    double distance, strength, facing = 1.0, along, weight;
    int casts = s->shadows && l->shadow;

    if (distance_squared >= l->reach * l->reach) continue;

    distance = sqrt(distance_squared);
    strength = falloff(l, distance / l->reach);
    if (strength <= 0.0) continue;

    if (faced) {
      along = distance > 0.0 ? (n[0] * dx + n[1] * dy + n[2] * dz) / distance : 1.0;

      if (along < 0.0) {
        if (casts) continue;
        along = 0.0;
      }

      if (s->shading > 0.0) {
        facing = 1.0 - s->shading * (1.0 - along);
        if (facing <= 0.0) continue;
      }
    }

    if (casts && blocked(w, p[0] + n[0] * NUDGE, p[1] + n[1] * NUDGE, p[2] + n[2] * NUDGE, l->x,
                         l->y, l->z))
      continue;

    weight = strength * facing;
    sum[0] += l->red * weight;
    sum[1] += l->green * weight;
    sum[2] += l->blue * weight;
  }
}

static inline unsigned char lit(unsigned char value, double ambient, double lamp,
                                const settings *s) {
  double total;

  if (s->bands > 0) lamp = floor(lamp * (double)s->bands + 0.5) / (double)s->bands;
  total = ambient + lamp;
  return byte_of((double)value * total + s->glow * 255.0 * lamp);
}

static inline unsigned char fogged(unsigned char value, unsigned char color, double mix) {
  return byte_of((double)value + ((double)color - (double)value) * mix);
}

static inline int side_of(int code) { return code >= CODE_EAST && code <= CODE_NORTH; }

static int owner(int code, const double p[3], int *cx, int *cy) {
  switch (code) {
    case CODE_FLAT:
    case CODE_TOP:
      *cx = (int)floor(p[0]);
      *cy = (int)floor(p[1]);
      return 1;
    case CODE_EAST:
      *cx = (int)floor(p[0] - 0.5);
      *cy = (int)floor(p[1]);
      return 1;
    case CODE_WEST:
      *cx = (int)floor(p[0] + 0.5);
      *cy = (int)floor(p[1]);
      return 1;
    case CODE_SOUTH:
      *cx = (int)floor(p[0]);
      *cy = (int)floor(p[1] - 0.5);
      return 1;
    case CODE_NORTH:
      *cx = (int)floor(p[0]);
      *cy = (int)floor(p[1] + 0.5);
      return 1;
    default:
      return 0;
  }
}

static inline double sample_at(const unsigned char *data, size_t sample, int channel) {
  uint16_t value;
  memcpy(&value, data + (sample * 3 + (size_t)channel) * 2, 2);
  return (double)value;
}

static int tabled(const world *w, int code, const double p[3]) {
  int cx, cy;

  if (!owner(code, p, &cx, &cy)) return 0;
  if (side_of(code)) return height_at(w, cx, cy) > 0;
  return 1;
}

static void looked_up(const lightmap *m, const world *w, int smooth, const double p[3], int code,
                      double sum[3]) {
  const unsigned char *chunk, *data;
  int cx, cy, chunk_x, chunk_y, local, columns, rows, i, j, channel, stories;
  uint32_t offset;
  size_t base;
  double u, v, gu, gv, fu, fv, a, b, c, d, upper, lower, scale = m->level / SAMPLE_SCALE;

  if (!owner(code, p, &cx, &cy)) return;

  chunk_x = floor_div(cx, m->size) - m->left;
  chunk_y = floor_div(cy, m->size) - m->top;
  if (chunk_x < 0 || chunk_y < 0 || chunk_x >= m->wide || chunk_y >= m->tall) return;

  chunk = m->chunks[(size_t)chunk_y * m->wide + chunk_x];
  if (chunk == NULL) return;

  local = (cy - (chunk_y + m->top) * m->size) * m->size + (cx - (chunk_x + m->left) * m->size);
  memcpy(&offset, chunk + (size_t)local * 4, 4);
  if (offset == NO_CELL) return;

  data = chunk + (size_t)m->size * m->size * 4;
  columns = m->n + 1;
  base = offset;

  if (side_of(code)) {
    stories = height_at(w, cx, cy);
    rows = m->n * stories + 1;
    base += (size_t)columns * columns + (size_t)(code - CODE_EAST) * columns * rows;
    u = (code == CODE_EAST || code == CODE_WEST) ? p[1] - (double)cy : p[0] - (double)cx;
    v = p[2];
  } else {
    rows = columns;
    u = p[0] - (double)cx;
    v = p[1] - (double)cy;
  }

  gu = u * (double)m->n;
  gv = v * (double)m->n;

  if (!smooth) {
    i = clamp_int((int)floor(gu + 0.5), 0, columns - 1);
    j = clamp_int((int)floor(gv + 0.5), 0, rows - 1);

    for (channel = 0; channel < 3; channel++)
      sum[channel] += sample_at(data, base + (size_t)j * columns + i, channel) * scale;
    return;
  }

  i = clamp_int((int)floor(gu), 0, columns - 2);
  j = clamp_int((int)floor(gv), 0, rows - 2);
  fu = clamp_unit(gu - (double)i);
  fv = clamp_unit(gv - (double)j);

  for (channel = 0; channel < 3; channel++) {
    a = sample_at(data, base + (size_t)j * columns + i, channel);
    b = sample_at(data, base + (size_t)j * columns + i + 1, channel);
    c = sample_at(data, base + (size_t)(j + 1) * columns + i, channel);
    d = sample_at(data, base + (size_t)(j + 1) * columns + i + 1, channel);
    upper = a + (b - a) * fu;
    lower = c + (d - c) * fu;
    sum[channel] += (upper + (lower - upper) * fv) * scale;
  }
}

static inline uint16_t quantized(double value) {
  long rounded = lround(value * SAMPLE_SCALE);

  if (rounded < 0) return 0;
  if (rounded > SAMPLE_MAX) return SAMPLE_MAX;
  return (uint16_t)rounded;
}

static void store(unsigned char *data, size_t sample, const double sum[3]) {
  uint16_t value;
  int channel;

  for (channel = 0; channel < 3; channel++) {
    value = quantized(sum[channel]);
    memcpy(data + (sample * 3 + (size_t)channel) * 2, &value, 2);
  }
}

static size_t cell_samples(int n, int stories) {
  size_t columns = (size_t)n + 1;
  size_t samples = columns * columns;

  if (stories > 0) samples += 4 * columns * ((size_t)n * stories + 1);
  return samples;
}

static void bake_top(unsigned char *data, size_t base, int cx, int cy, int stories, int n,
                     const lights *held, const world *w, const settings *s) {
  double p[3], sum[3];
  int i, j;

  for (j = 0; j <= n; j++) {
    for (i = 0; i <= n; i++) {
      p[0] = (double)cx + (double)i / (double)n;
      p[1] = (double)cy + (double)j / (double)n;
      p[2] = (double)stories;
      sum[0] = sum[1] = sum[2] = 0.0;
      gather(held, w, s, p, CODE_TOP, sum);
      store(data, base + (size_t)j * (n + 1) + i, sum);
    }
  }
}

static void face_point(int code, int cx, int cy, double along, double z, double p[3]) {
  switch (code) {
    case CODE_EAST:
      p[0] = (double)(cx + 1);
      p[1] = (double)cy + along;
      break;
    case CODE_WEST:
      p[0] = (double)cx;
      p[1] = (double)cy + along;
      break;
    case CODE_SOUTH:
      p[0] = (double)cx + along;
      p[1] = (double)(cy + 1);
      break;
    default:
      p[0] = (double)cx + along;
      p[1] = (double)cy;
      break;
  }

  p[2] = z;
}

static int neighbor_height(const world *w, int code, int cx, int cy) {
  switch (code) {
    case CODE_EAST:
      return height_at(w, cx + 1, cy);
    case CODE_WEST:
      return height_at(w, cx - 1, cy);
    case CODE_SOUTH:
      return height_at(w, cx, cy + 1);
    default:
      return height_at(w, cx, cy - 1);
  }
}

static void bake_side(unsigned char *data, size_t base, int code, int cx, int cy, int stories,
                      int n, const lights *held, const world *w, const settings *s) {
  double p[3], sum[3], z;
  int i, j, rows = n * stories + 1, hidden = neighbor_height(w, code, cx, cy);

  for (j = 0; j < rows; j++) {
    z = (double)j / (double)n;

    for (i = 0; i <= n; i++) {
      sum[0] = sum[1] = sum[2] = 0.0;

      if (z >= (double)hidden) {
        face_point(code, cx, cy, (double)i / (double)n, z, p);
        gather(held, w, s, p, code, sum);
      }

      store(data, base + (size_t)j * (n + 1) + i, sum);
    }
  }
}

static ERL_NIF_TERM bake(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  const ERL_NIF_TERM *field;
  ERL_NIF_TERM result;
  world w;
  lights held;
  settings s;
  unsigned char *out, *data;
  uint32_t *offsets;
  int arity, chunk_x, chunk_y, size, n, row, column, cx, cy, stories, code, local;
  size_t total = 0, header, base, columns;

  if (argc != 5) return enif_make_badarg(env);
  if (!enif_get_tuple(env, argv[0], &arity, &field) || arity != 3) return enif_make_badarg(env);
  if (!enif_get_int(env, field[0], &chunk_x)) return enif_make_badarg(env);
  if (!enif_get_int(env, field[1], &chunk_y)) return enif_make_badarg(env);
  if (!enif_get_int(env, field[2], &size) || size <= 0) return enif_make_badarg(env);
  if (!get_world(env, argv[1], &w)) return enif_make_badarg(env);
  if (!enif_get_int(env, argv[3], &n) || n <= 0) return enif_make_badarg(env);
  if (!get_settings(env, argv[4], &s)) return enif_make_badarg(env);
  if (!get_lights(env, argv[2], &held)) {
    free_lights(&held);
    return enif_make_badarg(env);
  }

  header = (size_t)size * size * 4;
  offsets = enif_alloc(header);

  for (row = 0; row < size; row++) {
    for (column = 0; column < size; column++) {
      local = row * size + column;
      cx = chunk_x * size + column;
      cy = chunk_y * size + row;

      if (void_at(&w, cx, cy)) {
        offsets[local] = NO_CELL;
      } else {
        offsets[local] = (uint32_t)total;
        total += cell_samples(n, height_at(&w, cx, cy));
      }
    }
  }

  out = enif_make_new_binary(env, header + total * 6, &result);
  memcpy(out, offsets, header);
  data = out + header;
  columns = (size_t)n + 1;

  for (row = 0; row < size; row++) {
    for (column = 0; column < size; column++) {
      local = row * size + column;
      if (offsets[local] == NO_CELL) continue;

      cx = chunk_x * size + column;
      cy = chunk_y * size + row;
      stories = height_at(&w, cx, cy);
      base = offsets[local];
      bake_top(data, base, cx, cy, stories, n, &held, &w, &s);

      for (code = CODE_EAST; stories > 0 && code <= CODE_NORTH; code++) {
        bake_side(data,
                  base + columns * columns +
                      (size_t)(code - CODE_EAST) * columns * ((size_t)n * stories + 1),
                  code, cx, cy, stories, n, &held, &w, &s);
      }
    }
  }

  enif_free(offsets);
  free_lights(&held);
  return result;
}

static void point_of(const plan *rays, int column, int row, double value, double p[3]) {
  double origin, direction, along;
  int axis;
  double direction_z = rays->direction[2] + (double)column * rays->direction_x[2] +
                       (double)row * rays->direction_y[2];

  if (rays->kind == PLAN_GROUND)
    along = direction_z != 0.0 ? value / direction_z : 0.0;
  else
    along = value;

  for (axis = 0; axis < 3; axis++) {
    origin = rays->origin[axis] + (double)column * rays->origin_x[axis] +
             (double)row * rays->origin_y[axis];
    direction = rays->direction[axis] + (double)column * rays->direction_x[axis] +
                (double)row * rays->direction_y[axis];
    p[axis] = origin + along * direction;
  }

  if (rays->kind == PLAN_GROUND) p[2] = value;
}

static int placed(const world *w, int code, double p[3]) {
  switch (code) {
    case CODE_FLAT:
      if (void_at(w, (int)floor(p[0]), (int)floor(p[1]))) return 0;
      p[2] = (double)height_at(w, (int)floor(p[0]), (int)floor(p[1]));
      return 1;
    case CODE_EAST:
    case CODE_WEST:
      p[0] = floor(p[0] + 0.5);
      return 1;
    case CODE_SOUTH:
    case CODE_NORTH:
      p[1] = floor(p[1] + 0.5);
      return 1;
    default:
      return 1;
  }
}

static ERL_NIF_TERM shade(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  ErlNifBinary pixels, where;
  ERL_NIF_TERM result, marked, head, tail;
  const ERL_NIF_TERM *size, *scene;
  plan rays;
  world w;
  settings s;
  fog mist;
  lights exact, upright;
  lightmap *maps = NULL;
  unsigned int map_count = 0, map_index;
  unsigned char *out, *out_where = NULL;
  int width, height, column, row, code, channel, level, arity, ok = 1;
  double value, p[3], ambient[3], lamp[3], mix;
  size_t offset;

  if (argc != 6) return enif_make_badarg(env);
  if (!enif_inspect_binary(env, argv[0], &pixels)) return enif_make_badarg(env);
  if (!enif_get_tuple(env, argv[1], &arity, &size) || arity != 2) return enif_make_badarg(env);
  if (!enif_get_int(env, size[0], &width) || width <= 0) return enif_make_badarg(env);
  if (!enif_get_int(env, size[1], &height) || height <= 0) return enif_make_badarg(env);
  if (pixels.size != (size_t)width * height * 4) return enif_make_badarg(env);
  if (!enif_inspect_binary(env, argv[2], &where)) return enif_make_badarg(env);
  if (where.size != 0 && where.size != pixels.size) return enif_make_badarg(env);
  if (!get_plan(env, argv[3], &rays)) return enif_make_badarg(env);
  if (!enif_get_tuple(env, argv[4], &arity, &scene) || arity != 5) return enif_make_badarg(env);
  if (!get_world(env, scene[0], &w)) return enif_make_badarg(env);
  if (!get_settings(env, scene[4], &s)) return enif_make_badarg(env);
  if (!get_fog(env, argv[5], &mist)) return enif_make_badarg(env);
  if (!enif_get_list_length(env, scene[1], &map_count)) return enif_make_badarg(env);

  exact.items = NULL;
  upright.items = NULL;

  if (map_count > 0) {
    maps = enif_alloc(sizeof(lightmap) * map_count);
    memset(maps, 0, sizeof(lightmap) * map_count);
    tail = scene[1];
    map_index = 0;

    while (ok && enif_get_list_cell(env, tail, &head, &tail)) {
      ok = get_map(env, head, &maps[map_index]);
      map_index++;
    }
  }

  ok = ok && get_lights(env, scene[2], &exact) && get_lights(env, scene[3], &upright);

  if (ok) {
    out = enif_make_new_binary(env, pixels.size, &result);
    memcpy(out, pixels.data, pixels.size);

    if (where.size != 0) {
      out_where = enif_make_new_binary(env, where.size, &marked);
      memcpy(out_where, where.data, where.size);
    } else {
      out_where = enif_make_new_binary(env, 0, &marked);
    }

    for (row = 0; row < height; row++) {
      for (column = 0; column < width; column++) {
        offset = ((size_t)row * width + column) * 4;

        if (where.size != 0) {
          code = where.data[offset];
          value = (double)(where.data[offset + 1] * 256 + where.data[offset + 2]) / WHERE_SCALE;
        } else {
          code = CODE_FLAT;
          value = 0.0;
        }

        if (code == CODE_NONE || code > CODE_UPRIGHT) continue;

        point_of(&rays, column, row, value, p);
        if (!placed(&w, code, p)) continue;

        ambient_at(&w, p[0], p[1], ambient);
        lamp[0] = lamp[1] = lamp[2] = 0.0;

        if (tabled(&w, code, p)) {
          for (map_index = 0; map_index < map_count; map_index++)
            looked_up(&maps[map_index], &w, s.smooth, p, code, lamp);
        } else {
          gather(&upright, &w, &s, p, code, lamp);
        }

        gather(&exact, &w, &s, p, code, lamp);

        for (channel = 0; channel < 3; channel++)
          out[offset + channel] = lit(out[offset + channel], ambient[channel], lamp[channel], &s);

        if (mist.on && rays.kind == PLAN_EYE) {
          level = (int)((value > 0.0 ? value : 0.0) / mist.range * (double)mist.levels);
          if (level > mist.levels) level = mist.levels;
          mix = (double)level / (double)mist.levels;

          for (channel = 0; channel < 3; channel++)
            out[offset + channel] = fogged(out[offset + channel], mist.color[channel], mix);
        }

        if (where.size != 0) out_where[offset] = CODE_NONE;
      }
    }
  }

  for (map_index = 0; maps != NULL && map_index < map_count; map_index++) {
    if (maps[map_index].chunks != NULL) enif_free((void *)maps[map_index].chunks);
  }

  if (maps != NULL) enif_free(maps);
  free_lights(&exact);
  free_lights(&upright);

  if (!ok) return enif_make_badarg(env);
  return enif_make_tuple2(env, result, marked);
}

static ERL_NIF_TERM light_pixels(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  ErlNifBinary pixels, values;
  ERL_NIF_TERM result;
  const ERL_NIF_TERM *field;
  settings s;
  unsigned char *out;
  double given[6];
  size_t count, index;
  int arity, channel;

  if (argc != 3) return enif_make_badarg(env);
  if (!enif_inspect_binary(env, argv[0], &pixels) || pixels.size % 4 != 0)
    return enif_make_badarg(env);
  if (!enif_inspect_binary(env, argv[1], &values)) return enif_make_badarg(env);

  count = pixels.size / 4;
  if (values.size != count * sizeof(given)) return enif_make_badarg(env);
  if (!enif_get_tuple(env, argv[2], &arity, &field) || arity != 2) return enif_make_badarg(env);
  if (!get_double(env, field[0], &s.glow)) return enif_make_badarg(env);
  if (!enif_get_int(env, field[1], &s.bands)) return enif_make_badarg(env);

  out = enif_make_new_binary(env, pixels.size, &result);
  memcpy(out, pixels.data, pixels.size);

  for (index = 0; index < count; index++) {
    memcpy(given, values.data + index * sizeof(given), sizeof(given));

    for (channel = 0; channel < 3; channel++)
      out[index * 4 + channel] = lit(out[index * 4 + channel], given[channel], given[channel + 3], &s);
  }

  return result;
}

static ERL_NIF_TERM available(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  (void)argc;
  (void)argv;
  return enif_make_atom(env, "true");
}

static ErlNifFunc funcs[] = {{"available?", 0, available, 0},
                             {"light", 3, light_pixels, ERL_NIF_DIRTY_JOB_CPU_BOUND},
                             {"bake", 5, bake, ERL_NIF_DIRTY_JOB_CPU_BOUND},
                             {"shade", 6, shade, ERL_NIF_DIRTY_JOB_CPU_BOUND}};

ERL_NIF_INIT(Elixir.Cauldron2D.Projection.Lighting.Native, funcs, NULL, NULL, NULL, NULL)
