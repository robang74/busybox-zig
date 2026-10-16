/* vi: set sw=4 ts=4: */
/*
 * applets.h - a listing of all busybox applets.
 *
 * If you write a new applet, you need to add an entry to this list to make
 * busybox aware of it.
 */

/*
name  - applet name as it is typed on command line
help  - applet name, converted to C (ether-wake: help = ether_wake)
main  - corresponding <applet>_main to call (bzcat: main = bunzip2)
l     - location to install link to: [/usr]/[s]bin
s     - suid type:
        BB_SUID_REQUIRE: will complain if busybox isn't suid
        and is run by non-root (applet_main() will not be called at all)
        BB_SUID_DROP: will drop suid prior to applet_main()
        BB_SUID_MAYBE: neither of the above
        (every instance of BB_SUID_REQUIRE and BB_SUID_MAYBE
        needs to be justified in comment)
        NB: please update FEATURE_SUID help text whenever you add/remove
        BB_SUID_REQUIRE or BB_SUID_MAYBE applet.
*/

#if defined(PROTOTYPES)
# define APPLET(name,l,s)                    int name##_main(int argc, char **argv) MAIN_EXTERNALLY_VISIBLE;
# define APPLET_ODDNAME(name,main,l,s,help)  int main##_main(int argc, char **argv) MAIN_EXTERNALLY_VISIBLE;
# define APPLET_NOEXEC(name,main,l,s,help)   int main##_main(int argc, char **argv) MAIN_EXTERNALLY_VISIBLE;
# define APPLET_NOFORK(name,main,l,s,help)   int main##_main(int argc, char **argv) MAIN_EXTERNALLY_VISIBLE;
# define APPLET_SCRIPTED(name,main,l,s,help)

#elif defined(NAME_MAIN)
# define APPLET(name,l,s)                    name name##_main
# define APPLET_ODDNAME(name,main,l,s,help)  name main##_main
# define APPLET_NOEXEC(name,main,l,s,help)   name main##_main
# define APPLET_NOFORK(name,main,l,s,help)   name main##_main
# define APPLET_SCRIPTED(name,main,l,s,help) name scripted_main

#elif defined(MAKE_USAGE) && ENABLE_FEATURE_VERBOSE_USAGE
# define APPLET(name,l,s)                    MAKE_USAGE(#name, name##_trivial_usage name##_full_usage)
# define APPLET_ODDNAME(name,main,l,s,help)  MAKE_USAGE(#name, help##_trivial_usage help##_full_usage)
# define APPLET_NOEXEC(name,main,l,s,help)   MAKE_USAGE(#name, help##_trivial_usage help##_full_usage)
# define APPLET_NOFORK(name,main,l,s,help)   MAKE_USAGE(#name, help##_trivial_usage help##_full_usage)
# define APPLET_SCRIPTED(name,main,l,s,help) MAKE_USAGE(#name, help##_trivial_usage help##_full_usage)

#elif defined(MAKE_USAGE) && !ENABLE_FEATURE_VERBOSE_USAGE
# define APPLET(name,l,s)                    MAKE_USAGE(#name, name##_trivial_usage)
# define APPLET_ODDNAME(name,main,l,s,help)  MAKE_USAGE(#name, help##_trivial_usage)
# define APPLET_NOEXEC(name,main,l,s,help)   MAKE_USAGE(#name, help##_trivial_usage)
# define APPLET_NOFORK(name,main,l,s,help)   MAKE_USAGE(#name, help##_trivial_usage)
# define APPLET_SCRIPTED(name,main,l,s,help) MAKE_USAGE(#name, help##_trivial_usage)

#elif defined(MAKE_LINKS)
# define APPLET(name,l,c)                    LINK l name
# define APPLET_ODDNAME(name,main,l,s,help)  LINK l name
# define APPLET_NOEXEC(name,main,l,s,help)   LINK l name
# define APPLET_NOFORK(name,main,l,s,help)   LINK l name
# define APPLET_SCRIPTED(name,main,l,s,help) LINK l name

#elif defined(MAKE_SUID)
# define APPLET(name,l,s)                    SUID s l name
# define APPLET_ODDNAME(name,main,l,s,help)  SUID s l name
# define APPLET_NOEXEC(name,main,l,s,help)   SUID s l name
# define APPLET_NOFORK(name,main,l,s,help)   SUID s l name
# define APPLET_SCRIPTED(name,main,l,s,help) SUID s l name

#elif defined(MAKE_SCRIPTS)
# define APPLET(name,l,s)
# define APPLET_ODDNAME(name,main,l,s,help)
# define APPLET_NOEXEC(name,main,l,s,help)
# define APPLET_NOFORK(name,main,l,s,help)
# define APPLET_SCRIPTED(name,main,l,s,help) SCRIPT name

