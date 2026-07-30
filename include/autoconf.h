
#include "autoconf_if.h"

#ifdef MAKE_SUID
#define IF_HAVE_DOT_CONFIG(...) __VA_ARGS__ "CONFIG_HAVE_DOT_CONFIG"
#else
#define IF_HAVE_DOT_CONFIG(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_SHA1_SMALL(...) __VA_ARGS__ "CONFIG_SHA1_SMALL"
#else
#define IF_SHA1_SMALL(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_SHA3_SMALL(...) __VA_ARGS__ "CONFIG_SHA3_SMALL"
#else
#define IF_SHA3_SMALL(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_SHELL_HUSH(...) __VA_ARGS__ "CONFIG_SHELL_HUSH"
#else
#define IF_SHELL_HUSH(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_FEATURE_MOUNT_LOOP_CREATE(...)                                      \
  __VA_ARGS__ "CONFIG_FEATURE_MOUNT_LOOP_CREATE"
#else
#define IF_FEATURE_MOUNT_LOOP_CREATE(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_FEATURE_SHADOWPASSWDS(...) __VA_ARGS__ "CONFIG_FEATURE_SHADOWPASSWDS"
#else
#define IF_FEATURE_SHADOWPASSWDS(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_FEATURE_SUID(...) __VA_ARGS__ "CONFIG_FEATURE_SUID"
#else
#define IF_FEATURE_SUID(...) __VA_ARGS__
#endif
#define IF_NOT_FEATURE_SUID(...)

#ifdef MAKE_SUID
#define IF_FEATURE_INSTALLER(...) __VA_ARGS__ "CONFIG_FEATURE_INSTALLER"
#else
#define IF_FEATURE_INSTALLER(...) __VA_ARGS__
#endif
#define IF_NOT_FEATURE_INSTALLER(...)

#include "autoconf_inner.h"
