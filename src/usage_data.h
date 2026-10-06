#include "autoconf.h"

#if ENABLE_NOMMU
# define BB_MMU 0
# define USE_FOR_NOMMU(...) __VA_ARGS__
# define USE_FOR_MMU(...)
#else
# define BB_MMU 1
# define USE_FOR_NOMMU(...)
# define USE_FOR_MMU(...) __VA_ARGS__
#endif

#include "usage.h"

#define MAKE_USAGE(aname, usage) { aname, usage },
struct usage_data {
	const char *aname;
	const char *usage;
};

static const struct usage_data usage_array[] = {
#include "applets.h"
};
#include "libarchive/bz/bzlib.h"

void busybox_bzCompressInit(bz_stream *strm, int blockSize100k);
int busybox_bzCompress(bz_stream *strm, int action);
