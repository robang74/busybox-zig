#include "autoconf.h"
#if defined(__has_include)
# if __has_include(<sys/syscall.h>)
#  include <sys/syscall.h>
# endif
#else
# include <sys/syscall.h>
#endif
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
