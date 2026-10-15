//! Generator for build files from Busybox source tree.
//!
//! Generates:
//! - `applet_insert.h`: injected into `include/applets.h`
//! - `usage_insert.h`: injected into `include/usage.h`
//! - `Config.in`: concatenated master Kconfig file
//! - `KConfig.zon`: serialized `KConfig` database containing all options (canonically sorted),
//!   menus, comments, and conditional source files (`cfiles`).

const std = @import("std");
const KConfig = @import("KConfig.zig");

const usage =
    \\usage: gen_build_files
    \\  --output-applets-h=<path>
    \\  --output-usage-h=<path>
    \\  --output-config-in=<path>
    \\  --output-kconfig-zon=<path>
    \\  --base-dir=<path>
    \\  [--input-dir=<path> ...]
    \\
;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    return main_args(init, args[1..]);
}

pub fn main_args(init: std.process.Init, args: []const [:0]const u8) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const cwd = std.Io.Dir.cwd();

    var applets_h_path: ?[]const u8 = null;
    var usage_h_path: ?[]const u8 = null;
    var kconfig_in_path: ?[]const u8 = null;
    var kconfig_zon_path: ?[]const u8 = null;
    var input_base: ?[]const u8 = null;
    var inpaths = std.ArrayList([]const u8).empty;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--output-applets-h=")) {
            applets_h_path = arg["--output-applets-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-usage-h=")) {
            usage_h_path = arg["--output-usage-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-config-in=")) {
            kconfig_in_path = arg["--output-config-in=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-kconfig-zon=")) {
            kconfig_zon_path = arg["--output-kconfig-zon=".len..];
        } else if (std.mem.startsWith(u8, arg, "--base-dir=")) {
            input_base = arg["--base-dir=".len..];
        } else if (std.mem.startsWith(u8, arg, "--input-dir=")) {
            try inpaths.append(arena, arg["--input-dir=".len..]);
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return;
        } else {
            std.log.err("unrecognized argument: {s}", .{arg});
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            std.process.exit(1);
        }
    }

    if (applets_h_path == null or usage_h_path == null or kconfig_zon_path == null or input_base == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        if (applets_h_path == null) std.log.err("missing required option: --output-applets-h=<path>", .{});
        if (usage_h_path == null) std.log.err("missing required option: --output-usage-h=<path>", .{});
        if (kconfig_zon_path == null) std.log.err("missing required option: --output-kconfig-zon=<path>", .{});
        if (input_base == null) std.log.err("missing required option: --base-dir=<path>", .{});
        std.process.exit(1);
    }

    const applets_h_fd = try cwd.createFile(io, applets_h_path.?, .{});
    defer applets_h_fd.close(io);
    var applets_h_buf: [4096]u8 = undefined;
    var applets_h_w = applets_h_fd.writer(io, &applets_h_buf);
    const applets_h = &applets_h_w.interface;

    const usage_h_fd = try cwd.createFile(io, usage_h_path.?, .{});
    defer usage_h_fd.close(io);
    var usage_h_buf: [4096]u8 = undefined;
    var usage_h_w = usage_h_fd.writer(io, &usage_h_buf);
    const usage_h = &usage_h_w.interface;

    var kconfig_in_buf: [4096]u8 = undefined;
    var kconfig_in_fd: ?std.Io.File = null;
    defer if (kconfig_in_fd) |in_fd| in_fd.close(io);
    var kconfig_in_w: ?std.Io.File.Writer = null;
    var kconfig_in: ?*std.Io.Writer = null;

    if (kconfig_in_path) |in_path| {
        kconfig_in_fd = try cwd.createFile(io, in_path, .{});
        kconfig_in_w = kconfig_in_fd.?.writer(io, &kconfig_in_buf);
        kconfig_in = &kconfig_in_w.?.interface;
    }

    const kconfig_zon_fd = try cwd.createFile(io, kconfig_zon_path.?, .{});
    defer kconfig_zon_fd.close(io);
    var kconfig_zon_buf: [4096]u8 = undefined;
    var kconfig_zon_w = kconfig_zon_fd.writer(io, &kconfig_zon_buf);
    const kconfig_zon = &kconfig_zon_w.interface;

    const basedir = try cwd.openDir(io, input_base.?, .{});
    defer basedir.close(io);

    var config = KConfig.Wip.init(gpa, io, basedir);
    defer config.deinit();

    {
        const inf = try basedir.readFileAlloc(io, "Config.in", arena, .unlimited);
        if (kconfig_in) |in_w| {
            try in_w.print("\n# file: {s} \n", .{"Config.in"});
            try in_w.writeAll(inf);
        }
        try config.parseKconfigLine(inf);
    }

    for (inpaths.items) |inp| {
        const indir = try cwd.openDir(io, inp, .{ .iterate = true });
        defer indir.close(io);
        const input_dir_stripped = if (std.mem.startsWith(u8, inp, input_base.?))
            inp[@min(input_base.?.len + std.fs.path.sep_str.len, inp.len)..]
        else
            inp;

        var dir_vars = std.StringHashMap([]const u8).init(arena);

        // Parse Kbuild.src if present in this directory
        config.setGuard(null);
        config.current_file = null;
        if (indir.readFileAlloc(io, "Kbuild.src", arena, .unlimited)) |kbuild_content| {
            var klines = std.mem.splitAny(u8, kbuild_content, "\r\n");
            var logical_line = std.ArrayList(u8).empty;
            while (klines.next()) |raw_line| {
                const trimmed = std.mem.trim(u8, raw_line, &std.ascii.whitespace);
                if (std.mem.endsWith(u8, trimmed, "\\")) {
                    try logical_line.appendSlice(arena, trimmed[0 .. trimmed.len - 1]);
                    try logical_line.append(arena, ' ');
                } else {
                    if (logical_line.items.len > 0) {
                        try logical_line.appendSlice(arena, trimmed);
                        try config.parseKbuildLine(logical_line.items, input_dir_stripped, &dir_vars);
                        logical_line.clearRetainingCapacity();
                    } else {
                        try config.parseKbuildLine(trimmed, input_dir_stripped, &dir_vars);
                    }
                }
            }
            if (logical_line.items.len > 0) {
                try config.parseKbuildLine(logical_line.items, input_dir_stripped, &dir_vars);
            }
        } else |err| {
            switch (err) {
                error.FileNotFound => {},
                else => return err,
            }
        }

        var config_suffix: ?[]const u8 = null;
        cf_src: {
            const inf = indir.readFileAlloc(io, "Config.src", arena, .unlimited) catch |err| switch (err) {
                error.FileNotFound => break :cf_src,
                else => return err,
            };

            if (kconfig_in) |in_w| {
                try in_w.print("\n# file: {s}/{s} \n", .{ input_dir_stripped, "Config.src" });
            }
            if (std.mem.find(u8, inf, "\nINSERT\n")) |pos| {
                if (kconfig_in) |in_w| {
                    try in_w.print("{s}", .{inf[0 .. pos + 1]});
                }
                try config.parseKconfigLine(inf[0 .. pos + 1]);
                config_suffix = inf[pos + "\nINSERT\n".len ..];
            } else {
                if (kconfig_in) |in_w| {
                    try in_w.writeAll(inf);
                }
                try config.parseKconfigLine(inf);
            }
            break :cf_src;
        }

        var c_files = std.ArrayList([]const u8).empty;
        var dir_iter = indir.iterate();
        while (try dir_iter.next(io)) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
            try c_files.append(arena, try arena.dupe(u8, entry.name));
        }
        std.mem.sort([]const u8, c_files.items, {}, struct {
            fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.order(u8, a, b) == .lt;
            }
        }.lessThan);

        for (c_files.items) |c_file_name| {
            config.setGuard(null);
            config.current_file = c_file_name[0 .. c_file_name.len - 2];
            var first_config_line_in_file: bool = true;

            const inf = try indir.readFileAlloc(io, c_file_name, gpa, .unlimited);
            defer gpa.free(inf);
            var iter = std.mem.splitAny(u8, inf, "\n\r");
            var kbuild_logical_line = std.ArrayList(u8).empty;
            while (iter.next()) |line| {
                if (std.mem.startsWith(u8, line, "//kbuild:")) {
                    const kline = std.mem.trim(u8, line["//kbuild:".len..], &std.ascii.whitespace);
                    if (std.mem.endsWith(u8, kline, "\\")) {
                        try kbuild_logical_line.appendSlice(arena, kline[0 .. kline.len - 1]);
                        try kbuild_logical_line.append(arena, ' ');
                    } else {
                        if (kbuild_logical_line.items.len > 0) {
                            try kbuild_logical_line.appendSlice(arena, kline);
                            try config.parseKbuildLine(kbuild_logical_line.items, input_dir_stripped, &dir_vars);
                            kbuild_logical_line.clearRetainingCapacity();
                        } else {
                            try config.parseKbuildLine(kline, input_dir_stripped, &dir_vars);
                        }
                    }
                }
                if (std.mem.startsWith(u8, line, "//applet:")) {
                    try applets_h.print("/* {s}/{s} */\n", .{ input_dir_stripped, c_file_name });
                    try applets_h.print("{s}\n", .{line["//applet:".len..]});
                }
                if (std.mem.startsWith(u8, line, "//usage:")) {
                    const uline = std.mem.trimEnd(u8, line["//usage:".len..], " \t\r\n");
                    if (uline.len > 0 and (uline[0] == ' ' or uline[0] == '\t')) {
                        try usage_h.print("{s} \\\n", .{uline});
                    } else {
                        try usage_h.print("\n{s} \\\n", .{uline});
                    }
                }
                if (std.mem.startsWith(u8, line, "//config:")) {
                    if (first_config_line_in_file) {
                        if (kconfig_in) |in_w| {
                            try in_w.print("\n# file: {s}/{s} \n", .{ input_dir_stripped, c_file_name });
                        }
                        first_config_line_in_file = false;
                    }
                    const config_line = line["//config:".len..];

                    if (kconfig_in) |in_w| {
                        try in_w.print("{s}\n", .{config_line});
                    }
                    try config.parseKconfigLine(config_line);
                }
            }
            if (kbuild_logical_line.items.len > 0) {
                try config.parseKbuildLine(kbuild_logical_line.items, input_dir_stripped, &dir_vars);
            }
        }

        if (config_suffix) |suffix| {
            if (kconfig_in) |in_w| {
                try in_w.print("{s}", .{suffix});
            }
            try config.parseKconfigLine(suffix);
        }
    }

    const final_config = try config.finalize();
    defer final_config.deinit(gpa);

    try kconfig_zon.print("{f}\n", .{struct {
        cfg: KConfig,
        pub fn format(self: @This(), w: *std.Io.Writer) !void {
            try std.zon.stringify.serialize(self.cfg, .{
                .emit_default_optional_fields = false,
            }, w);
        }
    }{
        .cfg = final_config,
    }});

    try applets_h.flush();
    try usage_h.flush();

    if (kconfig_in) |in_w| {
        try in_w.flush();
    }
    try kconfig_zon.flush();
}
