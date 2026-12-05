#include <stddef.h>

size_t c_sizes_walk(void* p, size_t n, size_t (*cb)(void*, size_t)) {
    size_t total = 0;
    for (size_t i = 0; i < n; i++) total += cb(p, i);
    return total;
}

long c_sizes_back(long (*cb)(long), long v) { return cb(v); }
