
#include "autoconf_if.h"

#define AUTOCONF_TIMESTAMP "2026-07-29 09:10:04 CEST"

#define IF_DESKTOP(...)
#define IF_NOT_DESKTOP(...) __VA_ARGS__

#define IF_SELINUX(...)
#define IF_NOT_SELINUX(...) __VA_ARGS__

#define IF_FEATURE_SHOW_THREADS(...)
#define IF_NOT_FEATURE_SHOW_THREADS(...) __VA_ARGS__

#define IF_FEATURE_IPV6(...)
#define IF_NOT_FEATURE_IPV6(...) __VA_ARGS__

#define IF_FEATURE_TIMEZONE(...)
#define IF_NOT_FEATURE_TIMEZONE(...) __VA_ARGS__

#define IF_FEATURE_SH_STANDALONE(...)
#define IF_NOT_FEATURE_SH_STANDALONE(...) __VA_ARGS__

#define IF_FEATURE_INDIVIDUAL(...)
#define IF_NOT_FEATURE_INDIVIDUAL(...) __VA_ARGS__

#define IF_FEATURE_MTAB_SUPPORT(...)
#define IF_NOT_FEATURE_MTAB_SUPPORT(...) __VA_ARGS__

#undef IF_OD
#ifdef MAKE_SUID
#define IF_OD(...) __VA_ARGS__ "CONFIG_OD"
#else
#define IF_OD(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_FEATURE_CP_REFLINK(...) __VA_ARGS__ "CONFIG_FEATURE_CP_REFLINK"
#else
#define IF_FEATURE_CP_REFLINK(...) __VA_ARGS__
#endif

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
#define IF_SHELL_ASH(...) __VA_ARGS__ "CONFIG_SHELL_ASH"
#else
#define IF_SHELL_ASH(...) __VA_ARGS__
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
