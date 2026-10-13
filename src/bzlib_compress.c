// wrapper c file to link busybox bz2 into zig

#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#define LIBBB_H 1
#define ALWAYS_INLINE
#define NOINLINE
#define FAST_FUNC
#define ALIGNED(m) __attribute__((__aligned__(m)))
#define ALIGN4 __attribute__((aligned(4)))
#define bb__aliased_uint64_t uint64_t
#define bb__aliased_uint32_t uint32_t

#define xmalloc(size) malloc(size)
#define xzalloc(size) calloc(1, size)

#define BZIP2_SPEED 5

#include "libbb/crc32.c"
#include "libarchive/bz/bzlib.h"
#include "libarchive/bz/bzlib_private.h"
#include "archival/libarchive/bz/blocksort.c"
#include "archival/libarchive/bz/bzlib.c"
#include "archival/libarchive/bz/compress.c"
#include "archival/libarchive/bz/huffman.c"

void busybox_bzCompressInit(bz_stream *strm, int blockSize100k) {
  BZ2_bzCompressInit(strm, blockSize100k);
}

int busybox_bzCompress(bz_stream *strm, int action) {
  return BZ2_bzCompress(strm, action);
}
