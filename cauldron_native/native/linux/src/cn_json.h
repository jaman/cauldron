#ifndef CAULDRON_CN_JSON_H
#define CAULDRON_CN_JSON_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum {
    CN_JSON_NULL = 0,
    CN_JSON_BOOL,
    CN_JSON_NUMBER,
    CN_JSON_STRING,
    CN_JSON_ARRAY,
    CN_JSON_OBJECT
} CnJsonType;

typedef struct CnJsonValue CnJsonValue;

typedef struct {
    char *key;
    CnJsonValue *value;
} CnJsonEntry;

struct CnJsonValue {
    CnJsonType type;
    union {
        bool boolean;
        double number;
        char *string;
        struct {
            CnJsonValue **items;
            size_t count;
            size_t capacity;
        } array;
        struct {
            CnJsonEntry *entries;
            size_t count;
            size_t capacity;
        } object;
    } as;
};

CnJsonValue *cn_json_parse(const char *input, size_t length);
void cn_json_free(CnJsonValue *value);
CnJsonValue *cn_json_clone(const CnJsonValue *value);

const CnJsonValue *cn_json_object_get(const CnJsonValue *object, const char *key);
const char *cn_json_string(const CnJsonValue *value);
bool cn_json_bool(const CnJsonValue *value, bool fallback);
double cn_json_number(const CnJsonValue *value, double fallback);
bool cn_json_has_number(const CnJsonValue *value);

char *cn_json_escape_string(const char *text);

#endif
