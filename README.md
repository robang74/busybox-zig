# BusyBox built with Zig Build

A native Zig build system for [BusyBox](https://busybox.net/), completely replacing
upstream's GNU Make and Kbuild infrastructure with native `build.zig` steps in Zig 0.17.

This build code is MIT licensed; BusyBox itself is GPLv2 licensed.

## Key Features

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

## Building

### Prerequisites

Zig `0.17.0`

### Compile BusyBox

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

### Release & Optimization Modes

Build a size-optimized release binary (`ReleaseSmall`):

```bash
zig build -Doptimize=ReleaseSmall
```

### Cross-Compilation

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

## Configuration

BusyBox options can be configured in three ways:

### 1. Command-Line Options (`-D<OPTION>=<value>`)

Individual Kconfig options can be toggled directly from the command line:

```bash
# Enable or disable specific applets and features
zig build -DVI=true -DWGET=true -DSTATIC=true

# Enable embedded scripts support in the shell
zig build -DFEATURE_SH_EMBEDDED_SCRIPTS=true

# Configure string or integer settings
zig build -DFEATURE_COPYBUF_KB=8
```

### 2. Kconfig `.config` / Defconfig Files (`-Dkconfigfile`)

Load an existing BusyBox `.config` or `defconfig` file (such as configurations from upstream BusyBox's `configs/` directory):

```bash
zig build -Dkconfigfile=path/to/TEST_rh9_defconfig
```

Partial configuration files are fully supported; any missing options are automatically populated with target-appropriate defaults.

### 3. Zon Configuration Files (`-Dkconfigzonfile`)

Load a `.zon` formatted configuration file:

```bash
zig build -Dkconfigzonfile=path/to/Config.zon
```

> **Note:** `-Dkconfigfile` and `-Dkconfigzonfile` are mutually exclusive.

The fully resolved configuration is also exported as `Config.zon` to `zig-out/include/Config.zon`.

---

## Build Architecture

### Build Process

BusyBox source files contain embedded `//config:`, `//usage:`, and `//applet:` metadata snippets. To replicate the Kbuild infrastructure with Zig:

1. A scanner tool (`src/gen_build_files.zig`) parses upstream sources, extracting Kconfig trees, applets, and usage documentation.
2. The extracted metadata is stored in `src/generated/{unix,windows}/KConfig.zon`.
3. `build.zig` evaluates `KConfig.zon` at configure time, applies defaults and
   user `-D` overrides, generates `autoconf.h` and other required generated headers,
   and resolves the active C source files (`cfiles`) to compile based on the active
   options.

### Implicit `autoconf.h` Inclusion

Upstream BusyBox C sources rely on `-include autoconf.h` to access configuration macros.
To ensure compatibility with Zig's module caching without polluting compiler working directories,
`build.zig` synthesizes wrapper C files:

```c
#include "autoconf.h"
#include "<path/to/actual/c/file/inside/busybox/repo.c>"
```

This allows `#include "autoconf.h"` to resolve across all compilation units using `-I` include paths provided by Zig `LazyPath`s.

### Regenerating Sources and `KConfig.zon`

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

### CI Pre-Built Artifacts

Continuous integration automatically runs tests, checks formatting,
and produces `ReleaseSmall` binaries for the following targets, uploaded as workflow artifacts:
- `busybox-x86_64-linux-musl`
- `busybox-x86-linux-musl`
- `busybox-aarch64-linux-musl`
- `busybox-x86_64-windows-gnu`

---

## Testing and Formatting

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
