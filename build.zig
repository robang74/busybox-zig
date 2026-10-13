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
const KConfig = @import("src/KConfig.zig");
const Translator = @import("translate_c").Translator;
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

    const translate_c_dep = b.dependency("translate_c", .{});

    addUpdateSrc(b, optimize, config_instance.path, busybox_dep);

    const headers = b.step("headers", "install generated headers");
    b.getInstallStep().dependOn(headers);

    // Resolve active configuration map with sane defaults based on selected target and options
    const config_result = try config.addOptions(b, target);
    const config_text = try config_result.toZon(b.allocator);
    const config_wf = b.addWriteFiles();
    const config_file = config_wf.add("Config.zon", config_text);

    // Generate autoconf_inner.h iteratively at runtime to avoid heavy comptime loops
    const make_autoconf_h = b.addExecutable(.{
        .name = "make_autoconf_h",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/make_autoconf_h.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    const make_autoconf_run = b.addRunArtifact(make_autoconf_h);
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

    const common_bufsiz_h = h_wf.add("include/common_bufsiz.h",
        \\enum { COMMON_BUFSIZE = 1024 };
        \\extern char bb_common_bufsiz1[];
        \\#define setup_common_bufsiz() ((void)0)
        \\
    );
    const h_include = h_wf.getDirectory().path(b, "include");

    headers.dependOn(&b.addInstallHeaderFile(common_bufsiz_h, "common_bufsiz.h").step);
    headers.dependOn(&b.addInstallDirectory(.{
        .source_dir = config_include,
        .install_dir = .header,
        .install_subdir = "",
    }).step);

    // Generate embedded_scripts.h at runtime on host using make_embedded_scripts_h.zig
    const make_embedded_scripts_mod = b.createModule(.{
        .root_source_file = b.path("src/make_embedded_scripts_h.zig"),
        .target = b.graph.host,
        .optimize = optimize,
        .link_libc = true,
    });
    make_embedded_scripts_mod.addIncludePath(busybox_dep.path("include"));
    make_embedded_scripts_mod.addIncludePath(busybox_dep.path("archival"));
    make_embedded_scripts_mod.addIncludePath(busybox_dep.path(""));
    make_embedded_scripts_mod.addCSourceFile(.{
        .file = b.path("src/bzlib_compress.c"),
        .flags = &.{"-fno-sanitize=undefined"},
    });

    const make_embedded_scripts_exe = b.addExecutable(.{
        .name = "make_embedded_scripts_h",
        .root_module = make_embedded_scripts_mod,
    });
    const make_embedded_scripts_run = b.addRunArtifact(make_embedded_scripts_exe);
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

    // Translate usage_data.h using translate-c dependency
    const usage_data_c = Translator.init(translate_c_dep, .{
        .name = "usage_data",
        .c_source_file = b.path("src/usage_data.h"),
        .target = b.graph.host,
        .optimize = optimize,
        .pub_static = true,
        .func_bodies = true,
    });

    usage_data_c.addIncludePath(config_include);
    usage_data_c.addIncludePath(h_include);
    usage_data_c.addIncludePath(busybox_dep.path("include"));
    usage_data_c.addIncludePath(busybox_dep.path("archival"));
    const usage_data_mod = usage_data_c.mod;

    // Generate usage_compressed.h at runtime on host using make_usage_compressed.zig
    const make_usage_compressed_mod = b.createModule(.{
        .root_source_file = b.path("src/make_usage_compressed.zig"),
        .target = b.graph.host,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{
            .name = "usage_data",
            .module = usage_data_mod,
        }},
    });
    const libbz2 = b.createModule()
    make_usage_compressed_mod.addIncludePath(busybox_dep.path("include"));
    make_usage_compressed_mod.addIncludePath(busybox_dep.path("archival"));
    make_usage_compressed_mod.addIncludePath(busybox_dep.path(""));
    make_usage_compressed_mod.addCSourceFile(.{
        .file = b.path("src/bzlib_compress.c"),
        .flags = &.{"-fno-sanitize=undefined"},
    });

    const make_usage_compressed_exe = b.addExecutable(.{
        .name = "make_usage_compressed",
        .root_module = make_usage_compressed_mod,
    });

    const make_usage_compressed_run = b.addRunArtifact(make_usage_compressed_exe);
    const usage_compressed_h = make_usage_compressed_run.addPrefixedOutputFileArg("--output=", "usage_compressed.h");

    headers.dependOn(&b.addInstallHeaderFile(
        usage_compressed_h,
        "usage_compressed.h",
    ).step);

    const libbbmod = b.addModule("libbb", .{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    libbbmod.addIncludePath(config_include);
    libbbmod.addIncludePath(h_include);
    libbbmod.addIncludePath(num_applets.dirname());
    libbbmod.addIncludePath(applet_tables.dirname());
    libbbmod.addIncludePath(usage_compressed_h.dirname());
    libbbmod.addIncludePath(embedded_scripts_h.dirname());
    libbbmod.addIncludePath(busybox_dep.path(""));
    libbbmod.addIncludePath(busybox_dep.path("include"));
    libbbmod.addIncludePath(busybox_dep.path("libbb"));
    libbbmod.addIncludePath(busybox_dep.path("libbb/yescrypt"));

    const busybox = b.addModule("busybox", .{
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "busybox",
        .root_module = busybox,
    });
    b.installArtifact(exe);

    busybox.addIncludePath(config_include);
    busybox.addIncludePath(h_include);
    busybox.addIncludePath(num_applets.dirname());
    busybox.addIncludePath(applet_tables.dirname());
    busybox.addIncludePath(usage_compressed_h.dirname());
    busybox.addIncludePath(embedded_scripts_h.dirname());
    busybox.addIncludePath(busybox_dep.path(""));
    busybox.addIncludePath(busybox_dep.path("include"));
    busybox.addIncludePath(busybox_dep.path("libbb"));
    busybox.addIncludePath(busybox_dep.path("libbb/yescrypt"));

    var libbb_flags: std.ArrayList([]const u8) = .empty;
    try libbb_flags.appendSlice(b.allocator, flags);
    try libbb_flags.append(b.allocator, b.fmt("-DBB_VER=\"{s}\"", .{BB_VERSION}));
    if (config_result.get("FEATURE_COMPRESS_USAGE")) |cfg| {
        if (cfg == .BOOL and cfg.BOOL == true) {
            try libbb_flags.append(b.allocator, "-fno-sanitize=undefined");
        }
    }
    if (target.result.os.tag != .windows) {
        if (optimize == .debug)
            try libbb_flags.appendSlice(b.allocator, debug_flags);
    }

    const ifplugd_val: u1 = if (config_result.get("IFPLUGD")) |v| (if (v.BOOL) 1 else 0) else 0;
    const mdev_val: u1 = if (config_result.get("FEATURE_MDEV_DAEMON")) |v| (if (v.BOOL) 1 else 0) else 0;
    const uevent_val: u1 = if (config_result.get("UEVENT")) |v| (if (v.BOOL) 1 else 0) else 0;
    try libbb_flags.append(b.allocator, b.fmt("-DENABLE_IFPLUGD={d}", .{ifplugd_val}));
    try libbb_flags.append(b.allocator, b.fmt("-DENABLE_FEATURE_MDEV_DAEMON={d}", .{mdev_val}));
    try libbb_flags.append(b.allocator, b.fmt("-DENABLE_UEVENT={d}", .{uevent_val}));

    if (target.result.os.tag == .windows) {
        libbbmod.addIncludePath(busybox_dep.path("win32"));
        busybox.addIncludePath(busybox_dep.path("win32"));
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

    for (config.cfiles) |cfile| {
        if (cfile.isEnabled(config_result)) {
            const wrap_content = b.fmt(
                \\#include "autoconf.h"
                \\#include "{s}"
                \\
            , .{cfile.name});
            const wrap_file = h_wf.add(b.fmt("wrap/{s}", .{cfile.name}), wrap_content);
            if (std.mem.startsWith(u8, cfile.name, "libbb/")) {
                libbbmod.addCSourceFile(.{
                    .file = wrap_file,
                    .flags = libbb_flags.items,
                });
            } else {
                busybox.addCSourceFile(.{
                    .file = wrap_file,
                    .flags = libbb_flags.items,
                });
            }
        }
    }

    const libbb = b.addLibrary(.{
        .name = "bb",
        .root_module = libbbmod,
        .linkage = .static,
    });
    b.installArtifact(libbb);
    busybox.linkLibrary(libbb);

    const fmt = b.addFmt(.{
        .paths = b.pathList(&.{
            "build.zig",
            "build.zig.zon",
            "src",
        }),
        .check = fmtcheck,
    });
    b.step("fmt", "Format source files").dependOn(&fmt.step);

    const test_step = b.step("test", "Run unit tests in all Zig sources");

    const kconfig_tests = b.addTest(.{
        .name = "test-kconfig",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/KConfig.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(kconfig_tests).step);

    const template_tests = b.addTest(.{
        .name = "test-template_file_contents",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/template_file_contents.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(template_tests).step);

    const autoconf_tests = b.addTest(.{
        .name = "test-make_autoconf_h",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/make_autoconf_h.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(autoconf_tests).step);

    const gen_build_files_tests = b.addTest(.{
        .name = "test-gen_build_files",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/gen_build_files.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(gen_build_files_tests).step);

    const make_usage_compressed_tests = b.addTest(.{
        .name = "test-make_usage_compressed",
        .root_module = make_usage_compressed_mod,
    });
    test_step.dependOn(&b.addRunArtifact(make_usage_compressed_tests).step);

    const make_embedded_scripts_tests = b.addTest(.{
        .name = "test-make_embedded_scripts_h",
        .root_module = make_embedded_scripts_mod,
    });
    test_step.dependOn(&b.addRunArtifact(make_embedded_scripts_tests).step);

    const testsuite_runner_exe = b.addExecutable(.{
        .name = "testsuite_runner",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/testsuite_runner.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });

    const testsuite_run = b.addRunArtifact(testsuite_runner_exe);
    const testsuite_tmp = b.addWriteFiles();
    testsuite_tmp.mode = .tmp;
    testsuite_run.addPrefixedFileArg("--tmpdir=", testsuite_tmp.getDirectory());
    testsuite_run.addPrefixedFileArg("--busybox=", exe.getEmittedBin());
    testsuite_run.addPrefixedDirectoryArg("--testsuite=", busybox_dep.path("testsuite"));
    testsuite_run.addPrefixedFileArg("--autoconf=", autoconf_h);
    testsuite_run.addPassthruArgs();

    const testsuite_step = b.step("testsuite", "Run the BusyBox testsuite");
    testsuite_step.dependOn(&testsuite_run.step);

    const testsuite_runner_tests = b.addTest(.{
        .name = "test-testsuite_runner",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/testsuite_runner.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(testsuite_runner_tests).step);

    if (target.result.cpu.arch == b.graph.host.result.cpu.arch and target.result.os.tag == b.graph.host.result.os.tag) {
        test_step.dependOn(&testsuite_run.step);
    }
}

fn addUpdateSrc(
    b: *std.Build,
    optimize: std.lang.OptimizeMode,
    path: []const u8,
    busybox_dep: *std.Build.Dependency,
) void {
    const update_src = b.step("update-src", "update generated sources from dependency");
    const update_src_step = b.addUpdateSourceFiles();
    update_src.dependOn(&update_src_step.step);

    // Scanner / code generator step for applets, configs, and Kbuild definitions
    const gen_build_files_exe = b.addExecutable(.{
        .name = "gen_build_files",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/gen_build_files.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    const gen_build_files = b.addRunArtifact(gen_build_files_exe);
    const applet_h_insert = gen_build_files.addPrefixedOutputFileArg("--output-applets-h=", "applet_insert.h");
    const usage_h_insert = gen_build_files.addPrefixedOutputFileArg("--output-usage-h=", "usage_insert.h");
    // const kconfig_in = gen_build_files.addPrefixedOutputFileArg("--output-config-in=", "Config.in");
    const kconfig_zon = gen_build_files.addPrefixedOutputFileArg("--output-kconfig-zon=", "KConfig.zon");

    gen_build_files.addPrefixedDirectoryArg("--base-dir=", busybox_dep.path(""));
    inline for (&.{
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
    }) |bbpath| {
        gen_build_files.addPrefixedDirectoryArg("--input-dir=", busybox_dep.path(bbpath));
    }

    update_src_step.addCopyFileToSource(kconfig_zon, b.fmt("{s}/{s}", .{ path, "KConfig.zon" }));

    const applets_h = TemplateFileContents.run(
        b,
        busybox_dep.path("include/applets.src.h"),
        "applets.h",
        .{
            .INSERT = applet_h_insert,
        },
    );
    update_src_step.addCopyFileToSource(applets_h, b.fmt("{s}/include/{s}", .{ path, "applets.h" }));

    const usage_h = TemplateFileContents.run(
        b,
        busybox_dep.path("include/usage.src.h"),
        "usage.h",
        .{
            .INSERT = usage_h_insert,
        },
    );
    update_src_step.addCopyFileToSource(usage_h, b.fmt("{s}/include/{s}", .{ path, "usage.h" }));
}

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
    pub fn run(b: *Build, src: LazyPath, basename: []const u8, args: anytype) LazyPath {
        const exe = b.addExecutable(.{
            .name = "template_file_contents",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/template_file_contents.zig"),
                .target = b.graph.host,
            }),
        });
        const run_exe = b.addRunArtifact(exe);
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
