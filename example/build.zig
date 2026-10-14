const std = @import("std");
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
}
