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
    \\  --config-in=<path>
    \\  [--extra-dir=<path>...]
    \\  [--output-applets-h=<path>]
    \\  [--output-usage-h=<path>]
    \\  [--output-kconfig-zon=<path>]
    \\  [-v|--verbose]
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
    var kconfig_zon_path: ?[]const u8 = null;
    var input_base: ?[]const u8 = null;
    var input_file: ?[]const u8 = null;
    var extra_dirs: std.ArrayList([]const u8) = .empty;
    var verbose = false;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--output-applets-h=")) {
            applets_h_path = arg["--output-applets-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-usage-h=")) {
            usage_h_path = arg["--output-usage-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output-kconfig-zon=")) {
            kconfig_zon_path = arg["--output-kconfig-zon=".len..];
        } else if (std.mem.startsWith(u8, arg, "--config-in=")) {
            input_file = arg["--config-in=".len..];
        } else if (std.mem.startsWith(u8, arg, "--kbuild-src=")) {
            input_file = arg["--kbuild-src=".len..];
        } else if (std.mem.startsWith(u8, arg, "--extra-dir=")) {
            const raw_dir = arg["--extra-dir=".len..];
            const trimmed = std.mem.trim(u8, raw_dir, &std.ascii.whitespace);
            if (trimmed.len > 0) {
                try extra_dirs.append(arena, trimmed);
            }
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--verbose")) {
            verbose = true;
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return;
        } else {
            std.log.err("unrecognized argument: {s}", .{arg});
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            std.process.exit(1);
        }
    }

    if (input_file == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("missing required option: --config-in=<path>", .{});
        std.process.exit(1);
    }

    input_base = std.fs.path.dirname(input_file.?);

    if (input_base == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("could not determine dirname from config-in: {s}", .{input_file.?});
        std.process.exit(1);
    }

    var applets_h_fd: ?std.Io.File = null;
    defer if (applets_h_fd) |fd| fd.close(io);
    var applets_h_buf: [4096]u8 = undefined;
    var applets_h_w: ?std.Io.File.Writer = null;
    if (applets_h_path) |p| {
        const fd = try cwd.createFile(io, p, .{});
        applets_h_fd = fd;
        applets_h_w = fd.writer(io, &applets_h_buf);
    }
    const applets_h = if (applets_h_w) |*w| &w.interface else null;

    var usage_h_fd: ?std.Io.File = null;
    defer if (usage_h_fd) |fd| fd.close(io);
    var usage_h_buf: [4096]u8 = undefined;
    var usage_h_w: ?std.Io.File.Writer = null;
    if (usage_h_path) |p| {
        const fd = try cwd.createFile(io, p, .{});
        usage_h_fd = fd;
        usage_h_w = fd.writer(io, &usage_h_buf);
    }
    const usage_h = if (usage_h_w) |*w| &w.interface else null;

    const basedir = try cwd.openDir(io, input_base.?, .{ .iterate = true });
    defer basedir.close(io);

    var ctx: GenContext = .{
        .gpa = gpa,
        .arena = arena,
        .io = io,
        .basedir = basedir,
        .basepath = input_base.?,
        .applets_h = applets_h,
        .usage_h = usage_h,
        .visited_dirs = std.StringHashMap(void).init(arena),
        .verbose = verbose,
    };

    var config = KConfig.Wip.init(gpa, io, basedir);
    defer config.deinit();
    config.verbose = verbose;
    config.source_cb = KConfig.Wip.SourceCallback.init(&ctx, GenContext.onSource);

    {
        const file_name = std.fs.path.basename(input_file.?);
        if (verbose) std.log.info("processing {s}", .{file_name});
        const inf = try basedir.readFileAlloc(io, file_name, arena, .unlimited);
        try config.parseKconfigLine(inf);
    }

    var real_base_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const real_base: ?[]const u8 = if (basedir.realPath(io, &real_base_buf)) |len| real_base_buf[0..len] else |_| null;

    for (extra_dirs.items) |raw_dir| {
        const rel_dir = try makeRelative(arena, input_base.?, real_base, raw_dir);
        try ctx.processDir(&config, rel_dir);
    }

    if (kconfig_zon_path) |p| {
        const final_config = try config.finalize();
        defer final_config.deinit(gpa);

        const kconfig_zon_fd = try cwd.createFile(io, p, .{});
        defer kconfig_zon_fd.close(io);
        var kconfig_zon_buf: [4096]u8 = undefined;
        var kconfig_zon_w = kconfig_zon_fd.writer(io, &kconfig_zon_buf);
        const kconfig_zon = &kconfig_zon_w.interface;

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

        try kconfig_zon.flush();
    }

    if (applets_h) |w| try w.flush();
    if (usage_h) |w| try w.flush();
}

