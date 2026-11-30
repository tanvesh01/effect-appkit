#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
typedef struct { uint64_t entry, commit; } BenchSample;
void bench_open(const char *path, const char *configuration, int initialModel);
BenchSample bench_emit(const uint8_t *json, size_t length, int updates, int model);
void bench_close(void);
#ifdef __cplusplus
}
#endif
