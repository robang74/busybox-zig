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

const usage =
    \\usage: make_usage_compressed --input=<input_filepath> --output=<output_filepath>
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

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    return main_args(init, args[1..]);
}

pub fn main_args(init: std.process.Init, args: []const [:0]const u8) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const cwd = std.Io.Dir.cwd();

    var input_path: ?[]const u8 = null;
    var output_path: ?[]const u8 = null;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--input=")) {
            input_path = arg["--input=".len..];
        } else if (std.mem.startsWith(u8, arg, "--output=")) {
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

    if (input_path == null or output_path == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        if (input_path == null) std.log.err("missing required option: --input=<path>", .{});
        if (output_path == null) std.log.err("missing required option: --output=<path>", .{});
        std.process.exit(1);
    }

    const unpacked = try cwd.readFileAlloc(io, input_path.?, arena, .unlimited);

    const output_fd = try cwd.createFile(io, output_path.?, .{});
    defer output_fd.close(io);
    var output_buf: [4096]u8 = undefined;
    var output_w = output_fd.writer(io, &output_buf);
    const output = &output_w.interface;

    try formatUsageCompressed(output, unpacked, arena);
    try output.flush();
}

pub fn formatUsageCompressed(
    output: *std.Io.Writer,
    unpacked: []const u8,
    arena: std.mem.Allocator,
) !void {
    const total_unpacked = unpacked.len;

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
}

test "formatUsageCompressed" {
    var alloc: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer alloc.deinit();
    const writer = &alloc.writer;

    var arena_impl = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_impl.deinit();

    try formatUsageCompressed(writer, "hello\x00world\x00", arena_impl.allocator());
    try std.testing.expect(std.mem.indexOf(u8, alloc.written(), "#define UNPACKED_USAGE_LENGTH 12") != null);
    try std.testing.expect(std.mem.indexOf(u8, alloc.written(), "#define PACKED_USAGE \\") != null);
}