const GenContext = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    basedir: std.Io.Dir,
    basepath: []const u8,
    applets_h: ?*std.Io.Writer,
    usage_h: ?*std.Io.Writer,
    visited_dirs: std.StringHashMap(void),
    verbose: bool = false,

    fn logFile(self: *GenContext, dir: []const u8, file: []const u8) void {
        if (dir.len == 0 or std.mem.eql(u8, dir, ".")) {
            std.log.info("processing {s}/{s}", .{ self.basepath, file });
        } else {
            std.log.info("processing {s}/{s}/{s}", .{ self.basepath, dir, file });
        }
    }

    pub fn onSource(self: *GenContext, wip: *KConfig.Wip, source_path: []const u8) anyerror!void {
        var config_suffix: ?[]const u8 = null;
        cf_src: {
            const inf = self.basedir.readFileAlloc(self.io, source_path, self.arena, .unlimited) catch |err| switch (err) {
                error.FileNotFound => {
                    if (self.verbose) std.log.warn("not found: {s}", .{source_path});
                    break :cf_src;
                },
                else => return err,
            };
            if (self.verbose) self.logFile("", source_path);

            if (std.mem.find(u8, inf, "\nINSERT\n")) |pos| {
                try wip.parseKconfigLine(inf[0 .. pos + 1]);
                config_suffix = inf[pos + "\nINSERT\n".len ..];
            } else {
                try wip.parseKconfigLine(inf);
            }
            break :cf_src;
        }

        // busybox-specific: assembles Kconfig.src and .c comments.
        // also parses Kbuild files in the same directory.
        const raw_dir = std.fs.path.dirname(source_path) orelse ".";
        const dir_path = if (std.mem.indexOfScalar(u8, raw_dir, '\\')) |_| blk: {
            const d = try self.arena.dupe(u8, raw_dir);
            std.mem.replaceScalar(u8, d, '\\', '/');
            break :blk d;
        } else raw_dir;
        try self.processDir(wip, dir_path);
    }

    pub fn processDir(self: *GenContext, config: *KConfig.Wip, input_dir_stripped: []const u8) !void {
        if (std.mem.startsWith(u8, input_dir_stripped, "scripts/") or std.mem.eql(u8, input_dir_stripped, "scripts")) return;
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
            if (self.verbose) self.logFile(input_dir_stripped, "Kbuild.src");
            try self.processKbuild(config, kbuild_content, input_dir_stripped, &dir_vars);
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
            if (self.verbose) self.logFile(input_dir_stripped, "Config.src");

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
            if (self.verbose) self.logFile(input_dir_stripped, c_file_name);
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
                    if (self.applets_h) |applets_h| {
                        try applets_h.print("/* {s}/{s} */\n", .{ input_dir_stripped, c_file_name });
                        try applets_h.print("{s}\n", .{line["//applet:".len..]});
                    }
                }
                if (std.mem.startsWith(u8, line, "//usage:")) {
                    if (self.usage_h) |usage_h| {
                        const uline = std.mem.trimEnd(u8, line["//usage:".len..], " \t\r\n");
                        if (uline.len > 0 and (uline[0] == ' ' or uline[0] == '\t')) {
                            try usage_h.print("{s} \\\n", .{uline});
                        } else {
                            try usage_h.print("\n{s} \\\n", .{uline});
                        }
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

    fn processKbuild(
        self: *GenContext,
        config: *KConfig.Wip,
        kbuild_content: []const u8,
        input_dir_stripped: []const u8,
        dir_vars: *std.StringHashMap([]const u8),
    ) !void {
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
                    try config.parseKbuildLine(logical_line.items, input_dir_stripped, dir_vars);
                    logical_line.clearRetainingCapacity();
                } else {
                    try config.parseKbuildLine(trimmed, input_dir_stripped, dir_vars);
                }
            }
        }
        if (logical_line.items.len > 0) {
            try config.parseKbuildLine(logical_line.items, input_dir_stripped, dir_vars);
        }
    }
};

