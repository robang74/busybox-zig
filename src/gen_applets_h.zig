const std = @import("std");

const usage =
    \\usage: gen_applet_sh <output_filepath> [<input> <value>]
    \\
    \\reads a <template_filename> and a list of pairs of
    \\<key_name> and <value>,
    \\then replaces every occurrence of <key_name> in the template
    \\with:
    \\- if value starts with "f:", read the file at the following path
    \\- if it starts with b: use the following bytes literally
    \\- otherwise error out
    \\
;

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const cwd = std.Io.Dir.cwd();

    if (args.len <= 3) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("not enough arguments. exected 3 or more, got {d}", .{args.len});
        std.process.exit(1);
    }

    const outpath = args[1];
    const inpaths = args[2..];

    const outfile = try cwd.createFile(io, outpath, .{});
    defer outfile.close(io);
    var outbuf: [4096]u8 = undefined;
    var outwriter = outfile.writer(io, &outbuf);
    const out = &outwriter.interface;

    var total_count_files: usize = 0;
    for (inpaths) |inp| {
        const indir = try cwd.openDir(io, inp, .{ .iterate = true });
        defer indir.close(io);
        var dir_iter = indir.iterate();
        var dir_count_files: usize = 0;
        while (try dir_iter.next(io)) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
            const inf = try indir.readFileAlloc(io, entry.name, gpa, .unlimited);
            defer gpa.free(inf);
            var iter = std.mem.splitAny(u8, inf, "\n\r");
            var file_counted: bool = false;
            while (iter.next()) |line| {
                if (std.mem.startsWith(u8, line, "//applet:")) {
                    if (!file_counted) {
                        file_counted = true;
                        dir_count_files += 1;
                        total_count_files += 1;
                    }
                    try out.print("/* {s}/{s} */\n", .{ inp, entry.name });
                    try out.print("{s}\n", .{line["//applet:".len..]});
                }
            }
        }
        try out.print("/* {s} files: {d} */\n", .{ inp, dir_count_files });
    }
    try out.print("/* total files: {d} */\n", .{total_count_files});
    try out.flush();
}
