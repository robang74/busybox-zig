//! Generator for build files from Busybox source tree.
//!
//! Generates:
//! - `applet_insert.h`: injected into `include/applets.h`
//! - `usage_insert.h`: injected into `include/usage.h`
//! - `KConfig.zon`: serialized `KConfig` database containing all options (canonically sorted),
//!   menus, comments, and conditional source files (`cfiles`).

const std = @import("std");
const KConfig = @import("KConfig.zig");

const usage =
    \\usage: gen_build_files
    \\  --output-applets-h=<path>
    \\  --output-usage-h=<path>
    \\  --output-kconfig-zon=<path>
    \\  --base-dir=<path>
    \\
;

const GenContext = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    basedir: std.Io.Dir,
    applets_h: *std.Io.Writer,
    usage_h: *std.Io.Writer,
    visited_dirs: std.StringHashMap(void),

    pub fn onSource(self: *GenContext, wip: *KConfig.Wip, source_path: []const u8) anyerror!void {
        const raw_dir = std.fs.path.dirname(source_path) orelse ".";
        const dir_path = try self.arena.dupe(u8, raw_dir);
        std.mem.replaceScalar(u8, dir_path, '\\', '/');
        try self.processDir(wip, dir_path);
    }

    pub fn processDir(self: *GenContext, config: *KConfig.Wip, input_dir_stripped: []const u8) !void {
        const gop = try self.visited_dirs.getOrPut(input_dir_stripped);
        if (gop.found_existing) return;
        gop.key_ptr.* = try self.arena.dupe(u8, input_dir_stripped);

        const indir = try self.basedir.openDir(self.io, input_dir_stripped, .{ .iterate = true });
        defer indir.close(self.io);

        var dir_vars = std.StringHashMap([]const u8).init(self.arena);

        // Parse Kbuild.src if present in this directory
        config.setGuard(null);
        config.current_file = null;
        if (indir.readFileAlloc(self.io, "Kbuild.src", self.arena, .unlimited)) |kbuild_content| {
            var klines = std.mem.splitAny(u8, kbuild_content, "\r\n");
            var logical_line = std.ArrayList(u8).empty;
            while (klines.next()) |raw_line| {
                const trimmed = std.mem.trim(u8, raw_line, &std.ascii.whitespace);
                if (std.mem.endsWith(u8, trimmed, "\\")) {
                    try logical_line.appendSlice(self.arena, trimmed[0 .. trimmed.len - 1]);
                    try logical_line.append(self.arena, ' ');
                } else {
                    if (logical_line.items.len > 0) {
                        try logical_line.appendSlice(self.arena, trimmed);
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
            const inf = indir.readFileAlloc(self.io, "Config.src", self.arena, .unlimited) catch |err| switch (err) {
                error.FileNotFound => break :cf_src,
                else => return err,
            };

            if (std.mem.find(u8, inf, "\nINSERT\n")) |pos| {
                try config.parseKconfigLine(inf[0 .. pos + 1]);
                config_suffix = inf[pos + "\nINSERT\n".len ..];
            } else {
                try config.parseKconfigLine(inf);
            }
            break :cf_src;
        }

        var c_files = std.ArrayList([]const u8).empty;
        var dir_iter = indir.iterate();
        while (try dir_iter.next(self.io)) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
            try c_files.append(self.arena, try self.arena.dupe(u8, entry.name));
        }
        std.mem.sort([]const u8, c_files.items, {}, u8LessThan);

        for (c_files.items) |c_file_name| {
            config.setGuard(null);
            config.current_file = c_file_name[0 .. c_file_name.len - 2];

            const inf = try indir.readFileAlloc(self.io, c_file_name, self.gpa, .unlimited);
            defer self.gpa.free(inf);
            var iter = std.mem.splitAny(u8, inf, "\n\r");
            var kbuild_logical_line = std.ArrayList(u8).empty;
            while (iter.next()) |line| {
                if (std.mem.startsWith(u8, line, "//kbuild:")) {
                    const kline = std.mem.trim(u8, line["//kbuild:".len..], &std.ascii.whitespace);
                    if (std.mem.endsWith(u8, kline, "\\")) {
                        try kbuild_logical_line.appendSlice(self.arena, kline[0 .. kline.len - 1]);
                        try kbuild_logical_line.append(self.arena, ' ');
                    } else {
                        if (kbuild_logical_line.items.len > 0) {
                            try kbuild_logical_line.appendSlice(self.arena, kline);
                            try config.parseKbuildLine(kbuild_logical_line.items, input_dir_stripped, &dir_vars);
                            kbuild_logical_line.clearRetainingCapacity();
                        } else {
                            try config.parseKbuildLine(kline, input_dir_stripped, &dir_vars);
                        }
                    }
                }
                if (std.mem.startsWith(u8, line, "//applet:")) {
                    try self.applets_h.print("/* {s}/{s} */\n", .{ input_dir_stripped, c_file_name });
                    try self.applets_h.print("{s}\n", .{line["//applet:".len..]});
                }
                if (std.mem.startsWith(u8, line, "//usage:")) {
                    const uline = std.mem.trimEnd(u8, line["//usage:".len..], " \t\r\n");
                    if (uline.len > 0 and (uline[0] == ' ' or uline[0] == '\t')) {
                        try self.usage_h.print("{s} \\\n", .{uline});
                    } else {
                        try self.usage_h.print("\n{s} \\\n", .{uline});
                    }
                }
                if (std.mem.startsWith(u8, line, "//config:")) {
                    const config_line = line["//config:".len..];
                    try config.parseKconfigLine(config_line);
                }
            }
            if (kbuild_logical_line.items.len > 0) {
                try config.parseKbuildLine(kbuild_logical_line.items, input_dir_stripped, &dir_vars);
            }
        }

        config.setGuard(null);
        config.current_file = null;
        try config.finishBlock();

        if (config_suffix) |suffix| {
            try config.parseKconfigLine(suffix);
        }
    }
};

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
    var kconfig_zon_path: ?[]const u8 = null;
    var input_base: ?[]const u8 = null;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--output-applets-h=")) {
            applets_h_path = arg["--output-applets-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-usage-h=")) {
            usage_h_path = arg["--output-usage-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-kconfig-zon=")) {
            kconfig_zon_path = arg["--output-kconfig-zon=".len..];
        } else if (std.mem.startsWith(u8, arg, "--base-dir=")) {
            input_base = arg["--base-dir=".len..];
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

    const kconfig_zon_fd = try cwd.createFile(io, kconfig_zon_path.?, .{});
    defer kconfig_zon_fd.close(io);
    var kconfig_zon_buf: [4096]u8 = undefined;
    var kconfig_zon_w = kconfig_zon_fd.writer(io, &kconfig_zon_buf);
    const kconfig_zon = &kconfig_zon_w.interface;

    const basedir = try cwd.openDir(io, input_base.?, .{ .iterate = true });
    defer basedir.close(io);

    var ctx: GenContext = .{
        .gpa = gpa,
        .arena = arena,
        .io = io,
        .basedir = basedir,
        .applets_h = applets_h,
        .usage_h = usage_h,
        .visited_dirs = std.StringHashMap(void).init(arena),
    };

    var config = KConfig.Wip.init(gpa, io, basedir);
    defer config.deinit();
    config.source_cb = KConfig.Wip.SourceCallback.init(&ctx, GenContext.onSource);

    {
        const inf = try basedir.readFileAlloc(io, "Config.in", arena, .unlimited);
        try config.parseKconfigLine(inf);
    }

    {
        var kbuild_dirs: std.ArrayList([]const u8) = .empty;
        var walker = try basedir.walk(gpa);
        defer walker.deinit();
        while (try walker.next(io)) |entry| {
            if (entry.kind == .file and std.mem.eql(u8, entry.basename, "Kbuild.src")) {
                const raw_dir = std.fs.path.dirname(entry.path) orelse ".";
                const dir_copy = try arena.dupe(u8, raw_dir);
                std.mem.replaceScalar(u8, dir_copy, '\\', '/');
                if (!ctx.visited_dirs.contains(dir_copy)) {
                    try kbuild_dirs.append(arena, dir_copy);
                }
            }
        }
        std.mem.sort([]const u8, kbuild_dirs.items, {}, u8LessThan);
        for (kbuild_dirs.items) |dir_path| {
            try ctx.processDir(&config, dir_path);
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
    try kconfig_zon.flush();
}

fn u8LessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}
