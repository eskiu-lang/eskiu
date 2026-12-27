// One byte per emitted source line. MAP_SHARED also records workers that
// terminate with _exit. The harness creates a fresh zero-filled file per binary.
#include <fcntl.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static _Atomic unsigned char *hits;
static size_t count;

__attribute__((constructor)) static void open_hits(void) {
    const char *path = getenv("ESKIU_COVERAGE_HITS");
    int fd = path ? open(path, O_RDWR) : -1;
    struct stat st;
    if (fd < 0 || fstat(fd, &st) || st.st_size < 1) {
        fputs("Invalid ESKIU_COVERAGE_HITS file\n", stderr);
        exit(2);
    }
    count = st.st_size;
    hits = mmap(NULL, count, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (hits == MAP_FAILED) {
        perror("coverage mmap");
        exit(2);
    }
}

void __eskiu_coverage_hit(unsigned id) {
    if (id == 0 || id > count) abort();
    atomic_store_explicit(&hits[id - 1], 1, memory_order_relaxed);
}
