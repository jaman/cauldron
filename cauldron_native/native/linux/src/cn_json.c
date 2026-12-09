#include "cn_json.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *data;
    size_t length;
    size_t pos;
} CnJsonParser;

static CnJsonValue *parse_value(CnJsonParser *p);

static char *cn_strndup_local(const char *src, size_t n) {
    char *out = malloc(n + 1);
    if (!out) return NULL;
    memcpy(out, src, n);
    out[n] = '\0';
    return out;
}

static CnJsonValue *alloc_value(CnJsonType type) {
    CnJsonValue *val = calloc(1, sizeof(CnJsonValue));
    if (val) val->type = type;
    return val;
}

static void skip_ws(CnJsonParser *p) {
    while (p->pos < p->length && isspace((unsigned char)p->data[p->pos])) {
        p->pos++;
    }
}

static bool consume(CnJsonParser *p, const char *literal) {
    size_t len = strlen(literal);
    if (p->pos + len > p->length) return false;
    if (memcmp(p->data + p->pos, literal, len) != 0) return false;
    p->pos += len;
    return true;
}

static int hex_digit(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static void append_utf8(char **buf, size_t *len, size_t *cap, uint32_t cp) {
    if (*len + 5 > *cap) {
        size_t next = (*cap == 0) ? 64 : (*cap * 2);
        char *grown = realloc(*buf, next);
        if (!grown) return;
        *buf = grown;
        *cap = next;
    }
    if (cp < 0x80) {
        (*buf)[(*len)++] = (char)cp;
    } else if (cp < 0x800) {
        (*buf)[(*len)++] = (char)(0xC0 | (cp >> 6));
        (*buf)[(*len)++] = (char)(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
        (*buf)[(*len)++] = (char)(0xE0 | (cp >> 12));
        (*buf)[(*len)++] = (char)(0x80 | ((cp >> 6) & 0x3F));
        (*buf)[(*len)++] = (char)(0x80 | (cp & 0x3F));
    } else {
        (*buf)[(*len)++] = (char)(0xF0 | (cp >> 18));
        (*buf)[(*len)++] = (char)(0x80 | ((cp >> 12) & 0x3F));
        (*buf)[(*len)++] = (char)(0x80 | ((cp >> 6) & 0x3F));
        (*buf)[(*len)++] = (char)(0x80 | (cp & 0x3F));
    }
}

static char *parse_raw_string(CnJsonParser *p) {
    if (p->pos >= p->length || p->data[p->pos] != '"') return NULL;
    p->pos++;

    size_t cap = 64;
    size_t len = 0;
    char *buf = malloc(cap);
    if (!buf) return NULL;

    while (p->pos < p->length) {
        char c = p->data[p->pos++];
        if (c == '"') {
            buf[len] = '\0';
            return buf;
        }
        if (c == '\\') {
            if (p->pos >= p->length) break;
            char esc = p->data[p->pos++];
            switch (esc) {
                case '"': append_utf8(&buf, &len, &cap, '"'); break;
                case '\\': append_utf8(&buf, &len, &cap, '\\'); break;
                case '/': append_utf8(&buf, &len, &cap, '/'); break;
                case 'b': append_utf8(&buf, &len, &cap, '\b'); break;
                case 'f': append_utf8(&buf, &len, &cap, '\f'); break;
                case 'n': append_utf8(&buf, &len, &cap, '\n'); break;
                case 'r': append_utf8(&buf, &len, &cap, '\r'); break;
                case 't': append_utf8(&buf, &len, &cap, '\t'); break;
                case 'u': {
                    if (p->pos + 4 > p->length) {
                        free(buf);
                        return NULL;
                    }
                    uint32_t cp = 0;
                    for (int i = 0; i < 4; i++) {
                        int d = hex_digit(p->data[p->pos++]);
                        if (d < 0) {
                            free(buf);
                            return NULL;
                        }
                        cp = (cp << 4) | (uint32_t)d;
                    }
                    append_utf8(&buf, &len, &cap, cp);
                    break;
                }
                default:
                    free(buf);
                    return NULL;
            }
        } else {
            if (len + 2 > cap) {
                cap *= 2;
                char *grown = realloc(buf, cap);
                if (!grown) {
                    free(buf);
                    return NULL;
                }
                buf = grown;
            }
            buf[len++] = c;
        }
    }

    free(buf);
    return NULL;
}

static CnJsonValue *parse_array(CnJsonParser *p) {
    p->pos++;
    CnJsonValue *arr = alloc_value(CN_JSON_ARRAY);
    if (!arr) return NULL;

    skip_ws(p);
    if (p->pos < p->length && p->data[p->pos] == ']') {
        p->pos++;
        return arr;
    }

    while (p->pos < p->length) {
        skip_ws(p);
        CnJsonValue *item = parse_value(p);
        if (!item) {
            cn_json_free(arr);
            return NULL;
        }
        if (arr->as.array.count == arr->as.array.capacity) {
            size_t next = arr->as.array.capacity == 0 ? 8 : arr->as.array.capacity * 2;
            CnJsonValue **grown = realloc(arr->as.array.items, next * sizeof(CnJsonValue *));
            if (!grown) {
                cn_json_free(item);
                cn_json_free(arr);
                return NULL;
            }
            arr->as.array.items = grown;
            arr->as.array.capacity = next;
        }
        arr->as.array.items[arr->as.array.count++] = item;

        skip_ws(p);
        if (p->pos < p->length && p->data[p->pos] == ',') {
            p->pos++;
            continue;
        }
        if (p->pos < p->length && p->data[p->pos] == ']') {
            p->pos++;
            return arr;
        }
        break;
    }

    cn_json_free(arr);
    return NULL;
}

static CnJsonValue *parse_object(CnJsonParser *p) {
    p->pos++;
    CnJsonValue *obj = alloc_value(CN_JSON_OBJECT);
    if (!obj) return NULL;

    skip_ws(p);
    if (p->pos < p->length && p->data[p->pos] == '}') {
        p->pos++;
        return obj;
    }

    while (p->pos < p->length) {
        skip_ws(p);
        char *key = parse_raw_string(p);
        if (!key) {
            cn_json_free(obj);
            return NULL;
        }
        skip_ws(p);
        if (p->pos >= p->length || p->data[p->pos] != ':') {
            free(key);
            cn_json_free(obj);
            return NULL;
        }
        p->pos++;
        skip_ws(p);
        CnJsonValue *val = parse_value(p);
        if (!val) {
            free(key);
            cn_json_free(obj);
            return NULL;
        }
        if (obj->as.object.count == obj->as.object.capacity) {
            size_t next = obj->as.object.capacity == 0 ? 8 : obj->as.object.capacity * 2;
            CnJsonEntry *grown = realloc(obj->as.object.entries, next * sizeof(CnJsonEntry));
            if (!grown) {
                free(key);
                cn_json_free(val);
                cn_json_free(obj);
                return NULL;
            }
            obj->as.object.entries = grown;
            obj->as.object.capacity = next;
        }
        obj->as.object.entries[obj->as.object.count].key = key;
        obj->as.object.entries[obj->as.object.count].value = val;
        obj->as.object.count++;

        skip_ws(p);
        if (p->pos < p->length && p->data[p->pos] == ',') {
            p->pos++;
            continue;
        }
        if (p->pos < p->length && p->data[p->pos] == '}') {
            p->pos++;
            return obj;
        }
        break;
    }

    cn_json_free(obj);
    return NULL;
}

static CnJsonValue *parse_number(CnJsonParser *p) {
    size_t start = p->pos;
    if (p->data[p->pos] == '-') p->pos++;
    while (p->pos < p->length && isdigit((unsigned char)p->data[p->pos])) p->pos++;
    if (p->pos < p->length && p->data[p->pos] == '.') {
        p->pos++;
        while (p->pos < p->length && isdigit((unsigned char)p->data[p->pos])) p->pos++;
    }
    if (p->pos < p->length && (p->data[p->pos] == 'e' || p->data[p->pos] == 'E')) {
        p->pos++;
        if (p->pos < p->length && (p->data[p->pos] == '+' || p->data[p->pos] == '-')) p->pos++;
        while (p->pos < p->length && isdigit((unsigned char)p->data[p->pos])) p->pos++;
    }

    char *slice = cn_strndup_local(p->data + start, p->pos - start);
    if (!slice) return NULL;
    char *endptr = NULL;
    double number = strtod(slice, &endptr);
    bool ok = endptr != slice;
    free(slice);
    if (!ok) return NULL;

    CnJsonValue *val = alloc_value(CN_JSON_NUMBER);
    if (val) val->as.number = number;
    return val;
}

static CnJsonValue *parse_value(CnJsonParser *p) {
    skip_ws(p);
    if (p->pos >= p->length) return NULL;
    char c = p->data[p->pos];

    if (c == '{') return parse_object(p);
    if (c == '[') return parse_array(p);
    if (c == '"') {
        char *text = parse_raw_string(p);
        if (!text) return NULL;
        CnJsonValue *val = alloc_value(CN_JSON_STRING);
        if (!val) {
            free(text);
            return NULL;
        }
        val->as.string = text;
        return val;
    }
    if (c == '-' || isdigit((unsigned char)c)) return parse_number(p);
    if (consume(p, "true")) {
        CnJsonValue *val = alloc_value(CN_JSON_BOOL);
        if (val) val->as.boolean = true;
        return val;
    }
    if (consume(p, "false")) {
        CnJsonValue *val = alloc_value(CN_JSON_BOOL);
        if (val) val->as.boolean = false;
        return val;
    }
    if (consume(p, "null")) {
        return alloc_value(CN_JSON_NULL);
    }
    return NULL;
}

CnJsonValue *cn_json_parse(const char *input, size_t length) {
    if (!input || length == 0) return NULL;
    CnJsonParser parser = {.data = input, .length = length, .pos = 0};
    return parse_value(&parser);
}

void cn_json_free(CnJsonValue *value) {
    if (!value) return;
    switch (value->type) {
        case CN_JSON_STRING:
            free(value->as.string);
            break;
        case CN_JSON_ARRAY:
            for (size_t i = 0; i < value->as.array.count; i++) {
                cn_json_free(value->as.array.items[i]);
            }
            free(value->as.array.items);
            break;
        case CN_JSON_OBJECT:
            for (size_t i = 0; i < value->as.object.count; i++) {
                free(value->as.object.entries[i].key);
                cn_json_free(value->as.object.entries[i].value);
            }
            free(value->as.object.entries);
            break;
        default:
            break;
    }
    free(value);
}

CnJsonValue *cn_json_clone(const CnJsonValue *value) {
    if (!value) return NULL;
    CnJsonValue *copy = alloc_value(value->type);
    if (!copy) return NULL;

    switch (value->type) {
        case CN_JSON_BOOL:
            copy->as.boolean = value->as.boolean;
            break;
        case CN_JSON_NUMBER:
            copy->as.number = value->as.number;
            break;
        case CN_JSON_STRING:
            copy->as.string = cn_strndup_local(value->as.string, strlen(value->as.string));
            break;
        case CN_JSON_ARRAY:
            if (value->as.array.count > 0) {
                copy->as.array.items = calloc(value->as.array.count, sizeof(CnJsonValue *));
                copy->as.array.capacity = value->as.array.count;
                for (size_t i = 0; i < value->as.array.count; i++) {
                    copy->as.array.items[i] = cn_json_clone(value->as.array.items[i]);
                }
                copy->as.array.count = value->as.array.count;
            }
            break;
        case CN_JSON_OBJECT:
            if (value->as.object.count > 0) {
                copy->as.object.entries = calloc(value->as.object.count, sizeof(CnJsonEntry));
                copy->as.object.capacity = value->as.object.count;
                for (size_t i = 0; i < value->as.object.count; i++) {
                    const CnJsonEntry *src = &value->as.object.entries[i];
                    copy->as.object.entries[i].key = cn_strndup_local(src->key, strlen(src->key));
                    copy->as.object.entries[i].value = cn_json_clone(src->value);
                }
                copy->as.object.count = value->as.object.count;
            }
            break;
        default:
            break;
    }
    return copy;
}

const CnJsonValue *cn_json_object_get(const CnJsonValue *object, const char *key) {
    if (!object || object->type != CN_JSON_OBJECT || !key) return NULL;
    for (size_t i = 0; i < object->as.object.count; i++) {
        if (strcmp(object->as.object.entries[i].key, key) == 0) {
            return object->as.object.entries[i].value;
        }
    }
    return NULL;
}

const char *cn_json_string(const CnJsonValue *value) {
    return (value && value->type == CN_JSON_STRING) ? value->as.string : NULL;
}

bool cn_json_bool(const CnJsonValue *value, bool fallback) {
    return (value && value->type == CN_JSON_BOOL) ? value->as.boolean : fallback;
}

double cn_json_number(const CnJsonValue *value, double fallback) {
    return (value && value->type == CN_JSON_NUMBER) ? value->as.number : fallback;
}

bool cn_json_has_number(const CnJsonValue *value) {
    return value && value->type == CN_JSON_NUMBER;
}

char *cn_json_escape_string(const char *text) {
    if (!text) return cn_strndup_local("\"\"", 2);
    size_t len = strlen(text);
    size_t cap = len * 2 + 4;
    char *out = malloc(cap);
    if (!out) return NULL;

    size_t pos = 0;
    out[pos++] = '"';
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)text[i];
        if (pos + 8 > cap) {
            cap *= 2;
            char *grown = realloc(out, cap);
            if (!grown) {
                free(out);
                return NULL;
            }
            out = grown;
        }
        switch (c) {
            case '"': out[pos++] = '\\'; out[pos++] = '"'; break;
            case '\\': out[pos++] = '\\'; out[pos++] = '\\'; break;
            case '\b': out[pos++] = '\\'; out[pos++] = 'b'; break;
            case '\f': out[pos++] = '\\'; out[pos++] = 'f'; break;
            case '\n': out[pos++] = '\\'; out[pos++] = 'n'; break;
            case '\r': out[pos++] = '\\'; out[pos++] = 'r'; break;
            case '\t': out[pos++] = '\\'; out[pos++] = 't'; break;
            default:
                if (c < 0x20) {
                    pos += (size_t)snprintf(out + pos, cap - pos, "\\u%04x", c);
                } else {
                    out[pos++] = (char)c;
                }
                break;
        }
    }
    out[pos++] = '"';
    out[pos] = '\0';
    return out;
}