#else
  static struct bb_applet applets[] = { /*    name, main, location, need_suid */
# define APPLET(name,l,s)                    { #name, #name, l, s },
# define APPLET_ODDNAME(name,main,l,s,help)  { #name, #main, l, s },
# define APPLET_NOEXEC(name,main,l,s,help)   { #name, #main, l, s, 1 },
# define APPLET_NOFORK(name,main,l,s,help)   { #name, #main, l, s, 1, 1 },
# define APPLET_SCRIPTED(name,main,l,s,help) { #name, #main, l, s },
#endif

#if ENABLE_INSTALL_NO_USR
# define BB_DIR_USR_BIN BB_DIR_BIN
# define BB_DIR_USR_SBIN BB_DIR_SBIN
#endif


/* libbb/appletlib.c */
IF_BUSYBOX(IF_FEATURE_SH_STANDALONE(IF_FEATURE_TAB_COMPLETION(APPLET(busybox, BB_DIR_BIN, BB_SUID_MAYBE))))
/* libbb/bbunit.c */
IF_UNIT_TEST(APPLET(unit, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/ar.c */
IF_AR(APPLET(ar, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/bbunzip.c */
IF_UNCOMPRESS(APPLET(uncompress, BB_DIR_BIN, BB_SUID_DROP))
/* archival/bbunzip.c */
IF_GUNZIP(APPLET(gunzip, BB_DIR_BIN, BB_SUID_DROP))
/* archival/bbunzip.c */
IF_ZCAT(APPLET_ODDNAME(zcat, gunzip, BB_DIR_BIN, BB_SUID_DROP, zcat))
/* archival/bbunzip.c */
IF_BUNZIP2(APPLET(bunzip2, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/bbunzip.c */
IF_BZCAT(APPLET_ODDNAME(bzcat, bunzip2, BB_DIR_USR_BIN, BB_SUID_DROP, bzcat))
/* archival/bbunzip.c */
IF_UNLZMA(APPLET(unlzma, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/bbunzip.c */
IF_LZCAT(APPLET_ODDNAME(lzcat, unlzma, BB_DIR_USR_BIN, BB_SUID_DROP, lzcat))
/* archival/bbunzip.c */
IF_LZMA( APPLET_ODDNAME(lzma,  unlzma, BB_DIR_USR_BIN, BB_SUID_DROP, lzma))
/* archival/bbunzip.c */
IF_UNXZ(APPLET(unxz, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/bbunzip.c */
IF_XZCAT(APPLET_ODDNAME(xzcat, unxz, BB_DIR_USR_BIN, BB_SUID_DROP, xzcat))
/* archival/bbunzip.c */
IF_XZ(   APPLET_ODDNAME(xz,    unxz, BB_DIR_USR_BIN, BB_SUID_DROP, xz))
/* archival/bzip2.c */
IF_BZIP2(APPLET(bzip2, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/cpio.c */
IF_CPIO(APPLET(cpio, BB_DIR_BIN, BB_SUID_DROP))
/* archival/dpkg.c */
IF_DPKG(APPLET(dpkg, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/dpkg_deb.c */
IF_DPKG_DEB(APPLET_ODDNAME(dpkg-deb, dpkg_deb, BB_DIR_USR_BIN, BB_SUID_DROP, dpkg_deb))
/* archival/gzip.c */
IF_GZIP(APPLET(gzip, BB_DIR_BIN, BB_SUID_DROP))
/* archival/lzop.c */
IF_LZOP(APPLET(lzop, BB_DIR_BIN, BB_SUID_DROP))
/* archival/lzop.c */
IF_UNLZOP( APPLET_ODDNAME(unlzop,  lzop, BB_DIR_USR_BIN, BB_SUID_DROP, unlzop))
/* archival/lzop.c */
IF_LZOPCAT(APPLET_ODDNAME(lzopcat, lzop, BB_DIR_USR_BIN, BB_SUID_DROP, lzopcat))
/* archival/rpm.c */
IF_RPM(APPLET(rpm, BB_DIR_BIN, BB_SUID_DROP))
/* archival/rpm.c */
IF_RPM2CPIO(APPLET(rpm2cpio, BB_DIR_USR_BIN, BB_SUID_DROP))
/* archival/tar.c */
IF_TAR(APPLET(tar, BB_DIR_BIN, BB_SUID_DROP))
/* archival/unzip.c */
IF_UNZIP(APPLET(unzip, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/basename.c */
IF_BASENAME(APPLET_NOFORK(basename, basename, BB_DIR_USR_BIN, BB_SUID_DROP, basename))
/* coreutils/cat.c */
IF_CAT(APPLET(cat, BB_DIR_BIN, BB_SUID_DROP))
/* coreutils/chgrp.c */
IF_CHGRP(APPLET_NOEXEC(chgrp, chgrp, BB_DIR_BIN, BB_SUID_DROP, chgrp))
/* coreutils/chmod.c */
IF_CHMOD(APPLET_NOEXEC(chmod, chmod, BB_DIR_BIN, BB_SUID_DROP, chmod))
/* coreutils/chown.c */
IF_CHOWN(APPLET_NOEXEC(chown, chown, BB_DIR_BIN, BB_SUID_DROP, chown))
/* coreutils/chroot.c */
IF_CHROOT(APPLET_NOEXEC(chroot, chroot, BB_DIR_USR_SBIN, BB_SUID_DROP, chroot))
/* coreutils/cksum.c */
IF_CKSUM(APPLET_NOEXEC(cksum, cksum, BB_DIR_USR_BIN, BB_SUID_DROP, cksum))
/* coreutils/cksum.c */
IF_CRC32(APPLET_NOEXEC(crc32, cksum, BB_DIR_USR_BIN, BB_SUID_DROP, cksum))
/* coreutils/comm.c */
IF_COMM(APPLET(comm, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/cp.c */
IF_CP(APPLET_NOEXEC(cp, cp, BB_DIR_BIN, BB_SUID_DROP, cp))
/* coreutils/cut.c */
IF_CUT(APPLET_NOEXEC(cut, cut, BB_DIR_USR_BIN, BB_SUID_DROP, cut))
/* coreutils/date.c */
IF_DATE(APPLET_NOEXEC(date, date, BB_DIR_BIN, BB_SUID_DROP, date))
/* coreutils/dd.c */
IF_DD(APPLET_NOEXEC(dd, dd, BB_DIR_BIN, BB_SUID_DROP, dd))
/* coreutils/df.c */
IF_DF(APPLET_NOEXEC(df, df, BB_DIR_BIN, BB_SUID_DROP, df))
/* coreutils/dirname.c */
IF_DIRNAME(APPLET_NOFORK(dirname, dirname, BB_DIR_USR_BIN, BB_SUID_DROP, dirname))
/* coreutils/dos2unix.c */
IF_DOS2UNIX(APPLET_NOEXEC(dos2unix, dos2unix, BB_DIR_USR_BIN, BB_SUID_DROP, dos2unix))
/* coreutils/dos2unix.c */
IF_UNIX2DOS(APPLET_NOEXEC(unix2dos, dos2unix, BB_DIR_USR_BIN, BB_SUID_DROP, unix2dos))
/* coreutils/du.c */
IF_DU(APPLET(du, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/echo.c */
IF_ECHO(APPLET_NOFORK(echo, echo, BB_DIR_BIN, BB_SUID_DROP, echo))
/* coreutils/env.c */
IF_ENV(APPLET_NOEXEC(env, env, BB_DIR_USR_BIN, BB_SUID_DROP, env))
/* coreutils/expand.c */
IF_EXPAND(APPLET(expand, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/expand.c */
IF_UNEXPAND(APPLET_ODDNAME(unexpand, expand, BB_DIR_USR_BIN, BB_SUID_DROP, unexpand))
/* coreutils/expr.c */
IF_EXPR(APPLET_NOEXEC(expr, expr, BB_DIR_USR_BIN, BB_SUID_DROP, expr))
/* coreutils/factor.c */
IF_FACTOR(APPLET(factor, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/false.c */
IF_FALSE(APPLET_NOFORK(false, false, BB_DIR_BIN, BB_SUID_DROP, false))
/* coreutils/fold.c */
IF_FOLD(APPLET_NOEXEC(fold, fold, BB_DIR_USR_BIN, BB_SUID_DROP, fold))
/* coreutils/head.c */
IF_HEAD(APPLET_NOEXEC(head, head, BB_DIR_USR_BIN, BB_SUID_DROP, head))
/* coreutils/hostid.c */
IF_HOSTID(APPLET_NOFORK(hostid, hostid, BB_DIR_USR_BIN, BB_SUID_DROP, hostid))
/* coreutils/id.c */
IF_GROUPS(APPLET_NOEXEC(groups, id, BB_DIR_USR_BIN, BB_SUID_DROP, groups))
/* coreutils/id.c */
IF_ID(    APPLET_NOEXEC(id,     id, BB_DIR_USR_BIN, BB_SUID_DROP, id    ))
/* coreutils/install.c */
IF_INSTALL(APPLET(install, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/join.c */
IF_JOIN(APPLET_NOEXEC(join, join, BB_DIR_USR_BIN, BB_SUID_DROP, join))
/* coreutils/link.c */
IF_LINK(APPLET_NOFORK(link, link, BB_DIR_BIN, BB_SUID_DROP, link))
/* coreutils/ln.c */
IF_LN(APPLET_NOEXEC(ln, ln, BB_DIR_BIN, BB_SUID_DROP, ln))
/* coreutils/logname.c */
IF_LOGNAME(APPLET_NOFORK(logname, logname, BB_DIR_USR_BIN, BB_SUID_DROP, logname))
/* coreutils/ls.c */
IF_LS(APPLET_NOEXEC(ls, ls, BB_DIR_BIN, BB_SUID_DROP, ls))
/* coreutils/md5_sha1_sum.c */
IF_MD5SUM(APPLET_NOEXEC(md5sum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, md5sum))
/* coreutils/md5_sha1_sum.c */
IF_SHA1SUM(APPLET_NOEXEC(sha1sum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, sha1sum))
/* coreutils/md5_sha1_sum.c */
IF_SHA3SUM(APPLET_NOEXEC(sha3sum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, sha3sum))
/* coreutils/md5_sha1_sum.c */
IF_SHA256SUM(APPLET_NOEXEC(sha256sum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, sha256sum))
/* coreutils/md5_sha1_sum.c */
IF_SHA384SUM(APPLET_NOEXEC(sha384sum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, sha384sum))
/* coreutils/md5_sha1_sum.c */
IF_SHA512SUM(APPLET_NOEXEC(sha512sum, md5_sha1_sum, BB_DIR_USR_BIN, BB_SUID_DROP, sha512sum))
/* coreutils/mkdir.c */
IF_MKDIR(APPLET_NOFORK(mkdir, mkdir, BB_DIR_BIN, BB_SUID_DROP, mkdir))
/* coreutils/mkfifo.c */
IF_MKFIFO(APPLET_NOEXEC(mkfifo, mkfifo, BB_DIR_USR_BIN, BB_SUID_DROP, mkfifo))
/* coreutils/mknod.c */
IF_MKNOD(APPLET_NOEXEC(mknod, mknod, BB_DIR_BIN, BB_SUID_DROP, mknod))
/* coreutils/mktemp.c */
IF_MKTEMP(APPLET_NOEXEC(mktemp, mktemp, BB_DIR_BIN, BB_SUID_DROP, mktemp))
/* coreutils/mv.c */
IF_MV(APPLET_NOEXEC(mv, mv, BB_DIR_BIN, BB_SUID_DROP, mv))
/* coreutils/nice.c */
IF_NICE(APPLET_NOEXEC(nice, nice, BB_DIR_BIN, BB_SUID_DROP, nice))
/* coreutils/nl.c */
IF_NL(APPLET(nl, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/nohup.c */
IF_NOHUP(APPLET_NOEXEC(nohup, nohup, BB_DIR_USR_BIN, BB_SUID_DROP, nohup))
/* coreutils/nproc.c */
IF_NPROC(APPLET_NOFORK(nproc, nproc, BB_DIR_USR_BIN, BB_SUID_DROP, nproc))
/* coreutils/od.c */
IF_OD(APPLET(od, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/paste.c */
IF_PASTE(APPLET_NOEXEC(paste, paste, BB_DIR_USR_BIN, BB_SUID_DROP, paste))
/* coreutils/printenv.c */
IF_PRINTENV(APPLET_NOFORK(printenv, printenv, BB_DIR_BIN, BB_SUID_DROP, printenv))
/* coreutils/printf.c */
IF_PRINTF(APPLET_NOFORK(printf, printf, BB_DIR_USR_BIN, BB_SUID_DROP, printf))
/* coreutils/pwd.c */
IF_PWD(APPLET_NOFORK(pwd, pwd, BB_DIR_BIN, BB_SUID_DROP, pwd))
/* coreutils/readlink.c */
IF_READLINK(APPLET_NOFORK(readlink, readlink, BB_DIR_USR_BIN, BB_SUID_DROP, readlink))
/* coreutils/realpath.c */
IF_REALPATH(APPLET_NOFORK(realpath, realpath, BB_DIR_USR_BIN, BB_SUID_DROP, realpath))
/* coreutils/rm.c */
IF_RM(APPLET_NOEXEC(rm, rm, BB_DIR_BIN, BB_SUID_DROP, rm))
/* coreutils/rmdir.c */
IF_RMDIR(APPLET_NOFORK(rmdir, rmdir, BB_DIR_BIN, BB_SUID_DROP, rmdir))
/* coreutils/seq.c */
IF_SEQ(APPLET_NOEXEC(seq, seq, BB_DIR_USR_BIN, BB_SUID_DROP, seq))
/* coreutils/shred.c */
IF_SHRED(APPLET(shred, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/shuf.c */
IF_SHUF(APPLET_NOEXEC(shuf, shuf, BB_DIR_USR_BIN, BB_SUID_DROP, shuf))
/* coreutils/sleep.c */
IF_SLEEP(APPLET(sleep, BB_DIR_BIN, BB_SUID_DROP))
/* coreutils/sort.c */
IF_SORT(APPLET_NOEXEC(sort, sort, BB_DIR_USR_BIN, BB_SUID_DROP, sort))
/* coreutils/split.c */
IF_SPLIT(APPLET(split, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/stat.c */
IF_STAT(APPLET_NOEXEC(stat, stat, BB_DIR_BIN, BB_SUID_DROP, stat))
/* coreutils/stty.c */
IF_STTY(APPLET_NOEXEC(stty, stty, BB_DIR_BIN, BB_SUID_DROP, stty))
/* coreutils/sum.c */
IF_SUM(APPLET(sum, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/sync.c */
IF_SYNC(APPLET_NOFORK(sync, sync, BB_DIR_BIN, BB_SUID_DROP, sync))
/* coreutils/sync.c */
IF_FSYNC(APPLET_NOFORK(fsync, fsync, BB_DIR_BIN, BB_SUID_DROP, fsync))
/* coreutils/tac.c */
IF_TAC(APPLET_NOEXEC(tac, tac, BB_DIR_USR_BIN, BB_SUID_DROP, tac))
/* coreutils/tail.c */
IF_TAIL(APPLET(tail, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/tee.c */
IF_TEE(APPLET(tee, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/test.c */
IF_TEST(APPLET_NOFORK(test, test, BB_DIR_USR_BIN, BB_SUID_DROP, test))
/* coreutils/test.c */
IF_TEST1(APPLET_NOFORK([,   test, BB_DIR_USR_BIN, BB_SUID_DROP, test))
/* coreutils/test.c */
IF_TEST2(APPLET_NOFORK([[,  test, BB_DIR_USR_BIN, BB_SUID_DROP, test))
/* coreutils/timeout.c */
IF_TIMEOUT(APPLET(timeout, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/touch.c */
IF_TOUCH(APPLET_NOFORK(touch, touch, BB_DIR_BIN, BB_SUID_DROP, touch))
/* coreutils/tr.c */
IF_TR(APPLET(tr, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/true.c */
IF_TRUE(APPLET_NOFORK(true, true, BB_DIR_BIN, BB_SUID_DROP, true))
/* coreutils/truncate.c */
IF_TRUNCATE(APPLET_NOFORK(truncate, truncate, BB_DIR_USR_BIN, BB_SUID_DROP, truncate))
/* coreutils/tsort.c */
IF_TSORT(APPLET(tsort, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/tty.c */
IF_TTY(APPLET_NOFORK(tty, tty, BB_DIR_USR_BIN, BB_SUID_DROP, tty))
/* coreutils/uname.c */
IF_UNAME(APPLET_NOFORK(  uname, uname, BB_DIR_BIN, BB_SUID_DROP, uname))
/* coreutils/uname.c */
IF_BB_ARCH(APPLET_NOFORK(arch,  uname, BB_DIR_BIN, BB_SUID_DROP, arch))
/* coreutils/uniq.c */
IF_UNIQ(APPLET(uniq, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/unlink.c */
IF_UNLINK(APPLET_NOFORK(unlink, unlink, BB_DIR_USR_BIN, BB_SUID_DROP, unlink))
/* coreutils/usleep.c */
IF_USLEEP(APPLET_NOFORK(usleep, usleep, BB_DIR_BIN, BB_SUID_DROP, usleep))
/* coreutils/uudecode.c */
IF_UUDECODE(APPLET(uudecode, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/uudecode.c */
IF_BASE32(APPLET_ODDNAME(base32, baseNUM, BB_DIR_BIN, BB_SUID_DROP, base32))
/* coreutils/uudecode.c */
IF_BASE64(APPLET_ODDNAME(base64, baseNUM, BB_DIR_BIN, BB_SUID_DROP, base64))
/* coreutils/uuencode.c */
IF_UUENCODE(APPLET(uuencode, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/wc.c */
IF_WC(APPLET(wc, BB_DIR_USR_BIN, BB_SUID_DROP))
/* coreutils/who.c */
IF_USERS(APPLET_NOEXEC(users, who, BB_DIR_USR_BIN, BB_SUID_DROP, users))
/* coreutils/who.c */
IF_W(    APPLET_NOEXEC(w,     who, BB_DIR_USR_BIN, BB_SUID_DROP, w))
/* coreutils/who.c */
IF_WHO(  APPLET_NOEXEC(who,   who, BB_DIR_USR_BIN, BB_SUID_DROP, who))
/* coreutils/whoami.c */
IF_WHOAMI(APPLET_NOFORK(whoami, whoami, BB_DIR_USR_BIN, BB_SUID_DROP, whoami))
/* coreutils/yes.c */
IF_YES(APPLET_NOEXEC(yes, yes, BB_DIR_USR_BIN, BB_SUID_DROP, yes))
/* console-tools/chvt.c */
IF_CHVT(APPLET_NOEXEC(chvt, chvt, BB_DIR_USR_BIN, BB_SUID_DROP, chvt))
/* console-tools/clear.c */
IF_CLEAR(APPLET_NOFORK(clear, clear, BB_DIR_USR_BIN, BB_SUID_DROP, clear))
/* console-tools/deallocvt.c */
IF_DEALLOCVT(APPLET_NOEXEC(deallocvt, deallocvt, BB_DIR_USR_BIN, BB_SUID_DROP, deallocvt))
/* console-tools/dumpkmap.c */
IF_DUMPKMAP(APPLET_NOEXEC(dumpkmap, dumpkmap, BB_DIR_BIN, BB_SUID_DROP, dumpkmap))
/* console-tools/fgconsole.c */
IF_FGCONSOLE(APPLET_NOEXEC(fgconsole, fgconsole, BB_DIR_USR_BIN, BB_SUID_DROP, fgconsole))
/* console-tools/kbd_mode.c */
IF_KBD_MODE(APPLET_NOEXEC(kbd_mode, kbd_mode, BB_DIR_BIN, BB_SUID_DROP, kbd_mode))
/* console-tools/loadfont.c */
IF_LOADFONT(APPLET_NOEXEC(loadfont, loadfont, BB_DIR_USR_SBIN, BB_SUID_DROP, loadfont))
/* console-tools/loadfont.c */
IF_SETFONT(APPLET_NOEXEC(setfont, setfont, BB_DIR_USR_SBIN, BB_SUID_DROP, setfont))
/* console-tools/loadkmap.c */
IF_LOADKMAP(APPLET_NOEXEC(loadkmap, loadkmap, BB_DIR_SBIN, BB_SUID_DROP, loadkmap))
/* console-tools/openvt.c */
IF_OPENVT(APPLET(openvt, BB_DIR_USR_BIN, BB_SUID_DROP))
/* console-tools/reset.c */
IF_PLATFORM_MINGW32(
/* console-tools/reset.c */
IF_RESET(APPLET_NOFORK(reset, reset, BB_DIR_USR_BIN, BB_SUID_DROP, reset))
/* console-tools/reset.c */
)
/* console-tools/reset.c */
IF_PLATFORM_POSIX(
/* console-tools/reset.c */
IF_RESET(APPLET_NOEXEC(reset, reset, BB_DIR_USR_BIN, BB_SUID_DROP, reset))
/* console-tools/reset.c */
)
/* console-tools/resize.c */
IF_RESIZE(APPLET_NOEXEC(resize, resize, BB_DIR_USR_BIN, BB_SUID_DROP, resize))
/* console-tools/setconsole.c */
IF_SETCONSOLE(APPLET_NOEXEC(setconsole, setconsole, BB_DIR_SBIN, BB_SUID_DROP, setconsole))
/* console-tools/setkeycodes.c */
IF_SETKEYCODES(APPLET_NOEXEC(setkeycodes, setkeycodes, BB_DIR_USR_BIN, BB_SUID_DROP, setkeycodes))
/* console-tools/setlogcons.c */
IF_SETLOGCONS(APPLET_NOEXEC(setlogcons, setlogcons, BB_DIR_USR_SBIN, BB_SUID_DROP, setlogcons))
/* console-tools/showkey.c */
IF_SHOWKEY(APPLET(showkey, BB_DIR_USR_BIN, BB_SUID_DROP))
/* debianutils/pipe_progress.c */
IF_PIPE_PROGRESS(APPLET(pipe_progress, BB_DIR_BIN, BB_SUID_DROP))
/* debianutils/run_parts.c */
IF_RUN_PARTS(APPLET_ODDNAME(run-parts, run_parts, BB_DIR_BIN, BB_SUID_DROP, run_parts))
/* debianutils/start_stop_daemon.c */
IF_START_STOP_DAEMON(APPLET_ODDNAME(start-stop-daemon, start_stop_daemon, BB_DIR_SBIN, BB_SUID_DROP, start_stop_daemon))
/* debianutils/which.c */
IF_PLATFORM_MINGW32(
/* debianutils/which.c */
IF_WHICH(APPLET_NOEXEC(which, which, BB_DIR_USR_BIN, BB_SUID_DROP, which))
/* debianutils/which.c */
)
/* debianutils/which.c */
IF_PLATFORM_POSIX(
/* debianutils/which.c */
IF_WHICH(APPLET_NOFORK(which, which, BB_DIR_USR_BIN, BB_SUID_DROP, which))
/* debianutils/which.c */
)
/* klibc-utils/nuke.c */
IF_NUKE(APPLET_NOEXEC(nuke, nuke, BB_DIR_BIN, BB_SUID_DROP, nuke))
/* klibc-utils/resume.c */
IF_RESUME(APPLET_NOEXEC(resume, resume, BB_DIR_BIN, BB_SUID_DROP, resume))
/* editors/awk.c */
IF_AWK(APPLET_NOEXEC(awk, awk, BB_DIR_USR_BIN, BB_SUID_DROP, awk))
/* editors/cmp.c */
IF_CMP(APPLET(cmp, BB_DIR_USR_BIN, BB_SUID_DROP))
/* editors/diff.c */
IF_DIFF(APPLET(diff, BB_DIR_USR_BIN, BB_SUID_DROP))
/* editors/ed.c */
IF_ED(APPLET(ed, BB_DIR_BIN, BB_SUID_DROP))
/* editors/patch.c */
IF_PATCH(APPLET(patch, BB_DIR_USR_BIN, BB_SUID_DROP))
/* editors/sed.c */
IF_SED(APPLET(sed, BB_DIR_BIN, BB_SUID_DROP))
/* editors/vi.c */
IF_VI(APPLET(vi, BB_DIR_BIN, BB_SUID_DROP))
/* findutils/find.c */
IF_FIND(APPLET_NOEXEC(find, find, BB_DIR_USR_BIN, BB_SUID_DROP, find))
/* findutils/grep.c */
IF_GREP(APPLET(grep, BB_DIR_BIN, BB_SUID_DROP))
/* findutils/grep.c */
IF_EGREP(APPLET_ODDNAME(egrep, grep, BB_DIR_BIN, BB_SUID_DROP, egrep))
/* findutils/grep.c */
IF_FGREP(APPLET_ODDNAME(fgrep, grep, BB_DIR_BIN, BB_SUID_DROP, fgrep))
/* findutils/xargs.c */
IF_XARGS(APPLET_NOEXEC(xargs, xargs, BB_DIR_USR_BIN, BB_SUID_DROP, xargs))
/* init/bootchartd.c */
IF_BOOTCHARTD(APPLET(bootchartd, BB_DIR_SBIN, BB_SUID_DROP))
/* init/halt.c */
IF_HALT(APPLET(halt, BB_DIR_SBIN, BB_SUID_DROP))
/* init/halt.c */
IF_POWEROFF(APPLET_ODDNAME(poweroff, halt, BB_DIR_SBIN, BB_SUID_DROP, poweroff))
/* init/halt.c */
IF_REBOOT(  APPLET_ODDNAME(reboot,   halt, BB_DIR_SBIN, BB_SUID_DROP, reboot))
/* init/init.c */
IF_INIT(APPLET(init, BB_DIR_SBIN, BB_SUID_DROP))
/* init/init.c */
IF_LINUXRC(APPLET_ODDNAME(linuxrc, init, BB_DIR_ROOT, BB_SUID_DROP, linuxrc))
/* loginutils/add-remove-shell.c */
IF_ADD_SHELL(   APPLET_NOEXEC(add-shell   , add_remove_shell, BB_DIR_USR_SBIN, BB_SUID_DROP, add_shell   ))
/* loginutils/add-remove-shell.c */
IF_REMOVE_SHELL(APPLET_NOEXEC(remove-shell, add_remove_shell, BB_DIR_USR_SBIN, BB_SUID_DROP, remove_shell))
/* loginutils/addgroup.c */
IF_ADDGROUP(APPLET_NOEXEC(addgroup, addgroup, BB_DIR_USR_SBIN, BB_SUID_DROP, addgroup))
/* loginutils/adduser.c */
IF_ADDUSER(APPLET_NOEXEC(adduser, adduser, BB_DIR_USR_SBIN, BB_SUID_DROP, adduser))
/* loginutils/chpasswd.c */
IF_CHPASSWD(APPLET(chpasswd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* loginutils/cryptpw.c */
IF_CRYPTPW( APPLET_NOEXEC(cryptpw,  cryptpw, BB_DIR_USR_BIN, BB_SUID_DROP, cryptpw))
/* loginutils/cryptpw.c */
IF_MKPASSWD(APPLET_NOEXEC(mkpasswd, cryptpw, BB_DIR_USR_BIN, BB_SUID_DROP, cryptpw))
/* loginutils/deluser.c */
IF_DELUSER( APPLET_NOEXEC(deluser,  deluser, BB_DIR_USR_SBIN, BB_SUID_DROP, deluser))
/* loginutils/deluser.c */
IF_DELGROUP(APPLET_NOEXEC(delgroup, deluser, BB_DIR_USR_SBIN, BB_SUID_DROP, delgroup))
/* loginutils/getty.c */
IF_GETTY(APPLET(getty, BB_DIR_SBIN, BB_SUID_DROP))
/* loginutils/login.c */
/* Needs to be run by root or be suid root - needs to change uid and gid: */
/* loginutils/login.c */
IF_LOGIN(APPLET(login, BB_DIR_BIN, BB_SUID_REQUIRE))
/* loginutils/passwd.c */
/* Needs to be run by root or be suid root - needs to change /etc/{passwd,shadow}: */
/* loginutils/passwd.c */
IF_PASSWD(APPLET(passwd, BB_DIR_USR_BIN, BB_SUID_REQUIRE))
/* loginutils/su.c */
/* Needs to be run by root or be suid root - needs to change uid and gid: */
/* loginutils/su.c */
IF_SU(APPLET(su, BB_DIR_BIN, BB_SUID_REQUIRE))
/* loginutils/sulogin.c */
IF_SULOGIN(APPLET_NOEXEC(sulogin, sulogin, BB_DIR_SBIN, BB_SUID_DROP, sulogin))
/* loginutils/suw32.c */
IF_SUW32(APPLET_ODDNAME(su, suw32, BB_DIR_BIN, BB_SUID_DROP, suw32))
/* loginutils/vlock.c */
/* Needs to be run by root or be suid root - needs to change uid and gid: */
/* loginutils/vlock.c */
IF_VLOCK(APPLET(vlock, BB_DIR_USR_BIN, BB_SUID_REQUIRE))
/* e2fsprogs/chattr.c */
IF_CHATTR(APPLET_NOEXEC(chattr, chattr, BB_DIR_BIN, BB_SUID_DROP, chattr))
/* e2fsprogs/fsck.c */
IF_FSCK(APPLET(fsck, BB_DIR_SBIN, BB_SUID_DROP))
/* e2fsprogs/lsattr.c */
IF_LSATTR(APPLET_NOEXEC(lsattr, lsattr, BB_DIR_BIN, BB_SUID_DROP, lsattr))
/* e2fsprogs/tune2fs.c */
IF_TUNE2FS(APPLET_NOEXEC(tune2fs, tune2fs, BB_DIR_SBIN, BB_SUID_DROP, tune2fs))
/* modutils/depmod.c */
IF_DEPMOD(IF_NOT_MODPROBE_SMALL(APPLET(depmod, BB_DIR_SBIN, BB_SUID_DROP)))
/* modutils/insmod.c */
IF_INSMOD(IF_NOT_MODPROBE_SMALL(APPLET_NOEXEC(insmod, insmod, BB_DIR_SBIN, BB_SUID_DROP, insmod)))
/* modutils/lsmod.c */
IF_LSMOD(IF_NOT_MODPROBE_SMALL(APPLET_NOEXEC(lsmod, lsmod, BB_DIR_SBIN, BB_SUID_DROP, lsmod)))
/* modutils/modinfo.c */
IF_MODINFO(APPLET_NOEXEC(modinfo, modinfo, BB_DIR_SBIN, BB_SUID_DROP, modinfo))
/* modutils/modprobe-small.c */
IF_LSMOD(   IF_MODPROBE_SMALL(APPLET_NOEXEC( lsmod,    lsmod,    BB_DIR_SBIN, BB_SUID_DROP, lsmod   )))
/* modutils/modprobe-small.c */
IF_MODPROBE(IF_MODPROBE_SMALL(APPLET_NOEXEC( modprobe, modprobe, BB_DIR_SBIN, BB_SUID_DROP, modprobe)))
/* modutils/modprobe-small.c */
IF_DEPMOD(  IF_MODPROBE_SMALL(APPLET_ODDNAME(depmod,   modprobe, BB_DIR_SBIN, BB_SUID_DROP, depmod  )))
/* modutils/modprobe-small.c */
IF_INSMOD(  IF_MODPROBE_SMALL(APPLET_NOEXEC( insmod,   modprobe, BB_DIR_SBIN, BB_SUID_DROP, insmod  )))
/* modutils/modprobe-small.c */
IF_RMMOD(   IF_MODPROBE_SMALL(APPLET_NOEXEC( rmmod,    modprobe, BB_DIR_SBIN, BB_SUID_DROP, rmmod   )))
/* modutils/modprobe.c */
IF_MODPROBE(IF_NOT_MODPROBE_SMALL(APPLET_NOEXEC(modprobe, modprobe, BB_DIR_SBIN, BB_SUID_DROP, modprobe)))
/* modutils/rmmod.c */
IF_RMMOD(IF_NOT_MODPROBE_SMALL(APPLET_NOEXEC(rmmod, rmmod, BB_DIR_SBIN, BB_SUID_DROP, rmmod)))
/* util-linux/acpid.c */
IF_ACPID(APPLET(acpid, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/blkdiscard.c */
IF_BLKDISCARD(APPLET_NOEXEC(blkdiscard, blkdiscard, BB_DIR_USR_BIN, BB_SUID_DROP, blkdiscard))
/* util-linux/blkid.c */
IF_BLKID(APPLET_NOEXEC(blkid, blkid, BB_DIR_SBIN, BB_SUID_DROP, blkid))
/* util-linux/blockdev.c */
IF_BLOCKDEV(APPLET_NOEXEC(blockdev, blockdev, BB_DIR_SBIN, BB_SUID_DROP, blockdev))
/* util-linux/cal.c */
IF_CAL(APPLET_NOEXEC(cal, cal, BB_DIR_USR_BIN, BB_SUID_DROP, cal))
/* util-linux/chrt.c */
IF_CHRT(APPLET_NOEXEC(chrt, chrt, BB_DIR_USR_BIN, BB_SUID_DROP, chrt))
/* util-linux/dmesg.c */
IF_DMESG(APPLET(dmesg, BB_DIR_BIN, BB_SUID_DROP))
/* util-linux/eject.c */
IF_EJECT(APPLET(eject, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/fallocate.c */
IF_FALLOCATE(APPLET(fallocate, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/fatattr.c */
IF_FATATTR(APPLET_NOEXEC(fatattr, fatattr, BB_DIR_BIN, BB_SUID_DROP, fatattr))
/* util-linux/fatlabel.c */
IF_FATLABEL(APPLET(fatlabel, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/fbset.c */
IF_FBSET(APPLET(fbset, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* util-linux/fdformat.c */
IF_FDFORMAT(APPLET(fdformat, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* util-linux/fdisk.c */
IF_FDISK(APPLET(fdisk, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/findfs.c */
IF_FINDFS(APPLET(findfs, BB_DIR_SBIN, BB_SUID_MAYBE))
/* util-linux/flock.c */
IF_FLOCK(APPLET(flock, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/freeramdisk.c */
IF_FDFLUSH(   APPLET_ODDNAME(fdflush,     freeramdisk, BB_DIR_BIN,  BB_SUID_DROP, fdflush    ))
/* util-linux/freeramdisk.c */
IF_FREERAMDISK(APPLET_NOEXEC(freeramdisk, freeramdisk, BB_DIR_SBIN, BB_SUID_DROP, freeramdisk))
/* util-linux/fsck_minix.c */
IF_FSCK_MINIX(APPLET_ODDNAME(fsck.minix, fsck_minix, BB_DIR_SBIN, BB_SUID_DROP, fsck_minix))
/* util-linux/fsfreeze.c */
IF_FSFREEZE(APPLET_NOEXEC(fsfreeze, fsfreeze, BB_DIR_USR_SBIN, BB_SUID_DROP, fsfreeze))
/* util-linux/fstrim.c */
IF_FSTRIM(APPLET_NOEXEC(fstrim, fstrim, BB_DIR_SBIN, BB_SUID_DROP, fstrim))
/* util-linux/getopt.c */
IF_GETOPT(APPLET_NOEXEC(getopt, getopt, BB_DIR_BIN, BB_SUID_DROP, getopt))
/* util-linux/hexdump.c */
IF_HEXDUMP(APPLET_NOEXEC(hexdump, hexdump, BB_DIR_USR_BIN, BB_SUID_DROP, hexdump))
/* util-linux/hexdump.c */
IF_HD(APPLET_NOEXEC(hd, hexdump, BB_DIR_USR_BIN, BB_SUID_DROP, hd))
/* util-linux/hexdump_xxd.c */
IF_XXD(APPLET_NOEXEC(xxd, xxd, BB_DIR_USR_BIN, BB_SUID_DROP, xxd))
/* util-linux/hwclock.c */
IF_HWCLOCK(APPLET(hwclock, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/ionice.c */
IF_IONICE(APPLET_NOEXEC(ionice, ionice, BB_DIR_BIN, BB_SUID_DROP, ionice))
/* util-linux/ipcrm.c */
IF_IPCRM(APPLET_NOEXEC(ipcrm, ipcrm, BB_DIR_USR_BIN, BB_SUID_DROP, ipcrm))
/* util-linux/ipcs.c */
IF_IPCS(APPLET_NOEXEC(ipcs, ipcs, BB_DIR_USR_BIN, BB_SUID_DROP, ipcs))
/* util-linux/last.c */
IF_LAST(APPLET(last, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/losetup.c */
IF_LOSETUP(APPLET_NOEXEC(losetup, losetup, BB_DIR_SBIN, BB_SUID_DROP, losetup))
/* util-linux/lsblk.c */
IF_LSBLK(APPLET(lsblk, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/lspci.c */
IF_LSPCI(APPLET_NOEXEC(lspci, lspci, BB_DIR_USR_BIN, BB_SUID_DROP, lspci))
/* util-linux/lsusb.c */
IF_LSUSB(APPLET_NOEXEC(lsusb, lsusb, BB_DIR_USR_BIN, BB_SUID_DROP, lsusb))
/* util-linux/mdev.c */
IF_MDEV(APPLET(mdev, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/mesg.c */
IF_MESG(APPLET_NOFORK(mesg, mesg, BB_DIR_USR_BIN, BB_SUID_DROP, mesg))
/* util-linux/mkfs_ext2.c */
IF_MKE2FS(   APPLET_ODDNAME(mke2fs,    mkfs_ext2, BB_DIR_SBIN, BB_SUID_DROP, mkfs_ext2))
/* util-linux/mkfs_ext2.c */
IF_MKFS_EXT2(APPLET_ODDNAME(mkfs.ext2, mkfs_ext2, BB_DIR_SBIN, BB_SUID_DROP, mkfs_ext2))
/* util-linux/mkfs_minix.c */
IF_MKFS_MINIX(APPLET_ODDNAME(mkfs.minix, mkfs_minix, BB_DIR_SBIN, BB_SUID_DROP, mkfs_minix))
/* util-linux/mkfs_reiser.c */
IF_MKFS_REISER(APPLET_ODDNAME(mkfs.reiser, mkfs_reiser, BB_DIR_SBIN, BB_SUID_DROP, mkfs_reiser))
/* util-linux/mkfs_vfat.c */
IF_MKDOSFS(  APPLET_ODDNAME(mkdosfs,   mkfs_vfat, BB_DIR_SBIN, BB_SUID_DROP, mkfs_vfat))
/* util-linux/mkfs_vfat.c */
IF_MKFS_VFAT(APPLET_ODDNAME(mkfs.vfat, mkfs_vfat, BB_DIR_SBIN, BB_SUID_DROP, mkfs_vfat))
/* util-linux/mkswap.c */
IF_MKSWAP(APPLET(mkswap, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/more.c */
IF_MORE(APPLET(more, BB_DIR_BIN, BB_SUID_DROP))
/* util-linux/mount.c */
IF_MOUNT(APPLET(mount, BB_DIR_BIN, IF_DESKTOP(BB_SUID_MAYBE) IF_NOT_DESKTOP(BB_SUID_DROP)))
/* util-linux/mountpoint.c */
IF_MOUNTPOINT(APPLET_NOEXEC(mountpoint, mountpoint, BB_DIR_BIN, BB_SUID_DROP, mountpoint))
/* util-linux/nologin.c */
IF_NOLOGIN(APPLET_SCRIPTED(nologin, scripted, BB_DIR_USR_SBIN, BB_SUID_DROP, nologin))
/* util-linux/nsenter.c */
IF_NSENTER(APPLET(nsenter, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/pivot_root.c */
IF_PIVOT_ROOT(APPLET_NOFORK(pivot_root, pivot_root, BB_DIR_SBIN, BB_SUID_DROP, pivot_root))
/* util-linux/rdate.c */
IF_RDATE(APPLET(rdate, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* util-linux/rdev.c */
IF_RDEV(APPLET_NOEXEC(rdev, rdev, BB_DIR_USR_SBIN, BB_SUID_DROP, rdev))
/* util-linux/readprofile.c */
IF_READPROFILE(APPLET(readprofile, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* util-linux/renice.c */
IF_RENICE(APPLET_NOEXEC(renice, renice, BB_DIR_USR_BIN, BB_SUID_DROP, renice))
/* util-linux/rev.c */
IF_REV(APPLET(rev, BB_DIR_BIN, BB_SUID_DROP))
/* util-linux/rtcwake.c */
IF_RTCWAKE(APPLET(rtcwake, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* util-linux/script.c */
IF_SCRIPT(APPLET(script, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/scriptreplay.c */
IF_SCRIPTREPLAY(APPLET(scriptreplay, BB_DIR_BIN, BB_SUID_DROP))
/* util-linux/setarch.c */
IF_SETARCH(APPLET_NOEXEC(setarch, setarch, BB_DIR_BIN, BB_SUID_DROP, setarch))
/* util-linux/setarch.c */
IF_LINUX32(APPLET_NOEXEC(linux32, setarch, BB_DIR_BIN, BB_SUID_DROP, linux32))
/* util-linux/setarch.c */
IF_LINUX64(APPLET_NOEXEC(linux64, setarch, BB_DIR_BIN, BB_SUID_DROP, linux64))
/* util-linux/setpriv.c */
IF_SETPRIV(APPLET(setpriv, BB_DIR_BIN, BB_SUID_DROP))
/* util-linux/setsid.c */
IF_SETSID(APPLET(setsid, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/swaplabel.c */
IF_SWAPLABEL(APPLET(swaplabel, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/swaponoff.c */
IF_SWAPON( APPLET_ODDNAME(swapon,  swap_on_off, BB_DIR_SBIN, BB_SUID_DROP, swapon))
/* util-linux/swaponoff.c */
IF_SWAPOFF(APPLET_ODDNAME(swapoff, swap_on_off, BB_DIR_SBIN, BB_SUID_DROP, swapoff))
/* util-linux/switch_root.c */
IF_SWITCH_ROOT(APPLET(switch_root, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/switch_root.c */
IF_RUN_INIT(   APPLET_ODDNAME(run-init, switch_root, BB_DIR_SBIN, BB_SUID_DROP, run_init))
/* util-linux/taskset.c */
IF_TASKSET(APPLET_NOEXEC(taskset, taskset, BB_DIR_USR_BIN, BB_SUID_DROP, taskset))
/* util-linux/uevent.c */
IF_UEVENT(APPLET(uevent, BB_DIR_SBIN, BB_SUID_DROP))
/* util-linux/umount.c */
IF_UMOUNT(APPLET_NOEXEC(umount, umount, BB_DIR_BIN, BB_SUID_DROP, umount))
/* util-linux/unshare.c */
IF_UNSHARE(APPLET(unshare, BB_DIR_USR_BIN, BB_SUID_DROP))
/* util-linux/uuidgen.c */
IF_UUIDGEN(APPLET_NOFORK(uuidgen, uuidgen, BB_DIR_USR_BIN, BB_SUID_DROP, uuidgen))
/* util-linux/wall.c */
IF_WALL(APPLET(wall, BB_DIR_USR_BIN, BB_SUID_REQUIRE))
/* miscutils/adjtimex.c */
IF_ADJTIMEX(APPLET_NOFORK(adjtimex, adjtimex, BB_DIR_SBIN, BB_SUID_DROP, adjtimex))
/* miscutils/ascii.c */
IF_ASCII(APPLET(ascii, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/bbconfig.c */
IF_BBCONFIG(APPLET(bbconfig, BB_DIR_BIN, BB_SUID_DROP))
/* miscutils/bc.c */
IF_BC(APPLET(bc, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/bc.c */
IF_DC(APPLET(dc, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/beep.c */
IF_BEEP(APPLET(beep, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/chat.c */
IF_CHAT(APPLET(chat, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/conspy.c */
IF_CONSPY(APPLET(conspy, BB_DIR_BIN, BB_SUID_DROP))
/* miscutils/crond.c */
IF_CROND(APPLET(crond, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/crontab.c */
IF_CRONTAB(APPLET(crontab, BB_DIR_USR_BIN, BB_SUID_REQUIRE))
/* miscutils/devfsd.c */
IF_DEVFSD(APPLET(devfsd, BB_DIR_SBIN, BB_SUID_DROP))
/* miscutils/devmem.c */
IF_DEVMEM(APPLET(devmem, BB_DIR_SBIN, BB_SUID_DROP))
/* miscutils/drop.c */
IF_DROP(APPLET(drop, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/drop.c */
IF_CDROP(APPLET_ODDNAME(cdrop, drop, BB_DIR_USR_BIN, BB_SUID_DROP, cdrop))
/* miscutils/drop.c */
IF_PDROP(APPLET_ODDNAME(pdrop, drop, BB_DIR_USR_BIN, BB_SUID_DROP, pdrop))
/* miscutils/fbsplash.c */
IF_FBSPLASH(APPLET(fbsplash, BB_DIR_SBIN, BB_SUID_DROP))
/* miscutils/flash_eraseall.c */
IF_FLASH_ERASEALL(APPLET(flash_eraseall, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/flash_lock_unlock.c */
IF_FLASH_LOCK(  APPLET_ODDNAME(flash_lock,   flash_lock_unlock, BB_DIR_USR_SBIN, BB_SUID_DROP, flash_lock))
/* miscutils/flash_lock_unlock.c */
IF_FLASH_UNLOCK(APPLET_ODDNAME(flash_unlock, flash_lock_unlock, BB_DIR_USR_SBIN, BB_SUID_DROP, flash_unlock))
/* miscutils/flashcp.c */
IF_FLASHCP(APPLET(flashcp, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/getfattr.c */
IF_GETFATTR(APPLET_NOEXEC(getfattr, getfattr, BB_DIR_USR_BIN, BB_SUID_DROP, getfattr))
/* miscutils/hdparm.c */
IF_HDPARM(APPLET(hdparm, BB_DIR_SBIN, BB_SUID_DROP))
/* miscutils/hexedit.c */
IF_HEXEDIT(APPLET(hexedit, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/i2c_tools.c */
IF_I2CGET(APPLET(i2cget, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/i2c_tools.c */
IF_I2CSET(APPLET(i2cset, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/i2c_tools.c */
IF_I2CDUMP(APPLET(i2cdump, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/i2c_tools.c */
IF_I2CDETECT(APPLET(i2cdetect, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/i2c_tools.c */
IF_I2CTRANSFER(APPLET(i2ctransfer, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/iconv.c */
IF_ICONV(APPLET(iconv, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/inotifyd.c */
IF_INOTIFYD(APPLET(inotifyd, BB_DIR_SBIN, BB_SUID_DROP))
/* miscutils/jn.c */
IF_JN(APPLET_NOEXEC(jn, jn, BB_DIR_USR_BIN, BB_SUID_DROP, jn))
/* miscutils/less.c */
IF_LESS(APPLET(less, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/lsscsi.c */
IF_LSSCSI(APPLET_NOEXEC(lsscsi, lsscsi, BB_DIR_USR_BIN, BB_SUID_DROP, lsscsi))
/* miscutils/make.c */
IF_MAKE(APPLET(make, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/make.c */
IF_PDPMAKE(APPLET_ODDNAME(pdpmake, make, BB_DIR_USR_BIN, BB_SUID_DROP, make))
/* miscutils/makedevs.c */
IF_MAKEDEVS(APPLET_NOEXEC(makedevs, makedevs, BB_DIR_SBIN, BB_SUID_DROP, makedevs))
/* miscutils/man.c */
IF_MAN(APPLET(man, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/microcom.c */
IF_MICROCOM(APPLET(microcom, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/mim.c */
IF_MIM(APPLET_SCRIPTED(mim, scripted, BB_DIR_USR_SBIN, BB_SUID_DROP, mim))
/* miscutils/mt.c */
IF_MT(APPLET(mt, BB_DIR_BIN, BB_SUID_DROP))
/* miscutils/nandwrite.c */
IF_NANDWRITE(APPLET(nandwrite, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/nandwrite.c */
IF_NANDDUMP(APPLET_ODDNAME(nanddump, nandwrite, BB_DIR_USR_SBIN, BB_SUID_DROP, nanddump))
/* miscutils/partprobe.c */
IF_PARTPROBE(APPLET_NOEXEC(partprobe, partprobe, BB_DIR_USR_SBIN, BB_SUID_DROP, partprobe))
/* miscutils/raidautorun.c */
IF_RAIDAUTORUN(APPLET_NOEXEC(raidautorun, raidautorun, BB_DIR_SBIN, BB_SUID_DROP, raidautorun))
/* miscutils/readahead.c */
IF_READAHEAD(APPLET(readahead, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/rfkill.c */
IF_RFKILL(APPLET(rfkill, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/runlevel.c */
IF_RUNLEVEL(APPLET_NOEXEC(runlevel, runlevel, BB_DIR_SBIN, BB_SUID_DROP, runlevel))
/* miscutils/rx.c */
IF_RX(APPLET(rx, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/seedrng.c */
IF_SEEDRNG(APPLET(seedrng, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/setfattr.c */
IF_SETFATTR(APPLET_NOEXEC(setfattr, setfattr, BB_DIR_USR_BIN, BB_SUID_DROP, setfattr))
/* miscutils/setserial.c */
IF_SETSERIAL(APPLET_NOEXEC(setserial, setserial, BB_DIR_BIN, BB_SUID_DROP, setserial))
/* miscutils/strings.c */
IF_STRINGS(APPLET(strings, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/time.c */
IF_TIME(APPLET(time, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/tree.c */
IF_TREE(APPLET(tree, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/ts.c */
IF_TS(APPLET(ts, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/ttysize.c */
IF_TTYSIZE(APPLET_NOFORK(ttysize, ttysize, BB_DIR_USR_BIN, BB_SUID_DROP, ttysize))
/* miscutils/ubi_tools.c */
IF_UBIATTACH(   APPLET_ODDNAME(ubiattach, ubi_tools, BB_DIR_USR_SBIN, BB_SUID_DROP, ubiattach))
/* miscutils/ubi_tools.c */
IF_UBIDETACH(   APPLET_ODDNAME(ubidetach, ubi_tools, BB_DIR_USR_SBIN, BB_SUID_DROP, ubidetach))
/* miscutils/ubi_tools.c */
IF_UBIMKVOL(    APPLET_ODDNAME(ubimkvol,  ubi_tools, BB_DIR_USR_SBIN, BB_SUID_DROP, ubimkvol))
/* miscutils/ubi_tools.c */
IF_UBIRMVOL(    APPLET_ODDNAME(ubirmvol,  ubi_tools, BB_DIR_USR_SBIN, BB_SUID_DROP, ubirmvol))
/* miscutils/ubi_tools.c */
IF_UBIRSVOL(    APPLET_ODDNAME(ubirsvol,  ubi_tools, BB_DIR_USR_SBIN, BB_SUID_DROP, ubirsvol))
/* miscutils/ubi_tools.c */
IF_UBIUPDATEVOL(APPLET_ODDNAME(ubiupdatevol, ubi_tools, BB_DIR_USR_SBIN, BB_SUID_DROP, ubiupdatevol))
/* miscutils/ubirename.c */
IF_UBIRENAME(APPLET(ubirename, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* miscutils/volname.c */
IF_VOLNAME(APPLET(volname, BB_DIR_USR_BIN, BB_SUID_DROP))
/* miscutils/watchdog.c */
IF_WATCHDOG(APPLET(watchdog, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/arp.c */
IF_ARP(APPLET(arp, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/arping.c */
IF_ARPING(APPLET(arping, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/brctl.c */
IF_BRCTL(APPLET_NOEXEC(brctl, brctl, BB_DIR_USR_SBIN, BB_SUID_DROP, brctl))
/* networking/dnsd.c */
IF_DNSD(APPLET(dnsd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/ether-wake.c */
IF_ETHER_WAKE(APPLET_ODDNAME(ether-wake, ether_wake, BB_DIR_USR_SBIN, BB_SUID_DROP, ether_wake))
/* networking/ftpd.c */
IF_FTPD(APPLET(ftpd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/ftpgetput.c */
IF_FTPGET(APPLET_ODDNAME(ftpget, ftpgetput, BB_DIR_USR_BIN, BB_SUID_DROP, ftpget))
/* networking/ftpgetput.c */
IF_FTPPUT(APPLET_ODDNAME(ftpput, ftpgetput, BB_DIR_USR_BIN, BB_SUID_DROP, ftpput))
/* networking/hostname.c */
IF_DNSDOMAINNAME(APPLET_NOEXEC(dnsdomainname, hostname, BB_DIR_BIN, BB_SUID_DROP, dnsdomainname))
/* networking/hostname.c */
IF_HOSTNAME(     APPLET_NOEXEC(hostname,      hostname, BB_DIR_BIN, BB_SUID_DROP, hostname     ))
/* networking/httpd.c */
IF_HTTPD(APPLET(httpd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/ifconfig.c */
IF_IFCONFIG(APPLET(ifconfig, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/ifenslave.c */
IF_IFENSLAVE(APPLET_NOEXEC(ifenslave, ifenslave, BB_DIR_SBIN, BB_SUID_DROP, ifenslave))
/* networking/ifplugd.c */
IF_IFPLUGD(APPLET(ifplugd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/ifupdown.c */
IF_IFUP(  APPLET_ODDNAME(ifup,   ifupdown, BB_DIR_SBIN, BB_SUID_DROP, ifup))
/* networking/ifupdown.c */
IF_IFDOWN(APPLET_ODDNAME(ifdown, ifupdown, BB_DIR_SBIN, BB_SUID_DROP, ifdown))
/* networking/inetd.c */
IF_INETD(APPLET(inetd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/ip.c */
IF_IP(      APPLET_NOEXEC(ip      , ip      , BB_DIR_SBIN, BB_SUID_DROP, ip      ))
/* networking/ip.c */
IF_IPADDR(  APPLET_NOEXEC(ipaddr  , ipaddr  , BB_DIR_SBIN, BB_SUID_DROP, ipaddr  ))
/* networking/ip.c */
IF_IPLINK(  APPLET_NOEXEC(iplink  , iplink  , BB_DIR_SBIN, BB_SUID_DROP, iplink  ))
/* networking/ip.c */
IF_IPROUTE( APPLET_NOEXEC(iproute , iproute , BB_DIR_SBIN, BB_SUID_DROP, iproute ))
/* networking/ip.c */
IF_IPRULE(  APPLET_NOEXEC(iprule  , iprule  , BB_DIR_SBIN, BB_SUID_DROP, iprule  ))
/* networking/ip.c */
IF_IPTUNNEL(APPLET_NOEXEC(iptunnel, iptunnel, BB_DIR_SBIN, BB_SUID_DROP, iptunnel))
/* networking/ip.c */
IF_IPNEIGH( APPLET_NOEXEC(ipneigh , ipneigh , BB_DIR_SBIN, BB_SUID_DROP, ipneigh ))
/* networking/ipcalc.c */
IF_IPCALC(APPLET_NOEXEC(ipcalc, ipcalc, BB_DIR_BIN, BB_SUID_DROP, ipcalc))
/* networking/isrv_identd.c */
IF_FAKEIDENTD(APPLET(fakeidentd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/nameif.c */
IF_NAMEIF(APPLET_NOEXEC(nameif, nameif, BB_DIR_SBIN, BB_SUID_DROP, nameif))
/* networking/nbd-client.c */
IF_NBDCLIENT(APPLET_NOEXEC(nbd-client, nbdclient, BB_DIR_USR_SBIN, BB_SUID_DROP, nbdclient))
/* networking/nc.c */
IF_NC(APPLET(nc, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/nc.c */
IF_NETCAT(APPLET_ODDNAME(netcat, nc,  BB_DIR_USR_BIN, BB_SUID_DROP, nc))
/* networking/netstat.c */
IF_NETSTAT(APPLET(netstat, BB_DIR_BIN, BB_SUID_DROP))
/* networking/nslookup.c */
IF_NSLOOKUP(APPLET(nslookup, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/ntpd.c */
IF_NTPD(APPLET(ntpd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/ping.c */
IF_PING(APPLET(ping, BB_DIR_BIN, BB_SUID_MAYBE))
/* networking/ping.c */
IF_PING6(APPLET(ping6, BB_DIR_BIN, BB_SUID_MAYBE))
/* networking/pscan.c */
IF_PSCAN(APPLET(pscan, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/route.c */
IF_ROUTE(APPLET(route, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/slattach.c */
IF_SLATTACH(APPLET(slattach, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/ssl_client.c */
IF_SSL_CLIENT(APPLET(ssl_client, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/ssl_server.c */
IF_SSL_SERVER(APPLET(ssl_server, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/tc.c */
IF_TC(APPLET(tc, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/tcpudp.c */
IF_TCPSVD(APPLET_ODDNAME(tcpsvd, tcpudpsvd, BB_DIR_USR_BIN, BB_SUID_DROP, tcpsvd))
/* networking/tcpudp.c */
IF_UDPSVD(APPLET_ODDNAME(udpsvd, tcpudpsvd, BB_DIR_USR_BIN, BB_SUID_DROP, udpsvd))
/* networking/telnet.c */
IF_TELNET(APPLET(telnet, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/telnetd.c */
IF_TELNETD(APPLET(telnetd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/tftp.c */
#if ENABLE_FEATURE_TFTP_GET || ENABLE_FEATURE_TFTP_PUT
/* networking/tftp.c */
IF_TFTP(APPLET(tftp, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/tftp.c */
IF_TFTPD(APPLET(tftpd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/tftp.c */
#endif
/* networking/traceroute.c */
IF_TRACEROUTE(APPLET(traceroute, BB_DIR_USR_BIN, BB_SUID_MAYBE))
/* networking/traceroute.c */
IF_TRACEROUTE6(APPLET(traceroute6, BB_DIR_USR_BIN, BB_SUID_MAYBE))
/* networking/tunctl.c */
IF_TUNCTL(APPLET_NOEXEC(tunctl, tunctl, BB_DIR_SBIN, BB_SUID_DROP, tunctl))
/* networking/vconfig.c */
IF_VCONFIG(APPLET_NOEXEC(vconfig, vconfig, BB_DIR_SBIN, BB_SUID_DROP, vconfig))
/* networking/wget.c */
IF_WGET(APPLET(wget, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/whois.c */
IF_WHOIS(APPLET(whois, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/zcip.c */
IF_ZCIP(APPLET(zcip, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/udhcp/d6_dhcpc.c */
IF_UDHCPC6(APPLET(udhcpc6, BB_DIR_USR_BIN, BB_SUID_DROP))
/* networking/udhcp/dhcpc.c */
IF_UDHCPC(APPLET(udhcpc, BB_DIR_SBIN, BB_SUID_DROP))
/* networking/udhcp/dhcpd.c */
IF_UDHCPD(APPLET(udhcpd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/udhcp/dhcprelay.c */
IF_DHCPRELAY(APPLET(dhcprelay, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* networking/udhcp/dumpleases.c */
IF_DUMPLEASES(APPLET_NOEXEC(dumpleases, dumpleases, BB_DIR_USR_BIN, BB_SUID_DROP, dumpleases))
/* printutils/lpd.c */
IF_LPD(APPLET(lpd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* printutils/lpr.c */
IF_LPQ(APPLET_ODDNAME(lpq, lpqr, BB_DIR_USR_BIN, BB_SUID_DROP, lpq))
/* printutils/lpr.c */
IF_LPR(APPLET_ODDNAME(lpr, lpqr, BB_DIR_USR_BIN, BB_SUID_DROP, lpr))
/* mailutils/makemime.c */
IF_MAKEMIME(APPLET(makemime, BB_DIR_BIN, BB_SUID_DROP))
/* mailutils/popmaildir.c */
IF_POPMAILDIR(APPLET(popmaildir, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* mailutils/reformime.c */
IF_REFORMIME(APPLET(reformime, BB_DIR_BIN, BB_SUID_DROP))
/* mailutils/sendmail.c */
IF_SENDMAIL(APPLET(sendmail, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* procps/free.c */
IF_FREE(APPLET_NOFORK(free, free, BB_DIR_USR_BIN, BB_SUID_DROP, free))
/* procps/fuser.c */
IF_FUSER(APPLET(fuser, BB_DIR_USR_BIN, BB_SUID_DROP))
/* procps/iostat.c */
IF_IOSTAT(APPLET(iostat, BB_DIR_BIN, BB_SUID_DROP))
/* procps/kill.c */
IF_KILL(    APPLET_NOFORK(kill,     kill, BB_DIR_BIN,      BB_SUID_DROP, kill))
/* procps/kill.c */
IF_KILLALL( APPLET_NOFORK(killall,  kill, BB_DIR_USR_BIN,  BB_SUID_DROP, killall))
/* procps/kill.c */
IF_KILLALL5(APPLET_NOFORK(killall5, kill, BB_DIR_USR_SBIN, BB_SUID_DROP, killall5))
/* procps/lsof.c */
IF_LSOF(APPLET(lsof, BB_DIR_USR_BIN, BB_SUID_DROP))
/* procps/mpstat.c */
IF_MPSTAT(APPLET(mpstat, BB_DIR_BIN, BB_SUID_DROP))
/* procps/nmeter.c */
IF_NMETER(APPLET(nmeter, BB_DIR_USR_BIN, BB_SUID_DROP))
/* procps/pgrep.c */
IF_PGREP(APPLET_ODDNAME(pgrep, pgrep, BB_DIR_USR_BIN, BB_SUID_DROP, pgrep))
/* procps/pgrep.c */
IF_PKILL(APPLET_ODDNAME(pkill, pgrep, BB_DIR_USR_BIN, BB_SUID_DROP, pkill))
/* procps/pidof.c */
IF_PIDOF(APPLET(pidof, BB_DIR_BIN, BB_SUID_DROP))
/* procps/pmap.c */
IF_PMAP(APPLET(pmap, BB_DIR_USR_BIN, BB_SUID_DROP))
/* procps/powertop.c */
IF_POWERTOP(APPLET(powertop, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* procps/ps.c */
IF_PS(    APPLET_NOEXEC(ps,     ps,  BB_DIR_BIN, BB_SUID_DROP, ps))
/* procps/ps.c */
IF_MINIPS(APPLET_NOEXEC(minips, ps,  BB_DIR_BIN, BB_SUID_DROP, ps))
/* procps/pstree.c */
IF_PSTREE(APPLET_NOEXEC(pstree, pstree, BB_DIR_USR_BIN, BB_SUID_DROP, pstree))
/* procps/pwdx.c */
IF_PWDX(APPLET_NOFORK(pwdx, pwdx, BB_DIR_USR_BIN, BB_SUID_DROP, pwdx))
/* procps/smemcap.c */
IF_SMEMCAP(APPLET(smemcap, BB_DIR_USR_BIN, BB_SUID_DROP))
/* procps/sysctl.c */
IF_BB_SYSCTL(APPLET_NOEXEC(sysctl, sysctl, BB_DIR_SBIN, BB_SUID_DROP, sysctl))
/* procps/top.c */
IF_TOP(APPLET(top, BB_DIR_USR_BIN, BB_SUID_DROP))
/* procps/uptime.c */
IF_UPTIME(APPLET_NOEXEC(uptime, uptime, BB_DIR_USR_BIN, BB_SUID_DROP, uptime))
/* procps/vmstat.c */
IF_VMSTAT(APPLET(vmstat, BB_DIR_BIN, BB_SUID_DROP))
/* procps/watch.c */
IF_WATCH(APPLET(watch, BB_DIR_BIN, BB_SUID_DROP))
/* runit/chpst.c */
IF_CHPST(    APPLET_NOEXEC(chpst,     chpst, BB_DIR_USR_BIN, BB_SUID_DROP, chpst))
/* runit/chpst.c */
IF_ENVDIR(   APPLET_NOEXEC(envdir,    chpst, BB_DIR_USR_BIN, BB_SUID_DROP, envdir))
/* runit/chpst.c */
IF_ENVUIDGID(APPLET_NOEXEC(envuidgid, chpst, BB_DIR_USR_BIN, BB_SUID_DROP, envuidgid))
/* runit/chpst.c */
IF_SETUIDGID(APPLET_NOEXEC(setuidgid, chpst, BB_DIR_USR_BIN, BB_SUID_DROP, setuidgid))
/* runit/chpst.c */
IF_SOFTLIMIT(APPLET_NOEXEC(softlimit, chpst, BB_DIR_USR_BIN, BB_SUID_DROP, softlimit))
/* runit/runsv.c */
IF_RUNSV(APPLET(runsv, BB_DIR_USR_BIN, BB_SUID_DROP))
/* runit/runsvdir.c */
IF_RUNSVDIR(APPLET(runsvdir, BB_DIR_USR_BIN, BB_SUID_DROP))
/* runit/sv.c */
IF_SV(  APPLET_NOEXEC(sv,   sv,   BB_DIR_USR_BIN, BB_SUID_DROP, sv  ))
/* runit/sv.c */
IF_SVC( APPLET_NOEXEC(svc,  svc,  BB_DIR_USR_BIN, BB_SUID_DROP, svc ))
/* runit/sv.c */
IF_SVOK(APPLET_NOEXEC(svok, svok, BB_DIR_USR_BIN, BB_SUID_DROP, svok))
/* runit/svlogd.c */
IF_SVLOGD(APPLET(svlogd, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/chcon.c */
IF_CHCON(APPLET(chcon, BB_DIR_USR_BIN, BB_SUID_DROP))
/* selinux/getenforce.c */
IF_GETENFORCE(APPLET(getenforce, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/getsebool.c */
IF_GETSEBOOL(APPLET(getsebool, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/load_policy.c */
IF_LOAD_POLICY(APPLET(load_policy, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/matchpathcon.c */
IF_MATCHPATHCON(APPLET(matchpathcon, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/runcon.c */
IF_RUNCON(APPLET(runcon, BB_DIR_USR_BIN, BB_SUID_DROP))
/* selinux/selinuxenabled.c */
IF_SELINUXENABLED(APPLET(selinuxenabled, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/sestatus.c */
IF_SESTATUS(APPLET(sestatus, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/setenforce.c */
IF_SETENFORCE(APPLET(setenforce, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* selinux/setfiles.c */
IF_SETFILES(APPLET(setfiles, BB_DIR_SBIN, BB_SUID_DROP))
/* selinux/setfiles.c */
IF_RESTORECON(APPLET_ODDNAME(restorecon, setfiles, BB_DIR_SBIN, BB_SUID_DROP, restorecon))
/* selinux/setsebool.c */
IF_SETSEBOOL(APPLET(setsebool, BB_DIR_USR_SBIN, BB_SUID_DROP))
/* shell/ash.c */
IF_ASH(APPLET(ash, BB_DIR_BIN, BB_SUID_DROP))
/* shell/ash.c */
IF_SH_IS_ASH(  APPLET_ODDNAME(sh,   ash, BB_DIR_BIN, BB_SUID_DROP, ash))
/* shell/ash.c */
IF_PLATFORM_MINGW32(
/* shell/ash.c */
IF_SH_IS_ASH(  APPLET_ODDNAME(lash, ash, BB_DIR_BIN, BB_SUID_DROP, ash))
/* shell/ash.c */
)
/* shell/ash.c */
IF_BASH_IS_ASH(APPLET_ODDNAME(bash, ash, BB_DIR_BIN, BB_SUID_DROP, ash))
/* shell/cttyhack.c */
IF_CTTYHACK(APPLET_NOEXEC(cttyhack, cttyhack, BB_DIR_BIN, BB_SUID_DROP, cttyhack))
/* shell/hush.c */
IF_HUSH(APPLET(hush, BB_DIR_BIN, BB_SUID_DROP))
/* shell/hush.c */
IF_SH_IS_HUSH(  APPLET_ODDNAME(sh,   hush, BB_DIR_BIN, BB_SUID_DROP, hush))
/* shell/hush.c */
IF_BASH_IS_HUSH(APPLET_ODDNAME(bash, hush, BB_DIR_BIN, BB_SUID_DROP, hush))
/* sysklogd/klogd.c */
IF_KLOGD(APPLET(klogd, BB_DIR_SBIN, BB_SUID_DROP))
/* sysklogd/logger.c */
IF_LOGGER(APPLET(logger, BB_DIR_USR_BIN, BB_SUID_DROP))
/* sysklogd/logread.c */
IF_LOGREAD(APPLET(logread, BB_DIR_SBIN, BB_SUID_DROP))
/* sysklogd/syslogd.c */
IF_SYSLOGD(APPLET(syslogd, BB_DIR_SBIN, BB_SUID_DROP))



#if !defined(PROTOTYPES) && !defined(NAME_MAIN) && !defined(MAKE_USAGE) \
	&& !defined(MAKE_LINKS) && !defined(MAKE_SUID)
};
#endif

#undef APPLET
#undef APPLET_ODDNAME
#undef APPLET_NOEXEC
#undef APPLET_NOFORK
#undef APPLET_SCRIPTED
