const std = @import("std");
const KConfig = @import("KConfig.zig");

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
    const kconfig_in_path = args[3];
    const kconfig_zon_path = args[4];
    const input_base = args[5];
    const inpaths = args[6..];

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

    const kconfig_in_fd = try cwd.createFile(io, kconfig_in_path, .{});
    defer kconfig_in_fd.close(io);
    var kconfig_in_buf: [4096]u8 = undefined;
    var kconfig_in_w = kconfig_in_fd.writer(io, &kconfig_in_buf);
    const kconfig_in = &kconfig_in_w.interface;

    const kconfig_zon_fd = try cwd.createFile(io, kconfig_zon_path, .{});
    defer kconfig_zon_fd.close(io);
    var kconfig_zon_buf: [4096]u8 = undefined;
    var kconfig_zon_w = kconfig_zon_fd.writer(io, &kconfig_zon_buf);
    const kconfig_zon = &kconfig_zon_w.interface;

    var config: KConfig.Wip = .{
        .gpa = arena,
    };

    {
        const basedir = try cwd.openDir(io, input_base, .{});
        defer basedir.close(io);
        const inf = try basedir.readFileAlloc(io, "Config.in", arena, .unlimited);
        try kconfig_in.print("\n# file: {s} \n", .{"Config.in"});
        try kconfig_in.writeAll(inf);
        try config.feedstr(inf);
    }

    for (inpaths) |inp| {
        const indir = try cwd.openDir(io, inp, .{ .iterate = true });
        defer indir.close(io);
        const input_dir_stripped = if (std.mem.startsWith(u8, inp, input_base))
            inp[@min(input_base.len + std.fs.path.sep_str.len, inp.len)..]
        else
            inp;

        var config_suffix: ?[]const u8 = null;
        cf_src: {
            const inf = indir.readFileAlloc(io, "Config.src", arena, .unlimited) catch |err| switch (err) {
                error.FileNotFound => break :cf_src,
                else => return err,
            };

            try kconfig_in.print("\n# file: {s}/{s} \n", .{ input_dir_stripped, "Config.src" });
            if (std.mem.find(u8, inf, "\nINSERT\n")) |pos| {
                try kconfig_in.print("{s}", .{inf[0 .. pos + 1]});
                try config.feedstr(inf[0 .. pos + 1]);
                config_suffix = inf[pos + "\nINSERT\n".len ..];
            } else {
                try kconfig_in.writeAll(inf);
                try config.feedstr(inf);
            }
            break :cf_src;
        }

        var dir_iter = indir.iterate();
        while (try dir_iter.next(io)) |entry| {
            if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
            var first_config_line_in_file: bool = true;

            const inf = try indir.readFileAlloc(io, entry.name, gpa, .unlimited);
            defer gpa.free(inf);
            var iter = std.mem.splitAny(u8, inf, "\n\r");
            while (iter.next()) |line| {
                if (std.mem.startsWith(u8, line, "//applet:")) {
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
                if (std.mem.startsWith(u8, line, "//config:")) {
                    if (first_config_line_in_file) {
                        try kconfig_in.print("\n# file: {s}/{s} \n", .{ input_dir_stripped, entry.name });
                        first_config_line_in_file = false;
                    }
                    const config_line = line["//config:".len..];
                    try kconfig_in.print("{s}\n", .{config_line});
                    try config.feedstr(config_line);
                }
            }
        }

        if (config_suffix) |suffix| {
            try kconfig_in.print("{s}", .{suffix});
            try config.feedstr(suffix);
        }
    }

    try config.finish();
    try kconfig_zon.print("{f}\n", .{struct {
        cfg: KConfig,
        pub fn format(self: @This(), w: *std.Io.Writer) !void {
            try std.zon.stringify.serialize(self.cfg, .{
                .emit_default_optional_fields = false,
            }, w);
        }
    }{
        .cfg = config.config(),
    }});

    try applets_h.flush();
    try autoconf_if.flush();
    try kconfig_in.flush();
    try kconfig_zon.flush();
}
