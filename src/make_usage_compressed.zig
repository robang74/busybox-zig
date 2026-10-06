//! Generator for `include/usage_compressed.h`.
//!
//! Runs as a host build tool to produce compressed and uncompressed applet
//! usage text definitions for Busybox.
//!
//! Implements the functionality of Busybox's upstream:
//! - `applets/usage.c`: extracts and alphabetically sorts enabled applet usage strings.
//! - `applets/usage_compressed`:
//!     1. Formats `UNPACKED_USAGE` with 16 octal byte escape sequences per line (`\010...`).
//!     2. Computes and defines `UNPACKED_USAGE_LENGTH`.
//!     3. Compresses the concatenated usage strings using bzip2 at level 1.
//!     4. Strips the 2-byte magic 'BZ' header (equivalent to `dd bs=2 skip=1`) so that
//!        `unpack_bz2_data()` in `decompress_bunzip2.c` receives the stream beginning with 'h1'.
//!     5. Formats `PACKED_USAGE` with 16 octal byte literals per line (`0%03o,`).

const std = @import("std");
const usage_data = @import("usage_data");

const usage =
    \\usage: make_usage_compressed --output=<output_filepath>
    \\
;

const Entry = struct {
    name: []const u8,
    usage_text: []const u8,
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const cwd = std.Io.Dir.cwd();

    var output_path: ?[]const u8 = null;

    for (args[1..]) |arg| {
        if (std.mem.startsWith(u8, arg, "--output=")) {
            output_path = arg["--output=".len..];
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return;
        } else {
            std.log.err("unrecognized argument: {s}", .{arg});
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            std.process.exit(1);
        }
    }

    if (output_path == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("missing required option: --output=<path>", .{});
        std.process.exit(1);
    }

    // Collect applet usage definitions from translated C data
    var entries = std.ArrayList(Entry).empty;
    for (usage_data.usage_array) |item| {
        const name = if (item.aname) |n| std.mem.span(n) else "";
        const ustr = if (item.usage) |u| std.mem.span(u) else "";
        try entries.append(arena, .{
            .name = name,
            .usage_text = ustr,
        });
    }

    // Sort alphabetically by applet name matching upstream Busybox
    std.mem.sort(Entry, entries.items, {}, struct {
        fn lessThan(_: void, a: Entry, b: Entry) bool {
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
    }.lessThan);

    // Calculate total unpacked size (each message followed by null terminator)
    var total_unpacked: usize = 0;
    for (entries.items) |entry| {
        total_unpacked += entry.usage_text.len + 1;
    }

    const unpacked = try arena.alloc(u8, total_unpacked);
    var offset: usize = 0;
    for (entries.items) |entry| {
        @memcpy(unpacked[offset .. offset + entry.usage_text.len], entry.usage_text);
        unpacked[offset + entry.usage_text.len] = 0;
        offset += entry.usage_text.len + 1;
    }

    const output_fd = try cwd.createFile(io, output_path.?, .{});
    defer output_fd.close(io);
    var output_buf: [4096]u8 = undefined;
    var output_w = output_fd.writer(io, &output_buf);
    const output = &output_w.interface;

    // 1. Emit UNPACKED_USAGE (16 octal bytes per line)
    try output.writeAll("#define UNPACKED_USAGE \"\" \\\n");
    var i: usize = 0;
    while (i < total_unpacked) : (i += 16) {
        try output.writeAll("\"");
        const chunk = unpacked[i..@min(i + 16, total_unpacked)];
        for (chunk) |byte| {
            try output.print("\\{o:0>3}", .{byte});
        }
        try output.writeAll("\" \\\n");
    }
    try output.writeAll("\n");

    // 2. Emit UNPACKED_USAGE_LENGTH
    try output.print("#define UNPACKED_USAGE_LENGTH {d}\n\n", .{total_unpacked});

    // 3. Emit PACKED_USAGE (compressed with bzip2, skipping first 2 magic 'BZ' bytes)
    try output.writeAll("#define PACKED_USAGE \\\n");
    if (total_unpacked > 0) {
        const max_packed = total_unpacked * 2 + 1024;
        const packed_data = try arena.alloc(u8, max_packed);

        var strm: usage_data.bz_stream = std.mem.zeroes(usage_data.bz_stream);
        usage_data.busybox_bzCompressInit(&strm, 1);
        strm.next_in = unpacked.ptr;
        strm.avail_in = @intCast(total_unpacked);
        strm.next_out = packed_data.ptr;
        strm.avail_out = @intCast(max_packed);

        while (true) {
            const ret = usage_data.busybox_bzCompress(&strm, usage_data.BZ_FINISH);
            if (ret == usage_data.BZ_STREAM_END) break;
            if (ret != usage_data.BZ_FINISH_OK) {
                std.log.err("bzip2 compression failed with code {d}", .{ret});
                return error.CompressionFailed;
            }
        }

        const packed_len: usize = max_packed - strm.avail_out;

        // Strip the 2-byte magic "BZ" header matching upstream busybox:
        //   "$loc/usage" | bzip2 -1 | $DD bs=2 skip=1 2>/dev/null | od -v -b
        const payload = if (packed_len >= 2) packed_data[2..packed_len] else &.{};
        var pi: usize = 0;
        while (pi < payload.len) : (pi += 16) {
            const chunk = payload[pi..@min(pi + 16, payload.len)];
            for (chunk) |byte| {
                try output.print("0{o:0>3},", .{byte});
            }
            try output.writeAll(" \\\n");
        }
    }
    try output.writeAll("\n");

    try output.flush();
}

export fn xmalloc(size: usize) callconv(.c) ?*anyopaque {
    return std.c.malloc(size) orelse std.process.exit(1);
}

export fn xzalloc(size: usize) callconv(.c) ?*anyopaque {
    return std.c.calloc(1, size) orelse std.process.exit(1);
}

test "Entry alphabetical sorting" {
    var entries = [_]Entry{
        .{ .name = "zeta", .usage_text = "usage zeta" },
        .{ .name = "alpha", .usage_text = "usage alpha" },
    };
    std.mem.sort(Entry, &entries, {}, struct {
        fn lessThan(_: void, a: Entry, b: Entry) bool {
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
    }.lessThan);
    try std.testing.expectEqualStrings("alpha", entries[0].name);
    try std.testing.expectEqualStrings("zeta", entries[1].name);
}
