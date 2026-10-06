const std = @import("std");

const usage =
    \\usage: template_file_contents --template=<template_filepath> --output=<output_filepath> [--file=<key>=<filepath>] [--bytes=<key>=<bytes>]
    \\
    \\reads a template file and replaces occurrences of <key> with:
    \\- for --file=<key>=<filepath>: the contents of the file at <filepath>
    \\- for --bytes=<key>=<bytes>: the literal bytes <bytes>
    \\
;

pub const Replacement = struct {
    key: []const u8,
    val: []const u8,
    used: usize = 0,
};

pub const ParsedArg = union(enum) {
    template: []const u8,
    output: []const u8,
    help,
    file: struct {
        key: []const u8,
        path: []const u8,
    },
    bytes: struct {
        key: []const u8,
        val: []const u8,
    },
};

pub fn parseArg(arg: []const u8) !ParsedArg {
    if (std.mem.startsWith(u8, arg, "--template=")) {
        return .{ .template = arg["--template=".len..] };
    } else if (std.mem.startsWith(u8, arg, "--output=")) {
        return .{ .output = arg["--output=".len..] };
    } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
        return .help;
    } else if (std.mem.startsWith(u8, arg, "--file=")) {
        const rest = arg["--file=".len..];
        if (std.mem.indexOfScalar(u8, rest, '=')) |eq| {
            return .{
                .file = .{
                    .key = rest[0..eq],
                    .path = rest[eq + 1 ..],
                },
            };
        }
        return error.InvalidArg;
    } else if (std.mem.startsWith(u8, arg, "--bytes=")) {
        const rest = arg["--bytes=".len..];
        if (std.mem.indexOfScalar(u8, rest, '=')) |eq| {
            return .{
                .bytes = .{
                    .key = rest[0..eq],
                    .val = rest[eq + 1 ..],
                },
            };
        }
        return error.InvalidArg;
    } else {
        return error.UnrecognizedArg;
    }
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const cwd = std.Io.Dir.cwd();

    var template_path: ?[]const u8 = null;
    var output_path: ?[]const u8 = null;
    var replacements: std.ArrayList(Replacement) = .empty;
    defer {
        for (replacements.items) |r| {
            gpa.free(r.key);
            gpa.free(r.val);
        }
        replacements.deinit(gpa);
    }

    for (args[1..]) |arg| {
        const parsed = parseArg(arg) catch |err| switch (err) {
            error.InvalidArg => {
                std.log.err("invalid argument format: {s}", .{arg});
                return err;
            },
            error.UnrecognizedArg => {
                std.log.err("unrecognized argument: {s}", .{arg});
                try std.Io.File.stdout().writeStreamingAll(io, usage);
                std.process.exit(1);
            },
        };

        switch (parsed) {
            .template => |t| template_path = t,
            .output => |o| output_path = o,
            .help => {
                try std.Io.File.stdout().writeStreamingAll(io, usage);
                return;
            },
            .file => |f| {
                const content = try cwd.readFileAlloc(io, f.path, gpa, .unlimited);
                try replacements.append(gpa, .{
                    .key = try gpa.dupe(u8, f.key),
                    .val = content,
                });
            },
            .bytes => |b| {
                try replacements.append(gpa, .{
                    .key = try gpa.dupe(u8, b.key),
                    .val = try gpa.dupe(u8, b.val),
                });
            },
        }
    }

    if (template_path == null or output_path == null) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        if (template_path == null) std.log.err("missing required option: --template=<path>", .{});
        if (output_path == null) std.log.err("missing required option: --output=<path>", .{});
        std.process.exit(1);
    }

    const infile = try cwd.readFileAlloc(io, template_path.?, gpa, .unlimited);
    defer gpa.free(infile);

    const clean_infile = try sanitizeLineContinuations(gpa, infile);
    defer gpa.free(clean_infile);

    const outfile = try cwd.createFile(io, output_path.?, .{});
    defer outfile.close(io);

    var outbuf: [4096]u8 = undefined;
    var output = outfile.writer(io, &outbuf);
    defer output.interface.flush() catch unreachable;
    const writer = &output.interface;

    try renderTemplate(writer, clean_infile, replacements.items);

    var found_unused = false;
    for (replacements.items) |rep| {
        if (rep.used == 0) {
            found_unused = true;
            std.log.err("unused template replacement: '{s}'", .{rep.key});
        }
    }
    if (found_unused) std.process.exit(1);
}

