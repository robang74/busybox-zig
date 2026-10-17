//! Build configuration for Busybox.
//!
//! Replaces Busybox's legacy Kbuild / Makefile infrastructure with native Zig build steps.
//!
//! Features:
//! - Iterative runtime generation of `autoconf_inner.h` using `make_autoconf_h` to eliminate
//!   compile-time branch quota exhaustion (`@setEvalBranchQuota`).
//! - Source file resolution powered by `KConfig.cfiles`, automatically tracking C/assembly
//!   sources based on active KConfig configurations.
//! - Default-empty initialization support: `KConfig` can be initialized to `.{}` and
//!   regenerated using `zig build update-src`.

const std = @import("std");
const Build = std.Build;
const LazyPath = Build.LazyPath;
const BBConfig = @import("src/BBConfig.zig");
const KConfig = BBConfig.KConfig;
const BB_VERSION = "1.38.0";

pub const KConfigInstance = struct {
    dependencyname: []const u8,
    path: []const u8,
    instance: KConfig,
    fn get(target: Build.ResolvedTarget) @This() {
        return switch (target.result.os.tag) {
            .windows => .{
                .dependencyname = "busybox-w32",
                .path = "src/generated/windows",
                .instance = @import("src/generated/windows/KConfig.zon"),
            },
            else => .{
                .dependencyname = "busybox",
                .path = "src/generated/unix",
                .instance = @import("src/generated/unix/KConfig.zon"),
            },
        };
    }

    fn dep(self: @This(), b: *Build) ?*Build.Dependency {
        return b.lazyDependency(self.dependencyname, .{});
    }
};

