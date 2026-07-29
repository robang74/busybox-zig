
#define IF_FEATURE_FAST_TOP(...)
#define IF_NOT_FEATURE_FAST_TOP(...) __VA_ARGS__
#define IF_FEATURE_SHOW_THREADS(...)
#define IF_NOT_FEATURE_SHOW_THREADS(...) __VA_ARGS__
#define IF_FREE(...)
#define IF_NOT_FREE(...) __VA_ARGS__
#define IF_SELINUX(...)
#define IF_SELINUXENABLED(...)
#define IF_SHELL_ASH(...)
#define IF_FEATURE_IPV6(...)
#define IF_NOT_FEATURE_IPV6(...) __VA_ARGS__
#define IF_DESKTOP(...)
#define IF_FEATURE_TIMEZONE(...)
#define IF_NOT_FEATURE_TIMEZONE(...) __VA_ARGS__
#define IF_FEATURE_MTAB_SUPPORT(...)
#define IF_NOT_FEATURE_MTAB_SUPPORT(...) __VA_ARGS__
#define IF_FEATURE_CP_REFLINK(...)
#define IF_NOT_FEATURE_CP_REFLINK(...) __VA_ARGS__
#define IF_FEATURE_INDIVIDUAL(...)
#define IF_NOT_FEATURE_INDIVIDUAL(...) __VA_ARGS__
#define IF_FEATURE_SUID_CONFIG(...)
#define IF_NOT_FEATURE_SUID_CONFIG(...) __VA_ARGS__
#define IF_FEATURE_SUID_CONFIG_QUIET(...)
#define IF_NOT_FEATURE_SUID_CONFIG_QUIET(...) __VA_ARGS__
#define IF_FEATURE_SH_STANDALONE(...)
#define IF_NOT_FEATURE_SH_STANDALONE(...) __VA_ARGS__
#define IF_RPM(...)
#define IF_NOT_RPM(...) __VA_ARGS__
#define IF_GZIP(...)
#define IF_NOT_GZIP(...) __VA_ARGS__

#ifdef MAKE_SUID
#define IF_CHOWN(...) __VA_ARGS__ "CONFIG_CHOWN"
#else
#define IF_CHOWN(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_HAVE_DOT_CONFIG(...) __VA_ARGS__ "CONFIG_HAVE_DOT_CONFIG"
#else
#define IF_HAVE_DOT_CONFIG(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_ECHO(...) __VA_ARGS__ "CONFIG_ECHO"
#else
#define IF_ECHO(...) __VA_ARGS__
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
#define IF_PRINTF(...) __VA_ARGS__ "CONFIG_PRINTF"
#else
#define IF_PRINTF(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_LS(...) __VA_ARGS__ "CONFIG_LS"
#else
#define IF_LS(...) __VA_ARGS__
#endif

#ifdef MAKE_SUID
#define IF_SLEEP(...) __VA_ARGS__ "CONFIG_SLEEP"
#else
#define IF_SLEEP(...) __VA_ARGS__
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
#define IF_OD(...) __VA_ARGS__ "CONFIG_OD"
#else
#define IF_OD(...) __VA_ARGS__
#endif
#define IF_NOT_OD(...)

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
