//! Unified host build tool for BusyBox.
//!
//! Wraps all Zig host build utilities under a single executable with subcommands,
//! each accepting `(init: std.process.Init, args: []const []const u8)` without `arg0` and `arg1`.

const std = @import("std");

pub const @"gen-build-files" = @import("gen_build_files.zig");
pub const @"make-applets-zon" = @import("make_applets_zon.zig");
pub const @"make-autoconf-h" = @import("make_autoconf_h.zig");
pub const @"make-embedded-scripts-h" = @import("make_embedded_scripts_h.zig");
pub const @"make-usage-compressed" = @import("make_usage_compressed.zig");
pub const @"template-file-contents" = @import("template_file_contents.zig");
pub const @"testsuite-runner" = @import("testsuite_runner.zig");

pub const Subcommand = enum {
    @"gen-build-files",
    @"make-applets-zon",
    @"make-autoconf-h",
    @"make-embedded-scripts-h",
    @"make-usage-compressed",
    @"template-file-contents",
    @"testsuite-runner",
};

const usage =
    \\usage: bbbuilder <subcommand> [args...]
    \\
    \\Subcommands:
    \\  gen-build-files
    \\  make-applets-zon
    \\  make-autoconf-h
    \\  make-embedded-scripts-h
    \\  make-usage-compressed
    \\  template-file-contents
    \\  testsuite-runner
    \\
;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    if (args.len < 2) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("missing subcommand", .{});
        std.process.exit(1);
    }

    const subcmd_str = args[1];
    if (std.mem.eql(u8, subcmd_str, "-h") or std.mem.eql(u8, subcmd_str, "--help")) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        return;
    }

    const subcmd = std.meta.stringToEnum(Subcommand, subcmd_str) orelse {
        std.log.err("unknown subcommand: {s}", .{subcmd_str});
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.process.exit(1);
    };

    const sub_args = args[2..];
    switch (subcmd) {
        inline else => |tag| {
            try @field(@This(), @tagName(tag)).main_args(init, sub_args);
        },
    }
}

test {
    _ = @import("KConfig.zig");
    std.testing.refAllDecls(@This());
}