pub fn build(b: *Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const fmtcheck = b.option(bool, "fmtcheck", "error on non conforming formatting") orelse false;

    const config_instance = KConfigInstance.get(target);
    const config = config_instance.instance;
    const config_include = b.path(b.fmt("{s}/include", .{config_instance.path}));

    const busybox_dep = config_instance.dep(b) orelse {
        return;
    };
    const bb_include = busybox_dep.path("include");
    b.addNamedLazyPath("bb_include", bb_include);

    const bbbuilder_mod = b.createModule(.{
        .root_source_file = b.path("src/bbbuilder.zig"),
        .target = b.graph.host,
        .link_libc = true,
    });
    bbbuilder_mod.addIncludePath(bb_include);
    bbbuilder_mod.addIncludePath(busybox_dep.path("archival"));
    bbbuilder_mod.addIncludePath(busybox_dep.path(""));
    bbbuilder_mod.addCSourceFile(.{
        .file = b.path("src/bzlib_compress.c"),
        .flags = &.{"-fno-sanitize=undefined"},
    });

    const bbbuilder = b.addExecutable(.{
        .name = "bbbuilder",
        .root_module = bbbuilder_mod,
    });

    addUpdateSrc(b, bbbuilder, config_instance.path, busybox_dep);

    const bbbuilder_run = b.addRunArtifact(bbbuilder);
    bbbuilder_run.addPassthruArgs();
    b.step("builder", "run the buildtool with PassthruArgs").dependOn(&bbbuilder_run.step);

    const headers = b.step("headers", "install generated headers");
    b.getInstallStep().dependOn(headers);

    // Resolve active configuration map with sane defaults based on selected target and options
    const config_result = try BBConfig.addOptions(b, config, target);
    const config_text = try config_result.toZon(b.allocator);
    const config_wf = b.addWriteFiles();
    const config_file = config_wf.add("Config.zon", config_text);

    // Generate autoconf_inner.h iteratively at runtime to avoid heavy comptime loops
    const make_autoconf_run = b.addRunArtifact(bbbuilder);
    make_autoconf_run.addArg("make-autoconf-h");
    make_autoconf_run.addPrefixedFileArg("--config=", config_file);
    const autoconf_h = make_autoconf_run.addPrefixedOutputFileArg(
        "--output=",
        "autoconf.h",
    );
    headers.dependOn(&b.addInstallHeaderFile(autoconf_h, "autoconf.h").step);

    const h_wf = b.addWriteFiles();
    _ = h_wf.addCopyFile(autoconf_h, "include/autoconf.h");
    _ = h_wf.add("include/BB_VER.h", b.fmt(
        \\#ifndef BB_VER_H
        \\#define BB_VER_H 1
        \\#define BB_VER "{s}"
        \\#endif
        \\
    , .{BB_VERSION}));

    b.addNamedLazyPath("libbb_h", h_wf.add("wrap_libbb/wrap_libbb.h",
        \\#include "autoconf.h" 
        \\#include "libbb.h"
        \\
    ));

    const common_bufsiz_h = h_wf.add("include/common_bufsiz.h",
        \\enum { COMMON_BUFSIZE = 1024 };
        \\extern char bb_common_bufsiz1[];
        \\#define setup_common_bufsiz() ((void)0)
        \\
    );
    const h_include = h_wf.getDirectory().path(b, "include");
    b.addNamedLazyPath("include", h_include);

    headers.dependOn(&b.addInstallHeaderFile(common_bufsiz_h, "common_bufsiz.h").step);
    headers.dependOn(&b.addInstallDirectory(.{
        .source_dir = config_include,
        .install_dir = .header,
        .install_subdir = "",
    }).step);

    // Generate embedded_scripts.h at runtime on host using make-embedded-scripts-h subcommand
    const make_embedded_scripts_run = b.addRunArtifact(bbbuilder);
    make_embedded_scripts_run.addArg("make-embedded-scripts-h");
    const embedded_scripts_h = make_embedded_scripts_run.addPrefixedOutputFileArg(
        "--output=",
        "embedded_scripts.h",
    );
    make_embedded_scripts_run.addPrefixedFileArg("--config=", config_file);
    make_embedded_scripts_run.addPrefixedFileArg(
        "--applets-h=",
        config_include.path(b, "applets.h"),
    );
    make_embedded_scripts_run.addDirectoryArg2(
        busybox_dep.path("applets_sh"),
        .{ .prefix = "--applets-sh=" },
    );

    headers.dependOn(&b.addInstallHeaderFile(embedded_scripts_h, "embedded_scripts.h").step);

    const apptables = b.addExecutable(.{
        .name = "applet_tables",
        .root_module = b.createModule(.{
            .target = b.graph.host,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    apptables.root_module.addCSourceFile(.{
        .file = busybox_dep.path("applets/applet_tables.c"),
    });

    apptables.root_module.addIncludePath(config_include);
    apptables.root_module.addIncludePath(h_include);
    const apptables_run = b.addRunArtifact(apptables);
    const applet_tables = apptables_run.addOutputFileArg("applet_tables/include/applet_tables.h");
    const num_applets = apptables_run.addOutputFileArg("num_applets/include/NUM_APPLETS.h");

    headers.dependOn(&b.addInstallHeaderFile(
        applet_tables,
        "applet_tables.h",
    ).step);

    headers.dependOn(&b.addInstallHeaderFile(
        num_applets,
        "NUM_APPLETS.h",
    ).step);

    headers.dependOn(&b.addInstallHeaderFile(
        config_file,
        "Config.zon",
    ).step);

    const make_applets_zon_run = b.addRunArtifact(bbbuilder);
    make_applets_zon_run.addArg("make-applets-zon");
    make_applets_zon_run.addPrefixedFileArg("--input=", applet_tables);
    const applets_list = make_applets_zon_run.addPrefixedOutputFileArg("--output=", "applets.zon");
    b.addNamedLazyPath("applets", applets_list);

    // Compile upstream applets/usage.c to emit sorted raw usage strings
    const usage_exe = b.addExecutable(.{
        .name = "usage",
        .root_module = b.createModule(.{
            .target = b.graph.host,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    usage_exe.root_module.addCSourceFile(.{
        .file = busybox_dep.path("applets/usage.c"),
    });
    usage_exe.root_module.addIncludePath(config_include);
    usage_exe.root_module.addIncludePath(h_include);
    const usage_run = b.addRunArtifact(usage_exe);
    const unpacked_usage = usage_run.captureStdOut(.{});

    // Generate usage_compressed.h at runtime on host using make-usage-compressed subcommand
    const make_usage_compressed_run = b.addRunArtifact(bbbuilder);
    make_usage_compressed_run.addArg("make-usage-compressed");
    make_usage_compressed_run.addPrefixedFileArg("--input=", unpacked_usage);
    const usage_compressed_h = make_usage_compressed_run.addPrefixedOutputFileArg("--output=", "usage_compressed.h");

    headers.dependOn(&b.addInstallHeaderFile(
        usage_compressed_h,
        "usage_compressed.h",
    ).step);

    var libbb_flags: std.ArrayList([]const u8) = .empty;
    try libbb_flags.appendSlice(b.allocator, flags);
    try libbb_flags.append(b.allocator, b.fmt("-DBB_VER=\"{s}\"", .{BB_VERSION}));

    const feature_compress_usage = if (config_result.get("FEATURE_COMPRESS_USAGE")) |v| v.BOOL else false;
    const build_libbusybox = if (config_result.get("BUILD_LIBBUSYBOX")) |v| v.BOOL else false;
    const feature_libbusybox_static = if (config_result.get("FEATURE_LIBBUSYBOX_STATIC")) |v| v.BOOL else false;
    const feature_shared_busybox = if (config_result.get("FEATURE_SHARED_BUSYBOX")) |v| v.BOOL else false;

    if (feature_compress_usage) {
        // compressed usage lookups contain undefined behaviour - need to disable ubsan
        try libbb_flags.append(b.allocator, "-fno-sanitize=undefined");
    }

    if (target.result.os.tag != .windows) {
        if (optimize == .debug)
            try libbb_flags.appendSlice(b.allocator, debug_flags);
    }

    const libbbmod = b.addModule("libbb", .{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    const busybox = b.addModule("busybox", .{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    if (target.result.os.tag == .windows) {
        libbbmod.addIncludePath(busybox_dep.path("win32"));
        busybox.addIncludePath(busybox_dep.path("win32"));
        b.addNamedLazyPath("bb_w32_include", busybox_dep.path("win32"));
        libbbmod.linkSystemLibrary("ws2_32", .{});
        for (win32_sources) |cfile| {
            const wrap_content = b.fmt(
                \\#include "autoconf.h"
                \\#include "win32/{s}"
                \\
            , .{cfile});
            const wrap_file = h_wf.add(b.fmt("wrap/win32/{s}", .{cfile}), wrap_content);
            libbbmod.addCSourceFile(.{
                .file = wrap_file,
                .flags = libbb_flags.items,
            });
        }
    }

    const include_paths: []const LazyPath = &.{
        config_include,
        h_include,
        num_applets.dirname(),
        applet_tables.dirname(),
        usage_compressed_h.dirname(),
        embedded_scripts_h.dirname(),
        busybox_dep.path(""),
        bb_include,
        busybox_dep.path("libbb"),
        busybox_dep.path("libbb/yescrypt"),
    };

    for (include_paths) |include| {
        libbbmod.addIncludePath(include);
        busybox.addIncludePath(include);
    }

    for (config.cfiles) |cfile| {
        if (cfile.isEnabled(config_result)) {
            const wrap_content = b.fmt(
                \\#include "autoconf.h"
                \\#include "{s}"
                \\
            , .{cfile.name});
            const wrap_file = h_wf.add(b.fmt("wrap/{s}", .{cfile.name}), wrap_content);
            if (std.mem.eql(u8, cfile.name, "applets/applets.c")) {
                busybox.addCSourceFile(.{
                    .file = wrap_file,
                    .flags = libbb_flags.items,
                });
            } else {
                libbbmod.addCSourceFile(.{
                    .file = wrap_file,
                    .flags = libbb_flags.items,
                });
            }
        }
    }

    const libbb = b.addLibrary(.{
        .name = if (build_libbusybox) "busybox" else "bb",
        .root_module = libbbmod,
        .linkage = if (build_libbusybox and (!feature_libbusybox_static)) .dynamic else .static,
    });
    b.installArtifact(libbb);
    busybox.linkLibrary(libbb);

    const bb_exe = if (!build_libbusybox or feature_shared_busybox) exe: {
        const bb_exe = b.addExecutable(.{
            .name = "busybox",
            .root_module = busybox,
        });
        b.installArtifact(bb_exe);
        break :exe bb_exe;
    } else null;

    const fmt = b.addFmt(.{
        .paths = b.pathList(&.{
            "build.zig",
            "build.zig.zon",
            "src",
            "example",
        }),
        .check = fmtcheck,
    });
    b.step("fmt", "Format source files").dependOn(&fmt.step);

    const test_step = b.step("unittest", "Run unit tests in all Zig sources");
    const test_and_suite_step = b.step("test", "Run unit tests and BusyBox testsuite");
    test_and_suite_step.dependOn(test_step);

    const bbbuilder_tests = b.addTest(.{
        .name = "test-bbbuilder",
        .root_module = bbbuilder_mod,
    });
    test_step.dependOn(&b.addRunArtifact(bbbuilder_tests).step);

    if (bb_exe) |exe| {
        const testsuite_run = b.addRunArtifact(bbbuilder);
        testsuite_run.addArg("testsuite-runner");
        const testsuite_tmp = b.addWriteFiles();
        testsuite_tmp.mode = .tmp;
        testsuite_run.addPrefixedFileArg("--tmpdir=", testsuite_tmp.getDirectory());
        testsuite_run.addPrefixedFileArg("--busybox=", exe.getEmittedBin());
        if (build_libbusybox) {
            testsuite_run.addPrefixedFileArg("--lib=", libbb.getEmittedBin());
        }
        testsuite_run.addPrefixedDirectoryArg("--testsuite=", busybox_dep.path("testsuite"));
        testsuite_run.addPrefixedFileArg("--autoconf=", autoconf_h);
        testsuite_run.addPassthruArgs();

        const testsuite_step = b.step("testsuite", "Run the BusyBox testsuite");
        testsuite_step.dependOn(&testsuite_run.step);

        test_and_suite_step.dependOn(&testsuite_run.step);
    }
}

fn addUpdateSrc(
    b: *std.Build,
    bbbuilder: *std.Build.Step.Compile,
    path: []const u8,
    busybox_dep: *Build.Dependency,
) void {
    const update_src = b.step("update-src", "update generated sources from dependency");
    const update_src_step = b.addUpdateSourceFiles();
    update_src.dependOn(&update_src_step.step);

    // Scanner / code generator step for applets, configs, and Kbuild definitions
    const gen_build_files = b.addRunArtifact(bbbuilder);
    gen_build_files.addArg("gen-build-files");
    const applet_h_insert = gen_build_files.addPrefixedOutputFileArg("--output-applets-h=", "applet_insert.h");
    const usage_h_insert = gen_build_files.addPrefixedOutputFileArg("--output-usage-h=", "usage_insert.h");
    const kconfig_zon = gen_build_files.addPrefixedOutputFileArg("--output-kconfig-zon=", "KConfig.zon");

    gen_build_files.addPrefixedDirectoryArg("--base-dir=", busybox_dep.path(""));
    inline for (&busybox_kbuild_dirs) |bbpath| {
        gen_build_files.addPrefixedDirectoryArg("--input-dir=", busybox_dep.path(bbpath));
    }

    update_src_step.addCopyFileToSource(kconfig_zon, b.fmt("{s}/{s}", .{ path, "KConfig.zon" }));

    const applets_h = TemplateFileContents.run(
        b,
        bbbuilder,
        busybox_dep.path("include/applets.src.h"),
        "applets.h",
        .{
            .INSERT = applet_h_insert,
        },
    );
    update_src_step.addCopyFileToSource(applets_h, b.fmt("{s}/include/{s}", .{ path, "applets.h" }));

    const usage_h = TemplateFileContents.run(
        b,
        bbbuilder,
        busybox_dep.path("include/usage.src.h"),
        "usage.h",
        .{
            .INSERT = usage_h_insert,
        },
    );
    update_src_step.addCopyFileToSource(usage_h, b.fmt("{s}/include/{s}", .{ path, "usage.h" }));
}

const busybox_kbuild_dirs = .{
    "applets",
    "archival",
    "archival/libarchive",
    "console-tools",
    "coreutils",
    "coreutils/libcoreutils",
    "debianutils",
    "e2fsprogs",
    "editors",
    "findutils",
    "init",
    "klibc-utils",
    "libbb",
    "libbb/yescrypt",
    "libpwdgrp",
    "loginutils",
    "mailutils",
    "miscutils",
    "modutils",
    "networking",
    "networking/libiproute",
    "networking/udhcp",
    "printutils",
    "procps",
    "runit",
    "selinux",
    "shell",
    "sysklogd",
    "util-linux",
    "util-linux/volume_id",
};

const flags: []const []const u8 = &.{
    "-D_GNU_SOURCE",
    "-DNDEBUG",
    "-D_LARGEFILE_SOURCE",
    "-D_LARGEFILE64_SOURCE",
    "-D_FILE_OFFSET_BITS=64",
    "-D_TIME_BITS=64",
    "-DENABLE_LONG_OPTS=1",
    "-funsigned-char",
    "-DFAST_FUNC=",
    "-fomit-frame-pointer",
};

const debug_flags: []const []const u8 = &.{
    "-Wall",
    "-Wextra",
    "-Werror",
    "-Wno-address-of-packed-member",
    "-Wno-default-const-init-field-unsafe",
    "-Wno-default-const-init-var-unsafe",
    "-Wno-format",
    "-Wno-gnu-statement-expression",
    "-Wno-incompatible-pointer-types",
    "-Wno-initializer-overrides",
    "-Wno-int-conversion",
    "-Wno-int-in-bool-context",
    "-Wno-misleading-indentation",
    "-Wno-missing-field-initializers",
    "-Wno-pedantic",
    "-Wno-sign-compare",
    "-Wno-string-plus-int",
    "-Wno-tautological-constant-compare",
    "-Wno-uninitialized",
    "-Wno-unknown-attributes",
    "-Wno-unterminated-string-initialization",
    "-Wno-unused-but-set-variable",
    "-Wno-unused-function",
};

const win32_sources: []const []const u8 = &.{
    "actype.c",
    "dirent.c",
    "dirname.c",
    "env.c",
    "flock.c",
    "fnmatch.c",
    "fnmatch2.c",
    "fsync.c",
    "glob.c",
    "inet_pton.c",
    "ioctl.c",
    "mingw.c",
    "mntent.c",
    "net.c",
    "poll.c",
    "popen.c",
    "process.c",
    "regex.c",
    "resources/dummy.c",
    "select.c",
    "statfs.c",
    "strndup.c",
    "strptime.c",
    "strverscmp.c",
    "system.c",
    "termios.c",
    "timegm.c",
    "uname.c",
    "winansi.c",
};

pub const TemplateFileContents = struct {
    /// Replaces keys in a file, accepts known values and lazypaths to files as arguments.
    pub fn run(b: *Build, bbbuilder: *Build.Step.Compile, src: LazyPath, basename: []const u8, args: anytype) LazyPath {
        const run_exe = b.addRunArtifact(bbbuilder);
        run_exe.addArg("template-file-contents");
        run_exe.addPrefixedFileArg("--template=", src);
        const out = run_exe.addPrefixedOutputFileArg("--output=", basename);
        inline for (comptime std.meta.fieldNames(@TypeOf(args))) |field| {
            const value = @field(args, field);
            addArg(b, run_exe, field, value);
        }
        return out;
    }

    fn addArg(b: *Build, run_exe: *Build.Step.Run, field: []const u8, value: anytype) void {
        const V = @TypeOf(value);
        const Vinfo = @typeInfo(V);
        if (Vinfo == .optional) {
            if (value) |v| {
                addArg(b, run_exe, field, v);
            } else {
                run_exe.addArg(b.fmt("--bytes={s}=", .{field}));
            }
        } else if (V == LazyPath) {
            run_exe.addPrefixedFileArg(b.fmt("--file={s}=", .{field}), value);
        } else if (Vinfo == .pointer and
            (@typeInfo(Vinfo.pointer.child) == .array or Vinfo.pointer.size == .slice))
        {
            run_exe.addArg(b.fmt("--bytes={s}={s}", .{ field, value }));
        } else if (comptime std.mem.containsAtLeast(std.meta.Tag(std.lang.Type), &.{
            .int,
            .float,
            .comptime_int,
            .comptime_float,
        }, 1, &.{Vinfo})) {
            run_exe.addArg(b.fmt("--bytes={s}={d}", .{ field, value }));
        } else {
            std.log.err("field: {s} {any}", .{ @typeName(V), value });
            @panic("UNKNOWN FIELD");
        }
    }
};