pub fn renderTemplate(
    writer: anytype,
    template_text: []const u8,
    replacements: []Replacement,
) !void {
    var in_pos: usize = 0;
    while (in_pos < template_text.len) {
        const rest = template_text[in_pos..];
        var key_pos: usize = std.math.maxInt(usize);
        var found_idx: ?usize = null;

        for (replacements, 0..) |rep, idx| {
            if (std.mem.find(u8, rest, rep.key)) |kpos| {
                if (kpos < key_pos) {
                    key_pos = kpos;
                    found_idx = idx;
                }
            }
        }

        if (found_idx) |idx| {
            try writer.writeAll(rest[0..key_pos]);
            try writer.writeAll(replacements[idx].val);
            in_pos += key_pos + replacements[idx].key.len;
            replacements[idx].used += 1;
        } else {
            try writer.writeAll(rest);
            in_pos = template_text.len;
        }
    }
}

/// Sanitizes broken line continuations: removes trailing spaces and tabs between a backslash and a newline.
pub fn sanitizeLineContinuations(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var sanitized = std.ArrayList(u8).empty;
    errdefer sanitized.deinit(allocator);
    var s_i: usize = 0;
    while (s_i < input.len) {
        if (input[s_i] == '\\') {
            var s_j = s_i + 1;
            while (s_j < input.len and (input[s_j] == ' ' or input[s_j] == '\t')) : (s_j += 1) {}
            if (s_j < input.len and (input[s_j] == '\n' or input[s_j] == '\r')) {
                try sanitized.append(allocator, '\\');
                s_i = s_j;
                continue;
            }
        }
        try sanitized.append(allocator, input[s_i]);
        s_i += 1;
    }
    return sanitized.toOwnedSlice(allocator);
}

test "sanitizeLineContinuations removes trailing whitespace after backslashes" {
    const input = "line 1 \\\nline 2 \\  \nline 3 \\\r\nline 4\n";
    const clean = try sanitizeLineContinuations(std.testing.allocator, input);
    defer std.testing.allocator.free(clean);
    try std.testing.expectEqualStrings("line 1 \\\nline 2 \\\nline 3 \\\r\nline 4\n", clean);
}

test "renderTemplate replaces template keys" {
    const TestWriter = struct {
        list: std.ArrayList(u8) = .empty,
        allocator: std.mem.Allocator,

        pub fn writeAll(self: *@This(), bytes: []const u8) !void {
            try self.list.appendSlice(self.allocator, bytes);
        }
    };

    var reps = [_]Replacement{
        .{ .key = "NAME", .val = "world" },
        .{ .key = "GREET", .val = "hello" },
    };
    var tw = TestWriter{ .allocator = std.testing.allocator };
    defer tw.list.deinit(std.testing.allocator);

    try renderTemplate(&tw, "GREET, NAME! GREET again.", &reps);
    try std.testing.expectEqualStrings("hello, world! hello again.", tw.list.items);
    try std.testing.expectEqual(@as(usize, 1), reps[0].used);
    try std.testing.expectEqual(@as(usize, 2), reps[1].used);
}

test "parseArg parses template, output, file, bytes, and flags" {
    const t_arg = try parseArg("--template=path/to/template.in");
    try std.testing.expectEqualStrings("path/to/template.in", t_arg.template);

    const o_arg = try parseArg("--output=path/to/output.out");
    try std.testing.expectEqualStrings("path/to/output.out", o_arg.output);

    const f_arg = try parseArg("--file=CONFIG_H=include/autoconf.h");
    try std.testing.expectEqualStrings("CONFIG_H", f_arg.file.key);
    try std.testing.expectEqualStrings("include/autoconf.h", f_arg.file.path);

    const b_arg = try parseArg("--bytes=VERSION=1.38.0");
    try std.testing.expectEqualStrings("VERSION", b_arg.bytes.key);
    try std.testing.expectEqualStrings("1.38.0", b_arg.bytes.val);

    const b_empty = try parseArg("--bytes=EXTRA=");
    try std.testing.expectEqualStrings("EXTRA", b_empty.bytes.key);
    try std.testing.expectEqualStrings("", b_empty.bytes.val);

    const h_short = try parseArg("-h");
    try std.testing.expect(h_short == .help);

    const h_long = try parseArg("--help");
    try std.testing.expect(h_long == .help);

    try std.testing.expectError(error.InvalidArg, parseArg("--file=NO_EQUAL"));
    try std.testing.expectError(error.InvalidArg, parseArg("--bytes=NO_EQUAL"));
    try std.testing.expectError(error.UnrecognizedArg, parseArg("--unknown=123"));
}
