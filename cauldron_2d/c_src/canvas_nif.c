#include <erl_nif.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

typedef struct {
  const unsigned char *runs;
  size_t size;
  int x, y, veil;
  double opacity;
} stamp;

typedef struct {
  unsigned char *seen;
  unsigned char *below;
} veil;

static int get_double(ErlNifEnv *env, ERL_NIF_TERM term, double *out) {
  long value;

  if (enif_get_double(env, term, out)) return 1;

  if (enif_get_long(env, term, &value)) {
    *out = (double)value;
    return 1;
  }

  return 0;
}

static int get_stamp(ErlNifEnv *env, ERL_NIF_TERM term, stamp *out) {
  const ERL_NIF_TERM *field;
  ErlNifBinary runs;
  int arity;

  if (!enif_get_tuple(env, term, &arity, &field) || arity != 5) return 0;
  if (!enif_inspect_binary(env, field[0], &runs)) return 0;
  if (!enif_get_int(env, field[1], &out->x)) return 0;
  if (!enif_get_int(env, field[2], &out->y)) return 0;
  if (!get_double(env, field[3], &out->opacity)) return 0;
  if (!enif_get_int(env, field[4], &out->veil)) return 0;

  out->runs = runs.data;
  out->size = runs.size;
  return out->opacity >= 0.0 && out->opacity <= 1.0;
}

static inline unsigned char mixed(unsigned char above, unsigned char below, double opacity) {
  long rounded = lround((double)above * opacity + (double)below * (1.0 - opacity));

  if (rounded < 0) return 0;
  if (rounded > 255) return 255;
  return (unsigned char)rounded;
}

static void veiled(unsigned char *target, const unsigned char *pixels, size_t at, int count,
                   veil *held, double opacity) {
  int index, channel;

  for (index = 0; index < count; index++) {
    size_t pixel = at + (size_t)index;

    if (!held->seen[pixel]) {
      memcpy(held->below + pixel * 4, target + (size_t)index * 4, 4);
      held->seen[pixel] = 1;
    }

    for (channel = 0; channel < 3; channel++) {
      target[index * 4 + channel] =
          mixed(pixels[index * 4 + channel], held->below[pixel * 4 + channel], opacity);
    }

    target[index * 4 + 3] = 255;
  }
}

static int laid(unsigned char *out, int width, int height, const stamp *s, veil *held) {
  size_t at = 0;
  int32_t header[3];

  while (at < s->size) {
    int row, column, count, from, to, index, channel;
    const unsigned char *pixels;
    unsigned char *target;

    if (s->size - at < sizeof(header)) return 0;
    memcpy(header, s->runs + at, sizeof(header));
    at += sizeof(header);

    if (header[2] < 0 || s->size - at < (size_t)header[2] * 4) return 0;
    pixels = s->runs + at;
    at += (size_t)header[2] * 4;

    row = header[0] + s->y;
    column = header[1] + s->x;
    count = header[2];
    if (row < 0 || row >= height) continue;

    from = column < 0 ? -column : 0;
    to = column + count > width ? width - column : count;
    if (to <= from) continue;

    target = out + ((size_t)row * width + column + from) * 4;

    if (s->veil) {
      veiled(target, pixels + (size_t)from * 4, (size_t)row * width + column + from, to - from,
             held, s->opacity);
      continue;
    }

    if (s->opacity >= 1.0) {
      memcpy(target, pixels + (size_t)from * 4, (size_t)(to - from) * 4);
      continue;
    }

    for (index = 0; index < to - from; index++) {
      for (channel = 0; channel < 3; channel++) {
        target[index * 4 + channel] =
            mixed(pixels[(from + index) * 4 + channel], target[index * 4 + channel], s->opacity);
      }

      target[index * 4 + 3] = 255;
    }
  }

  return 1;
}

static ERL_NIF_TERM composite(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  ErlNifBinary base;
  ERL_NIF_TERM result, head, tail;
  unsigned char *out;
  stamp s;
  veil held = {NULL, NULL};
  int width, height, ok = 1;

  if (argc != 4) return enif_make_badarg(env);
  if (!enif_inspect_binary(env, argv[0], &base)) return enif_make_badarg(env);
  if (!enif_get_int(env, argv[1], &width) || width <= 0) return enif_make_badarg(env);
  if (!enif_get_int(env, argv[2], &height) || height <= 0) return enif_make_badarg(env);
  if (base.size != (size_t)width * height * 4) return enif_make_badarg(env);
  if (!enif_is_list(env, argv[3])) return enif_make_badarg(env);

  out = enif_make_new_binary(env, base.size, &result);
  memcpy(out, base.data, base.size);
  tail = argv[3];

  while (ok && enif_get_list_cell(env, tail, &head, &tail)) {
    ok = get_stamp(env, head, &s);

    if (ok && s.veil && held.seen == NULL) {
      held.seen = enif_alloc((size_t)width * height);
      held.below = enif_alloc((size_t)width * height * 4);
      ok = held.seen != NULL && held.below != NULL;
      if (ok) memset(held.seen, 0, (size_t)width * height);
    }

    ok = ok && laid(out, width, height, &s, &held);
  }

  if (held.seen != NULL) enif_free(held.seen);
  if (held.below != NULL) enif_free(held.below);
  if (!ok) return enif_make_badarg(env);
  return result;
}

static ERL_NIF_TERM available(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
  (void)argc;
  (void)argv;
  return enif_make_atom(env, "true");
}

static ErlNifFunc funcs[] = {{"available?", 0, available, 0},
                             {"composite", 4, composite, ERL_NIF_DIRTY_JOB_CPU_BOUND}};

ERL_NIF_INIT(Elixir.Cauldron2D.Projection.Canvas.Native, funcs, NULL, NULL, NULL, NULL)
