## BusyBox built with Zig Build

A native Zig build system for BusyBox, completely replacing upstream's GNU Make and Kbuild infrastructure with native `build.zig` steps in Zig 0.17. The advantage is clear: this building system takes 8 minutes to provide the same functional output that other buildings based on more conventional toolchains require one hour to make.

- This build code is GPLv2 licensed  by Roberto A. Foglietta,forked from [dasimmet/busybox](https://codeberg.org/dasimmet/busybox), based on the original `.forgejo/workflows/ci.yaml` released under MIT license by Tobias Simetsreiter [codeberg.org/dasimmet](https://codeberg.org/dasimmet)

- While BusyBox itself is GPLv2 licensed.

### Key Features

- **No Kbuild / Make Dependency**: Compiles directly from upstream sources using Zig's C toolchain.
- **Unix and Windows (busybox-w32) Support**: Targets both Linux/Unix and Windows natively with separate target based configurations.
  naturally, windows has a much reduced featureset.
- **Generated Configuration (`KConfig.zon`)**: BusyBox's KConfig options are parsed into `.zon`
  databases (`src/generated/unix/KConfig.zon` and `src/generated/windows/KConfig.zon`),
  providing type-safe build configuration and C source dependency tracking.
- **Flexible Configuration Options**: Customize features via command-line `-D` flags,
  load Kconfig `.config` / defconfig files with `-Dkconfigfile`, or load Zon configurations with `-Dkconfigzonfile`.
- **Embedded Scripts**: Generates `embedded_scripts.h` at build time when shell embedded
  scripts (`FEATURE_SH_EMBEDDED_SCRIPTS`) are enabled.
- **Zero-Dependency Static Binaries**: Cross-compile standalone multicall binaries
  for Linux (musl) and Windows (MinGW) without external toolchains.

---

### Static busybox, example

Four targets provided in 7m 54s:

- `busybox-aarch64-linux-musl`
- `busybox-x86-linux-musl`
- `busybox-x86_64-linux-musl`
- `busybox-x86_64-windows-gnu`

```
BusyBox v1.38.0 (2026-07-31 11:43:21 CEST) multi-call binary.
BusyBox is copyrighted by many authors between 1998-2015.
Licensed under GPLv2. See source distribution for detailed
copyright notices.

Usage: busybox [function [arguments]...]
   or: busybox --list[-full]
   or: busybox --show SCRIPT
   or: busybox --install [-s] [DIR]
   or: function [arguments]...

	BusyBox is a multi-call binary that combines many common Unix
	utilities into a single executable.  Most people will create a
	link to busybox for each function they wish to use and BusyBox
	will act like whatever it was invoked as.

Currently defined functions:

[, [[, acpid, addgroup, adduser, adjtimex, ar, arch, arp, arping, ascii, ash, awk, base32, base64, basename, bc, beep,
blkdiscard, blkid, blockdev, bootchartd, brctl, bunzip2, bzcat, bzip2, cal, cat, chat, chattr, chgrp, chmod, chown,
chpasswd, chpst, chroot, chrt, chvt, cksum, clear, cmp, comm, conspy, cp, cpio, crc32, crond, crontab, cryptpw,
cttyhack, cut, date, dc, dd, deallocvt, delgroup, deluser, depmod, devmem, df, dhcprelay, diff, dirname, dmesg, dnsd,
dnsdomainname, dos2unix, dpkg, dpkg-deb, du, dumpkmap, dumpleases, echo, ed, egrep, eject, env, envdir, envuidgid,
ether-wake, expand, expr, factor, fakeidentd, fallocate, false, fatattr, fbset, fbsplash, fdflush, fdformat, fdisk,
fgconsole, fgrep, find, findfs, flash_eraseall, flash_lock, flash_unlock, flashcp, flock, fold, free, freeramdisk,
fsck, fsck.minix, fsfreeze, fstrim, fsync, ftpd, ftpget, ftpput, fuser, getfattr, getopt, getty, grep, groups, gunzip,
gzip, halt, hd, hdparm, head, hexdump, hexedit, hostid, hostname, httpd, hush, hwclock, i2cdetect, i2cdump, i2cget,
i2cset, i2ctransfer, id, ifconfig, ifdown, ifenslave, ifplugd, ifup, inetd, init, inotifyd, insmod, install, ionice,
iostat, ip, ipaddr, ipcalc, ipcrm, ipcs, iplink, ipneigh, iproute, iprule, iptunnel, kbd_mode, kill, killall,
killall5, klogd, last, less, link, linux32, linux64, linuxrc, ln, loadfont, loadkmap, logger, login, logname, logread,
losetup, lpd, lpq, lpr, ls, lsattr, lsblk, lsmod, lsof, lspci, lsscsi, lsusb, lzcat, lzma, lzop, makedevs, makemime,
man, md5sum, mdev, mesg, microcom, mim, mkdir, mkdosfs, mke2fs, mkfifo, mkfs.ext2, mkfs.minix, mkfs.reiser, mkfs.vfat,
mknod, mkpasswd, mkswap, mktemp, modinfo, modprobe, more, mount, mountpoint, mpstat, mt, mv, nameif, nanddump,
nandwrite, nbd-client, nc, netcat, netstat, nice, nl, nmeter, nohup, nologin, nproc, nsenter, nslookup, ntpd, od,
openvt, partprobe, passwd, paste, patch, pgrep, pidof, ping, ping6, pipe_progress, pivot_root, pkill, pmap,
popmaildir, poweroff, powertop, printenv, printf, ps, pscan, pstree, pwd, pwdx, raidautorun, rdate, rdev, readahead,
readlink, readprofile, realpath, reboot, reformime, renice, reset, resize, resume, rev, rfkill, rm, rmdir, rmmod,
route, rpm, rpm2cpio, rtcwake, run-init, run-parts, runlevel, runsv, runsvdir, rx, script, scriptreplay, sed, seedrng,
sendmail, seq, setarch, setconsole, setfattr, setfont, setkeycodes, setlogcons, setpriv, setserial, setsid, setuidgid,
sh, sha1sum, sha256sum, sha384sum, sha3sum, sha512sum, showkey, shred, shuf, slattach, sleep, smemcap, softlimit,
sort, split, ssl_client, ssl_server, start-stop-daemon, stat, strings, stty, su, sulogin, sum, sv, svc, svlogd, svok,
swapoff, swapon, switch_root, sync, sysctl, syslogd, tac, tail, tar, taskset, tcpsvd, tee, telnet, telnetd, test,
tftp, tftpd, time, timeout, top, touch, tr, traceroute, traceroute6, tree, true, truncate, ts, tsort, tty, ttysize,
tunctl, ubiattach, ubidetach, ubimkvol, ubirename, ubirmvol, ubirsvol, ubiupdatevol, udhcpc, udhcpc6, udhcpd, udpsvd,
uevent, umount, uname, unexpand, uniq, unix2dos, unlink, unlzma, unshare, unxz, unzip, uptime, users, usleep,
uudecode, uuencode, uuidgen, vconfig, vi, vlock, vmstat, volname, w, wall, watch, watchdog, wc, wget, which, who,
whoami, whois, xargs, xxd, xz, xzcat, yes, zcat, zcip
```

---

### Building

#### Prerequisites

Zig `0.17.0`

#### Compile BusyBox

Build the static `bb` library and the `busybox` multicall binary:

```bash
zig build
```

The resulting binary is placed in `zig-out/bin/busybox` (or `zig-out/bin/busybox.exe` on Windows).

Test the build:

```bash
./zig-out/bin/busybox --help
./zig-out/bin/busybox echo "Hello from Zig BusyBox!"
```

#### Release & Optimization Modes

Build a size-optimized release binary (`ReleaseSmall`):

```bash
zig build -Doptimize=ReleaseSmall
```

#### Cross-Compilation

To cross-compile for other architectures and operating systems, pass `-Dtarget`:

```bash
# 64-bit Linux (musl)
zig build -Dtarget=x86_64-linux-musl -Doptimize=ReleaseSmall

# 32-bit x86 Linux (musl)
zig build -Dtarget=x86-linux-musl -Doptimize=ReleaseSmall

# 64-bit ARM Linux (musl)
zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseSmall

# 64-bit Windows (MinGW)
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSmall
```

Use `-p` (`--prefix`) to direct target outputs into separate subdirectories:

```bash
zig build -Dtarget=x86_64-linux-musl -Doptimize=ReleaseSmall -p zig-out/x86_64-linux-musl
```

---

### Configuration

BusyBox options can be configured in three ways:

#### 1. Command-Line Options (`-D<OPTION>=<value>`)

Individual Kconfig options can be toggled directly from the command line:

```bash
# Enable or disable specific applets and features
zig build -DVI=true -DWGET=true -DSTATIC=true

# Enable embedded scripts support in the shell
zig build -DFEATURE_SH_EMBEDDED_SCRIPTS=true

# Configure string or integer settings
zig build -DFEATURE_COPYBUF_KB=8
```

#### 2. Kconfig `.config` / Defconfig Files (`-Dkconfigfile`)

Load an existing BusyBox `.config` or `defconfig` file (such as configurations from upstream BusyBox's `configs/` directory):

```bash
zig build -Dkconfigfile=path/to/TEST_rh9_defconfig
```

Partial configuration files are fully supported; any missing options are automatically populated with target-appropriate defaults.

###v 3. Zon Configuration Files (`-Dkconfigzonfile`)

Load a `.zon` formatted configuration file:

```bash
zig build -Dkconfigzonfile=path/to/Config.zon
```

> **Note:** `-Dkconfigfile` and `-Dkconfigzonfile` are mutually exclusive.

The fully resolved configuration is also exported as `Config.zon` to `zig-out/include/Config.zon`.

---

### Build Architecture

#### Build Process

BusyBox source files contain embedded `//config:`, `//usage:`, and `//applet:` metadata snippets. To replicate the Kbuild infrastructure with Zig:

1. A scanner tool (`src/gen_build_files.zig`) parses upstream sources, extracting Kconfig trees, applets, and usage documentation.
2. The extracted metadata is stored in `src/generated/{unix,windows}/KConfig.zon`.
3. `build.zig` evaluates `KConfig.zon` at configure time, applies defaults and
   user `-D` overrides, generates `autoconf.h` and other required generated headers,
   and resolves the active C source files (`cfiles`) to compile based on the active
   options.

#### Implicit `autoconf.h` Inclusion

Upstream BusyBox C sources rely on `-include autoconf.h` to access configuration macros.
To ensure compatibility with Zig's module caching without polluting compiler working directories,
`build.zig` synthesizes wrapper C files:

```c
#include "autoconf.h"
#include "<path/to/actual/c/file/inside/busybox/repo.c>"
```

This allows `#include "autoconf.h"` to resolve across all compilation units using `-I` include paths provided by Zig `LazyPath`s.

#### Regenerating Sources and `KConfig.zon`

When upgrading or changing the underlying BusyBox upstream sources, regenerate the configuration database and generated headers using `update-src`:

```bash
# Update Unix/Linux sources and database
zig build update-src

# Update Windows sources and database
zig build -Dtarget=x86_64-windows-gnu update-src
```

This updates:
- `src/generated/{unix,windows}/KConfig.zon`: Topologically sorted options and source condition mappings
- `src/generated/{unix,windows}/include/applets.h`: Injected applet metadata table
- `src/generated/{unix,windows}/include/usage.h`: Injected usage documentation table

---

## Supported Targets

All targets listed below are tested and verified to compile cleanly with the native Zig build system:

| Architecture            | Target Triple              | Libc  | Linkage | Status   |
| :---------------------- | :------------------------- | :---- | :------ | :------- |
| **x86_64**              | `x86_64-linux-musl`        | musl  | Static  | Verified |
| **x86_64**              | `x86_64-linux-gnu`         | glibc | Dynamic | Verified |
| **x86_64 (Windows)**    | `x86_64-windows-gnu`       | mingw | Static  | Verified |
| **x86 (i386)**          | `x86-linux-musl`           | musl  | Static  | Verified |
| **x86 (i386)**          | `x86-linux-gnu`            | glibc | Dynamic | Verified |
| **AArch64 (ARM64)**     | `aarch64-linux-musl`       | musl  | Static  | Verified |
| **AArch64 (ARM64)**     | `aarch64-linux-gnu`        | glibc | Dynamic | Verified |
| **ARM (Hard Float)**    | `arm-linux-musleabihf`     | musl  | Static  | Verified |
| **ARM (Soft Float)**    | `arm-linux-musleabi`       | musl  | Static  | Verified |
| **RISC-V (64-bit)**     | `riscv64-linux-musl`       | musl  | Static  | Verified |
| **RISC-V (64-bit)**     | `riscv64-linux-gnu`        | glibc | Dynamic | Verified |
| **RISC-V (32-bit)**     | `riscv32-linux-musl`       | musl  | Static  | Verified |
| **PowerPC (64-bit LE)** | `powerpc64le-linux-musl`   | musl  | Static  | Verified |
| **MIPS (32-bit LE)**    | `mipsel-linux-musleabi`    | musl  | Static  | Verified |
| **MIPS (64-bit LE)**    | `mips64el-linux-muslabi64` | musl  | Static  | Verified |
| **s390x (IBM Z)**       | `s390x-linux-musl`         | musl  | Static  | Verified |
| **LoongArch (64-bit)**  | `loongarch64-linux-musl`   | musl  | Static  | Verified |

#### CI Pre-Built Artifacts

Continuous integration automatically runs tests, checks formatting,
and produces `ReleaseSmall` binaries for the following targets, uploaded as workflow artifacts:
- `busybox-x86_64-linux-musl`
- `busybox-x86-linux-musl`
- `busybox-aarch64-linux-musl`
- `busybox-x86_64-windows-gnu`

---

### Testing and Formatting

Run the unit tests across all Zig sources and the full BusyBox testsuite:

```bash
zig build test
```

Run the BusyBox testsuite independently (or filter to specific applets):

```bash
# Run all testsuite tests
zig build testsuite

# Run tests for specific applets
zig build testsuite -- cat echo date
```

Format the repository:

```bash
# Format sources
zig build fmt
```
