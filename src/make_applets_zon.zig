//! Extracts enabled applet names from `applet_tables.h` into a `.zon` file (`[]const []const u8`).

const std = @import("std");

const usage =
    \\usage: make_applets_zon --input=<applet_tables_h_filepath> --output=<output_filepath>
    \\
;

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

    const input_bytes = try cwd.readFileAlloc(io, input_path.?, arena, .unlimited);

    const output_fd = try cwd.createFile(io, output_path.?, .{});
    defer output_fd.close(io);
    var output_buf: [4096]u8 = undefined;
    var output_w = output_fd.writer(io, &output_buf);
    const output = &output_w.interface;

    try extractAppletNames(arena, output, input_bytes);
    try output.flush();
}

pub fn extractAppletNames(arena: std.mem.Allocator, output: *std.Io.Writer, applet_tables_h: []const u8) !void {
    var applets: std.ArrayList([]const u8) = .empty;
    var in_applet_names = false;
    var lines = std.mem.splitScalar(u8, applet_tables_h, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (!in_applet_names) {
            if (std.mem.startsWith(u8, line, "const char applet_names[]")) {
                in_applet_names = true;
            }
            continue;
        }
        if (std.mem.startsWith(u8, line, ";")) break;
        if (line.len > 0 and line[0] == '"') {
            if (std.mem.indexOfScalarPos(u8, line, 1, '"')) |end_quote| {
                const name = line[1..end_quote];
                if (name.len > 0) {
                    try applets.append(arena, name);
                }
            }
        }
    }
    try std.zon.stringify.serialize(applets.items, .{}, output);
}

test "extractAppletNames serializes applet_names to ZON" {
    const sample =
        \\const char applet_names[] ALIGN1 = ""
        \\"[" "\0"
        \\"[[" "\0"
        \\"echo" "\0"
        \\"sh" "\0"
        \\;
        \\
    ;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var alloc: std.Io.Writer.Allocating = .init(arena.allocator());
    try extractAppletNames(arena.allocator(), &alloc.writer, sample);
    const written = try arena.allocator().dupeSentinel(u8, alloc.written(), 0);
    var diag: std.zon.parse.Diagnostics = undefined;
    const parsed = try std.zon.parse.fromSlice([]const []const u8, .{
        .source = written,
        .gpa = arena.allocator(),
        .arena = arena.allocator(),
        .diagnostics = &diag,
    });
    try std.testing.expectEqual(@as(usize, 4), parsed.len);
    try std.testing.expectEqualStrings("[", parsed[0]);
    try std.testing.expectEqualStrings("[[", parsed[1]);
    try std.testing.expectEqualStrings("echo", parsed[2]);
    try std.testing.expectEqualStrings("sh", parsed[3]);
}
