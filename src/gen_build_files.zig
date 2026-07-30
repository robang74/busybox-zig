const std = @import("std");

const usage =
    \\usage: gen_applet_sh <output_filepath> <input_base_path> [<input> <value>]
    \\
;

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const cwd = std.Io.Dir.cwd();

    if (args.len <= 4) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("not enough arguments. exected 3 or more, got {d}", .{args.len});
        std.process.exit(1);
    }

    const applets_h_path = args[1];
    const autoconf_if_path = args[2];
    const input_base = args[3];
    const inpaths = args[4..];

    const applets_h_fd = try cwd.createFile(io, applets_h_path, .{});
    defer applets_h_fd.close(io);
    var applets_h_buf: [4096]u8 = undefined;
    var applets_h_w = applets_h_fd.writer(io, &applets_h_buf);
    const applets_h = &applets_h_w.interface;

    const autoconf_if_fd = try cwd.createFile(io, autoconf_if_path, .{});
    defer autoconf_if_fd.close(io);
    var autoconf_if_buf: [4096]u8 = undefined;
    var autoconf_if_w = autoconf_if_fd.writer(io, &autoconf_if_buf);
    const autoconf_if = &autoconf_if_w.interface;

    var total_count_files: usize = 0;
    for (inpaths) |inp| {
        const indir = try cwd.openDir(io, inp, .{ .iterate = true });
        defer indir.close(io);
        var dir_iter = indir.iterate();
        var dir_count_files: usize = 0;
        const input_dir_stripped = if (std.mem.startsWith(u8, inp, input_base))
            inp[input_base.len + std.fs.path.sep_str.len ..]
        else
            inp;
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
                    try applets_h.print("/* {s}/{s} */\n", .{ input_dir_stripped, entry.name });
                    try applets_h.print("{s}\n", .{line["//applet:".len..]});

                    if (std.mem.startsWith(u8, line, "//applet:IF_")) {
                        const line_slice = line["//applet:IF_".len..];
                        if (std.mem.find(u8, line_slice, "(")) |ls_pos| {
                            const symbol_name = line_slice[0..ls_pos];
                            try autoconf_if.print("/* {s}/{s} {s} */\n", .{ input_dir_stripped, entry.name, symbol_name });
                            try autoconf_if.print(
                                "#define IF_{s}(...)\n#define IF_NOT_{s}(...) __VA_ARGS__\n",
                                .{ symbol_name, symbol_name },
                            );
                        }
                    }
                }
            }
        }
        try applets_h.print("/* {s} files: {d} */\n", .{ input_dir_stripped, dir_count_files });
    }
    try applets_h.print("/* total files: {d} */\n", .{total_count_files});
    try applets_h.flush();
    try autoconf_if.flush();
}
