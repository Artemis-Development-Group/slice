#include <stdlib.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif

// Return freed pages in all glibc arenas before another large process runs.
void slice_release_pages(void) {
#ifdef __GLIBC__
    malloc_trim(0);
#endif
}
