#include <stdint.h>
#include <stddef.h>
enum { J_OBJECT=1, J_ARRAY, J_STRING, J_NUMBER, J_BOOL, J_NULL };
typedef struct {
    uint64_t start, end;
    uint32_t next, count, parent, key, kind, ordinal;
} JSToken;
typedef struct {
    JSToken *tokens;
    uint32_t count;
    uint64_t error_offset;
    const char *error;
} JSIndex;
JSIndex js_index(const uint8_t *bytes, size_t length);
void js_free(JSIndex index);
