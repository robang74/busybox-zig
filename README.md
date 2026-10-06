# BusyBox built with Zig Build

A native Zig build system for [BusyBox](https://busybox.net/), completely replacing upstream's GNU Make and Kbuild infrastructure with native `build.zig` steps in Zig 0.17.

## Key Features

- **No Kbuild / Make Dependency**: Compiles directly from upstream sources using Zig's C toolchain.
- **Topologically Sorted `KConfig.zon`**: Stores the full Kconfig option catalog (options, menus, comments, conditional source files) sorted canonically using Kahn's topological sorting algorithm (dependencies placed before dependants).
- **Default-Empty Initialization**: The type backing `src/KConfig.zon` (`KConfig`) supports default-empty initialization (`.{}`), allowing the configuration database to be removed, cleared, and regenerated cleanly from upstream sources.
- **Fast Runtime Header Generation**: Replaces compile-time `ConfigHeader` (which exhausts `@setEvalBranchQuota`) with iterative runtime header generation via `make_autoconf_h`.
- **Target-Aware Configuration**: Directly generates configuration options from `b.options` with sane target-aware defaults (e.g., automatically disabling NOMMU-incompatible features on MMU Linux).
- **Dynamic Source Tracking (`cfiles`)**: Accurately tracks C and assembly source dependencies parsed from `Kbuild.src` and `//kbuild:` comments, including multiline continuations and conditional compilation gates (`ifeq` / `ifneq`).
- **Keyword Command-Line Parsers**: Internal tools (`make_autoconf_h`, `gen_build_files`, and `template_file_contents`) use explicit keyword arguments (e.g., `--output=<path>`, `--template=<path>`, `--config=<path>`, `--base-dir=<path>`) rather than relying on brittle positional arguments.

---

## Building

### Prerequisites

- Zig `0.17.0` (managed via [anyzig](https://github.com/mitchellh/anyzig) or installed locally).

### Compile BusyBox

Build the static `bb` library and the `busybox` multicall binary:

```bash
zig build
```

The resulting binary is placed in `zig-out/bin/busybox`.

Test the build:

```bash
./zig-out/bin/busybox --help
./zig-out/bin/busybox echo "Hello from Zig BusyBox!"
```

### Cross-Compilation

To cross-compile for any supported architecture, specify the `-Dtarget` flag:

```bash
zig build -Dtarget=aarch64-linux-musl
```

### Supported Targets

All targets listed below are tested and verified to compile cleanly with the native Zig build system:

| Architecture            | Target Triple              | Libc  | Linkage | Status   |
| :---------------------- | :------------------------- | :---- | :------ | :------- |
| **x86_64**              | `x86_64-linux-musl`        | musl  | Static  | Verified |
| **x86_64**              | `x86_64-linux-gnu`         | glibc | Dynamic | Verified |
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


### Install Generated Headers

Generate and install C headers (`autoconf_inner.h`, `applet_tables.h`, `NUM_APPLETS.h`, etc.):

```bash
zig build headers
```

---

## Regenerating `src/KConfig.zon` and Sources

The configuration database (`src/KConfig.zon`) is automatically derived from the upstream BusyBox repository.

Because `KConfig` defaults all fields to empty slices, `src/KConfig.zon` can be initialized to an empty struct (`.{}`) without causing compile errors in `build.zig`.

### Regeneration Workflow

1. **optionally reset `src/KConfig.zon` to empty**:

   ```bash
   printf ".{}\n" > src/KConfig.zon
   ```

2. **Run `update-src`**:

   ```bash
   zig build update-src
   ```

   This runs `gen_build_files` to parse upstream `Config.in`, `Kbuild.src`, and applet source files, and writes:
   - `src/KConfig.zon`: Topologically sorted options, menus, comments, and `cfiles`
   - `include/applets.h`: Injected applet metadata table
   - `include/autoconf_if.h`: Fallback macro guards

3. **Rebuild**:

   ```bash
   zig build
   ```

---

## Testing and Formatting

Run the unit test suite across all Zig sources (`KConfig.zig`, `template_file_contents.zig`, `make_autoconf_h.zig`, `gen_build_files.zig`, and `make_usage_compressed.zig`):

```bash
zig build test
```

Format the repository:

```bash
zig build fmt
```
