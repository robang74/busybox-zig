//! Generator for `include/embedded_scripts.h`.
//!
//! Generates `embedded_scripts.h` at runtime based on active KConfig options:
//! - When `FEATURE_SH_EMBEDDED_SCRIPTS` is disabled or no scripts are enabled:
//!     Emits `#define NUM_SCRIPTS 0`.
//! - When enabled:
//!     1. Scans `embed/` directory (if present) for custom scripts.
//!     2. Extracts enabled scripted applets from `applets.h` (or scans `applets_sh/`).
//!     3. Emits `applet_numbers[]`, `NUM_SCRIPTS`, and `UNPACKED_SCRIPTS_LENGTH`.
//!     4. Concatenates null-terminated script contents, compresses with bzip2,
//!        strips the 2-byte magic 'BZ' header, and formats `PACKED_SCRIPTS`.

const std = @import("std");
const KConfig = @import("KConfig.zig");

const usage =
    \\usage: make_embedded_scripts_h --output=<output_filepath> --config=<config_filepath>
    \\                               [--applets-h=<applets_h_filepath>]
    \\                               [--applets-sh=<applets_sh_dir>]
    \\                               [--embed=<embed_dir>]
    \\
;

const bz = struct {
    pub const bz_stream = extern struct {
        state: ?*anyopaque,
        next_in: ?[*]const u8,
        next_out: ?[*]u8,
        avail_in: c_uint,
        avail_out: c_uint,
        total_out: c_ulonglong,
    };

    pub extern fn busybox_bzCompressInit(strm: *bz_stream, blockSize100k: c_int) void;
    pub extern fn busybox_bzCompress(strm: *bz_stream, action: c_int) c_int;

    pub const BZ_FINISH = 2;
    pub const BZ_FINISH_OK = 3;
    pub const BZ_STREAM_END = 4;
};

export fn xmalloc(size: usize) callconv(.c) ?*anyopaque {
    return std.c.malloc(size) orelse std.process.exit(1);
}

export fn xzalloc(size: usize) callconv(.c) ?*anyopaque {
    return std.c.calloc(1, size) orelse std.process.exit(1);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const cwd = std.Io.Dir.cwd();

    var output_path: ?[]const u8 = null;
    var config_path: ?[]const u8 = null;
    var applets_h_path: ?[]const u8 = null;
    var applets_sh_path: ?[]const u8 = null;
    var embed_path: ?[]const u8 = null;

    for (args[1..]) |arg| {
        if (std.mem.startsWith(u8, arg, "--output=")) {
            output_path = arg["--output=".len..];
        } else if (std.mem.startsWith(u8, arg, "--config=")) {
            config_path = arg["--config=".len..];
        } else if (std.mem.startsWith(u8, arg, "--applets-h=")) {
            applets_h_path = arg["--applets-h=".len..];
        } else if (std.mem.startsWith(u8, arg, "--applets-sh=")) {
            applets_sh_path = arg["--applets-sh=".len..];
        } else if (std.mem.startsWith(u8, arg, "--embed=")) {
            embed_path = arg["--embed=".len..];
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return;
        } else {
            std.log.err("unrecognized argument: {s}", .{arg});
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            std.process.exit(1);
        }
    }

    if (output_path == null or config_path == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        if (output_path == null) std.log.err("missing required option: --output=<path>", .{});
        if (config_path == null) std.log.err("missing required option: --config=<path>", .{});
        std.process.exit(1);
    }

    const config_bytes = try cwd.readFileAllocOptions(io, config_path.?, arena, .unlimited, .@"1", 0);

    var diag: std.zon.parse.Diagnostics = undefined;
    const res = try std.zon.parse.fromSlice(KConfig.Options, .{
        .source = config_bytes,
        .gpa = arena,
        .arena = arena,
        .diagnostics = &diag,
    });

    const output_fd = try cwd.createFile(io, output_path.?, .{});
    defer output_fd.close(io);
    var output_buf: [4096]u8 = undefined;
    var output_w = output_fd.writer(io, &output_buf);
    const output = &output_w.interface;

    const applets_h_content: ?[]const u8 = if (applets_h_path) |ahp|
        cwd.readFileAllocOptions(io, ahp, arena, .unlimited, .@"1", 0) catch null
    else
        null;

    try formatEmbeddedScripts(
        output,
        res,
        arena,
        io,
        applets_h_content,
        applets_sh_path,
        embed_path,
    );
    try output.flush();
}

pub fn isOptionEnabled(options: []const KConfig.OptKeyValue, name: []const u8) bool {
    for (options) |opt| {
        if (std.mem.eql(u8, opt[0], name)) {
            return switch (opt[1]) {
                .BOOL => |b| b,
                .TRISTATE => |t| t == .yes,
                .INT => |i| i != 0,
                .STRING => |s| s.len > 0,
                .HEX => |h| h.len > 0 and !std.mem.eql(u8, h, "0"),
            };
        }
    }
    return false;
}

