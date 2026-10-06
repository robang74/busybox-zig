#include "autoconf.h"
#include <sys/syscall.h>
#ifndef SYS_settimeofday
# if defined(SYS_settimeofday_time32)
#  define SYS_settimeofday SYS_settimeofday_time32
# elif defined(__NR_settimeofday)
#  define SYS_settimeofday __NR_settimeofday
# else
#  define SYS_settimeofday (-1)
# endif
#endif
#include "zig_busybox/libbb.h"
