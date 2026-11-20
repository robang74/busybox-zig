const std = @import("std");
const oci = @import("oci");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const libbusybox_dep = b.dependency("busybox", .{
        .target = target,
        .optimize = optimize,
        .BUILD_LIBBUSYBOX = true,
        .FEATURE_LIBBUSYBOX_STATIC = true,
        .FEATURE_SHARED_BUSYBOX = false,
        .CPIO = false,
        .FEATURE_INIT_QUIET = false,
    });

    const translate_c = b.dependency("translate_c", .{});
    const t: Translator = .init(translate_c, .{
        .c_source_file = libbusybox_dep.namedLazyPath("libbb_h"),
        .target = target,
        .optimize = optimize,
    });
    const libbb = libbusybox_dep.artifact("busybox");
    t.mod.linkLibrary(libbb);
    t.addIncludePath(libbusybox_dep.namedLazyPath("include"));
    t.addIncludePath(libbusybox_dep.namedLazyPath("bb_include"));
    // TODO: windows
    // t.addIncludePath(libbusybox_dep.namedLazyPath("bb_w32_include"));

    const exe = b.addExecutable(.{
        .name = "example",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{
                    .name = "libbb",
                    .module = t.mod,
                },
            },
        }),
    });

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const run_step = b.step("run", "Run the example application");
    run_step.dependOn(&run_cmd.step);

    // oci image section

    const bb_exe_dep = b.dependency("busybox", .{
        .target = target,
        .optimize = optimize,
    });
    const oci_tag = b.option(
        []const u8,
        "image-tag",
        "tag for the oci image",
    ) orelse "codeberg.org/dasimmet/busybox:latest";

    const image = oci.createImage(b, .{});
    const image_install = b.addInstallFile(image.getEmittedArchive(), "bin/oci-image.tar");
    b.step("push", "build and install oci dir").dependOn(&image.index.push(.{}).step);
    b.step("oci-archive", "create an oci container archive").dependOn(&image_install.step);

    const manifest = image.addManifest(.{
        .target = target,
        .tag = oci_tag,
        .config = .{
            .Entrypoint = &.{"/init"},
        },
    });

    const oci_dep = b.dependency("oci", .{
        .target = b.graph.host,
        .optimize = optimize,
    });
    const make_symlinks_exe = b.addExecutable(.{
        .name = "make_symlinks",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/make_symlinks.zig"),
            .target = b.graph.host,
            .optimize = optimize,
            .imports = &.{
                .{
                    .name = "oci",
                    .module = oci_dep.module("oci"),
                },
            },
        }),
    });
    const make_symlinks_run = b.addRunArtifact(make_symlinks_exe);
    make_symlinks_run.addFileArg(bb_exe_dep.namedLazyPath("applets"));
    const symlinks_zon = make_symlinks_run.addOutputFileArg("symlinks.zon");

    const layer = manifest.addLayer(.{
        .compression = .gzip_best,
    });
    layer.addFile(bb_exe_dep.artifact("busybox").getEmittedBin(), "bin/busybox");
    layer.addSymlink("bin/busybox", "init");
    layer.addSymlinkFile(symlinks_zon);
}