pub fn formatEmbeddedScripts(
    output: *std.Io.Writer,
    options: []const KConfig.OptKeyValue,
    arena: std.mem.Allocator,
    io: std.Io,
    applets_h_content: ?[]const u8,
    applets_sh_path: ?[]const u8,
    embed_path: ?[]const u8,
) !void {
    if (!isOptionEnabled(options, "FEATURE_SH_EMBEDDED_SCRIPTS")) {
        try output.writeAll("#define NUM_SCRIPTS 0\n");
        return;
    }

    const cwd = std.Io.Dir.cwd();

    // 1. Collect custom scripts from embed/ if directory exists
    const actual_embed_path: ?[]const u8 = embed_path orelse if (cwd.openDir(io, "embed", .{})) |*d| blk: {
        d.close(io);
        break :blk "embed";
    } else |_| null;

    var custom_scripts: std.ArrayList([]const u8) = .empty;
    if (actual_embed_path) |epath| {
        var edir = cwd.openDir(io, epath, .{ .iterate = true }) catch null;
        if (edir) |*dir| {
            defer dir.close(io);
            var it = dir.iterate();
            while (try it.next(io)) |entry| {
                if (entry.kind == .file) {
                    try custom_scripts.append(arena, try arena.dupe(u8, entry.name));
                }
            }
            std.mem.sort([]const u8, custom_scripts.items, {}, struct {
                fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                    return std.mem.order(u8, a, b) == .lt;
                }
            }.lessThan);
        }
    }

    // 2. Collect scripted applets from applets.h (or scan applets_sh)
    var all_scripts: std.ArrayList([]const u8) = .empty;
    if (applets_h_content) |content| {
        var lines_it = std.mem.splitScalar(u8, content, '\n');
        while (lines_it.next()) |line| {
            const trimmed = std.mem.trim(u8, line, " \t\r");
            if (trimmed.len == 0 or trimmed[0] == '#' or std.mem.startsWith(u8, trimmed, "//") or std.mem.startsWith(u8, trimmed, "/*")) {
                continue;
            }
            if (std.mem.indexOf(u8, trimmed, "APPLET_SCRIPTED(")) |scripted_idx| {
                const prefix = trimmed[0..scripted_idx];
                var enabled = true;
                var if_pos: usize = 0;
                while (std.mem.indexOfPos(u8, prefix, if_pos, "IF_")) |idx| {
                    const after_if = prefix[idx + 3 ..];
                    if (std.mem.indexOfScalar(u8, after_if, '(')) |paren_idx| {
                        const cond_name = after_if[0..paren_idx];
                        if (!isOptionEnabled(options, cond_name)) {
                            enabled = false;
                            break;
                        }
                        if_pos = idx + 3 + paren_idx + 1;
                    } else {
                        if_pos = idx + 3;
                    }
                }
                if (!enabled) continue;

                const after_scripted = trimmed[scripted_idx + "APPLET_SCRIPTED(".len ..];
                const name_end = std.mem.indexOfAny(u8, after_scripted, ",)") orelse continue;
                const applet_name = std.mem.trim(u8, after_scripted[0..name_end], " \t");
                if (applet_name.len > 0) {
                    try all_scripts.append(arena, applet_name);
                }
            }
        }
    } else if (applets_sh_path) |ashp| {
        var sdir = cwd.openDir(io, ashp, .{ .iterate = true }) catch null;
        if (sdir) |*dir| {
            defer dir.close(io);
            var it = dir.iterate();
            while (try it.next(io)) |entry| {
                if (entry.kind == .file) {
                    const upper = try arena.alloc(u8, entry.name.len);
                    for (entry.name, 0..) |c, ci| {
                        upper[ci] = std.ascii.toUpper(c);
                    }
                    if (isOptionEnabled(options, upper)) {
                        try all_scripts.append(arena, try arena.dupe(u8, entry.name));
                    }
                }
            }
            std.mem.sort([]const u8, all_scripts.items, {}, struct {
                fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                    return std.mem.order(u8, a, b) == .lt;
                }
            }.lessThan);
        }
    }

    // 3. Separate into applet_scripts (excluding scripts already present in custom_scripts)
    var applet_scripts: std.ArrayList([]const u8) = .empty;
    for (all_scripts.items) |script| {
        var in_custom = false;
        for (custom_scripts.items) |cscript| {
            if (std.mem.eql(u8, script, cscript)) {
                in_custom = true;
                break;
            }
        }
        if (!in_custom) {
            var in_applets = false;
            for (applet_scripts.items) |ascript| {
                if (std.mem.eql(u8, ascript, script)) {
                    in_applets = true;
                    break;
                }
            }
            if (!in_applets) {
                try applet_scripts.append(arena, script);
            }
        }
    }

    const n = custom_scripts.items.len + applet_scripts.items.len;
    if (n == 0) {
        try output.writeAll("\n#define NUM_SCRIPTS 0\n\n");
        return;
    }

    // 4. Read script contents
    const Script = struct {
        name: []const u8,
        content: []const u8,
    };
    var script_list: std.ArrayList(Script) = .empty;

    for (custom_scripts.items) |name| {
        const script_path = if (actual_embed_path) |ep|
            try std.fs.path.join(arena, &.{ ep, name })
        else
            name;
        const content = cwd.readFileAllocOptions(io, script_path, arena, .unlimited, .@"1", 0) catch |err| {
            std.log.err("failed to read custom script {s}: {s}", .{ script_path, @errorName(err) });
            return err;
        };
        try script_list.append(arena, .{ .name = name, .content = content });
    }

    for (applet_scripts.items) |name| {
        const script_path = if (applets_sh_path) |ap|
            try std.fs.path.join(arena, &.{ ap, name })
        else
            name;
        const content = cwd.readFileAllocOptions(io, script_path, arena, .unlimited, .@"1", 0) catch |err| {
            std.log.err("missing applet script {s} (path: {s}): {s}", .{ name, script_path, @errorName(err) });
            return err;
        };
        try script_list.append(arena, .{ .name = name, .content = content });
    }

    // 5. Emit applet numbers and count
    try output.writeAll(
        \\#ifdef DEFINE_SCRIPT_DATA
        \\const uint16_t applet_numbers[] = {
        \\
    );
    for (script_list.items) |item| {
        try output.print("\tAPPLET_NO_{s},\n", .{item.name});
    }
    try output.writeAll(
        \\};
        \\#else
        \\extern const uint16_t applet_numbers[];
        \\#endif
        \\
        \\
    );
    try output.print("#define NUM_SCRIPTS {d}\n\n", .{script_list.items.len});

    // 6. Concatenate scripts (each followed by '\0')
    var total_unpacked: usize = 0;
    for (script_list.items) |item| {
        total_unpacked += item.content.len + 1;
    }
    try output.print("#define UNPACKED_SCRIPTS_LENGTH {d}\n\n", .{total_unpacked});

    const unpacked = try arena.alloc(u8, total_unpacked);
    var offset: usize = 0;
    for (script_list.items) |item| {
        @memcpy(unpacked[offset .. offset + item.content.len], item.content);
        unpacked[offset + item.content.len] = 0;
        offset += item.content.len + 1;
    }

    // 7. Compress with bzip2
    const max_packed = total_unpacked * 2 + 1024;
    const packed_data = try arena.alloc(u8, max_packed);

    var strm: bz.bz_stream = std.mem.zeroes(bz.bz_stream);
    bz.busybox_bzCompressInit(&strm, 1);
    strm.next_in = unpacked.ptr;
    strm.avail_in = @intCast(total_unpacked);
    strm.next_out = packed_data.ptr;
    strm.avail_out = @intCast(max_packed);

    while (true) {
        const ret = bz.busybox_bzCompress(&strm, bz.BZ_FINISH);
        if (ret == bz.BZ_STREAM_END) break;
        if (ret != bz.BZ_FINISH_OK) {
            std.log.err("bzip2 compression failed with code {d}", .{ret});
            return error.CompressionFailed;
        }
    }

    const packed_len: usize = max_packed - strm.avail_out;
    const payload = if (packed_len >= 2) packed_data[2..packed_len] else &.{};

    try output.writeAll("#define PACKED_SCRIPTS \\\n");
    var pi: usize = 0;
    while (pi < payload.len) : (pi += 16) {
        const chunk = payload[pi..@min(pi + 16, payload.len)];
        for (chunk) |byte| {
            try output.print("0{o:0>3},", .{byte});
        }
        try output.writeAll(" \\\n");
    }
    try output.writeAll("\n");
}

test "isOptionEnabled" {
    const opts = [_]KConfig.OptKeyValue{
        .{ "FEATURE_SH_EMBEDDED_SCRIPTS", .{ .BOOL = true } },
        .{ "MIM", .{ .BOOL = false } },
        .{ "NUM_VAL", .{ .INT = 42 } },
    };
    try std.testing.expect(isOptionEnabled(&opts, "FEATURE_SH_EMBEDDED_SCRIPTS"));
    try std.testing.expect(!isOptionEnabled(&opts, "MIM"));
    try std.testing.expect(isOptionEnabled(&opts, "NUM_VAL"));
    try std.testing.expect(!isOptionEnabled(&opts, "NONEXISTENT"));
}

test "formatEmbeddedScripts disabled" {
    var alloc: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer alloc.deinit();
    const writer = &alloc.writer;

    const opts = [_]KConfig.OptKeyValue{
        .{ "FEATURE_SH_EMBEDDED_SCRIPTS", .{ .BOOL = false } },
    };
    const io: std.Io = undefined;
    try formatEmbeddedScripts(writer, &opts, std.testing.allocator, io, null, null, null);
    try std.testing.expectEqualStrings("#define NUM_SCRIPTS 0\n", alloc.written());
}
