#include "autoconf.h"
#include "libbb.h"

#define BZIP2_SPEED 5

#include "libarchive/bz/bzlib.h"
#include "libarchive/bz/bzlib_private.h"
#include "archival/libarchive/bz/blocksort.c"
#include "archival/libarchive/bz/bzlib.c"
#include "archival/libarchive/bz/compress.c"
#include "archival/libarchive/bz/huffman.c"
#include "libbb/crc32.c"

void busybox_bzCompressInit(bz_stream *strm, int blockSize100k) {
  BZ2_bzCompressInit(strm, blockSize100k);
}

int busybox_bzCompress(bz_stream *strm, int action) {
  return BZ2_bzCompress(strm, action);
}
