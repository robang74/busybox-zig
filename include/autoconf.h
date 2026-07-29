
#define IF_FEATURE_FAST_TOP(...)
#define IF_NOT_FEATURE_FAST_TOP(...) __VA_ARGS__
#define IF_FEATURE_SHOW_THREADS(...)
#define IF_NOT_FEATURE_SHOW_THREADS(...) __VA_ARGS__
#define IF_FREE(...)
#define IF_NOT_FREE(...) __VA_ARGS__
#define IF_SELINUX(...)
#define IF_SELINUXENABLED(...)

#ifdef MAKE_SUID
# define IF_CHOWN(...) __VA_ARGS__ "CONFIG_CHOWN"
#else
# define IF_CHOWN(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
# define IF_HAVE_DOT_CONFIG(...) __VA_ARGS__ "CONFIG_HAVE_DOT_CONFIG"
#else
# define IF_HAVE_DOT_CONFIG(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
# define IF_ECHO(...) __VA_ARGS__ "CONFIG_ECHO"
#else
# define IF_ECHO(...) __VA_ARGS__
#endif

#include "autoconf_inner.h"