fn makeRelative(arena: std.mem.Allocator, base: []const u8, real_base: ?[]const u8, raw: []const u8) ![]const u8 {
    const raw_stripped = if (stripPrefix(raw, base)) |rel|
        rel
    else if (real_base) |rb|
        if (stripPrefix(raw, rb)) |rel| rel else null
    else
        null;

    const rel = raw_stripped orelse blk: {
        var r = raw;
        while (r.len > 0 and (r[r.len - 1] == '/' or r[r.len - 1] == '\\')) {
            r = r[0 .. r.len - 1];
        }
        if (r.len >= 2 and r[0] == '.' and (r[1] == '/' or r[1] == '\\')) {
            r = r[2..];
            while (r.len > 0 and (r[0] == '/' or r[0] == '\\')) {
                r = r[1..];
            }
        }
        break :blk if (r.len == 0) "." else r;
    };

    if (std.mem.indexOfScalar(u8, rel, '\\')) |_| {
        const copy = try arena.dupe(u8, rel);
        std.mem.replaceScalar(u8, copy, '\\', '/');
        return copy;
    }
    return rel;
}

fn stripPrefix(path: []const u8, prefix: []const u8) ?[]const u8 {
    var p = prefix;
    while (p.len > 0 and (p[p.len - 1] == '/' or p[p.len - 1] == '\\')) {
        p = p[0 .. p.len - 1];
    }
    if (p.len == 0) {
        if (prefix.len == 0) return null;
        // prefix was root '/' or '\'
        if (path.len > 0 and (path[0] == '/' or path[0] == '\\')) {
            var rem = path[1..];
            while (rem.len > 0 and (rem[0] == '/' or rem[0] == '\\')) rem = rem[1..];
            while (rem.len > 0 and (rem[rem.len - 1] == '/' or rem[rem.len - 1] == '\\')) rem = rem[0 .. rem.len - 1];
            return if (rem.len == 0) "." else rem;
        }
        return null;
    }

    if (path.len < p.len) return null;

    for (path[0..p.len], p) |c1, c2| {
        const norm1 = if (c1 == '\\') '/' else c1;
        const norm2 = if (c2 == '\\') '/' else c2;
        if (norm1 != norm2) return null;
    }

    if (path.len == p.len) {
        return ".";
    }

    if (path[p.len] != '/' and path[p.len] != '\\') {
        return null;
    }

    var rem = path[p.len + 1 ..];
    while (rem.len > 0 and (rem[0] == '/' or rem[0] == '\\')) rem = rem[1..];
    while (rem.len > 0 and (rem[rem.len - 1] == '/' or rem[rem.len - 1] == '\\')) rem = rem[0 .. rem.len - 1];
    return if (rem.len == 0) "." else rem;
}

fn u8LessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

test "stripPrefix path prefix stripping" {
    try std.testing.expectEqualStrings(".", stripPrefix("/base/dir", "/base/dir").?);
    try std.testing.expectEqualStrings(".", stripPrefix("/base/dir/", "/base/dir").?);
    try std.testing.expectEqualStrings("applets", stripPrefix("/base/dir/applets", "/base/dir").?);
    try std.testing.expectEqualStrings("applets", stripPrefix("/base/dir/applets/", "/base/dir").?);
    try std.testing.expectEqualStrings("archival/libarchive", stripPrefix("/base/dir/archival/libarchive", "/base/dir").?);
    try std.testing.expectEqualStrings("applets", stripPrefix("C:/base/dir/applets", "C:\\base\\dir").?);
    try std.testing.expectEqual(null, stripPrefix("/base/direct/applets", "/base/dir"));
    try std.testing.expectEqual(null, stripPrefix("/base", "/base/dir"));
    try std.testing.expectEqual(null, stripPrefix("/other/path", "/base/dir"));
}

test "makeRelative zero allocations for standard paths" {
    const allocator = std.testing.failing_allocator;

    const res1 = try makeRelative(allocator, "/base/dir", null, "/base/dir/applets");
    try std.testing.expectEqualStrings("applets", res1);

    const res2 = try makeRelative(allocator, "/base/dir", "/real/base", "/real/base/archival/libarchive");
    try std.testing.expectEqualStrings("archival/libarchive", res2);

    const res3 = try makeRelative(allocator, "/base/dir", null, "applets");
    try std.testing.expectEqualStrings("applets", res3);

    const res4 = try makeRelative(allocator, "/base/dir", null, "./applets");
    try std.testing.expectEqualStrings("applets", res4);

    const res5 = try makeRelative(allocator, "/base/dir", null, "./archival/libarchive/");
    try std.testing.expectEqualStrings("archival/libarchive", res5);
}

test "makeRelative normalizes backslashes when needed" {
    const allocator = std.testing.allocator;

    const res1 = try makeRelative(allocator, "C:/base", null, "C:\\base\\archival\\libarchive");
    defer allocator.free(res1);
    try std.testing.expectEqualStrings("archival/libarchive", res1);

    const res2 = try makeRelative(allocator, "C:/base", null, ".\\libbb\\yescrypt");
    defer allocator.free(res2);
    try std.testing.expectEqualStrings("libbb/yescrypt", res2);
}
