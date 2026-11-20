const std = @import("std");
const oci = @import("oci");

const usage =
    \\usage: make_symlinks <applets_zon_filepath> <output_symlinks_zon_filepath>
    \\
;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        return error.InvalidArgs;
    }

    const input_path = args[1];
    const output_path = args[2];

    const cwd = std.Io.Dir.cwd();
    const applets_bytes = try cwd.readFileAllocOptions(io, input_path, arena, .unlimited, .@"1", 0);
    var diag: std.zon.parse.Diagnostics = undefined;
    const applets = try std.zon.parse.fromSlice([]const []const u8, .{
        .source = applets_bytes,
        .gpa = arena,
        .arena = arena,
        .diagnostics = &diag,
    });

    var links: std.ArrayList(oci.build.Layer.Symlink) = .empty;
    for (applets) |applet| {
        try links.append(arena, .{
            .src = "busybox",
            .dst = try std.fmt.allocPrint(arena, "bin/{s}", .{applet}),
        });
        try links.append(arena, .{
            .src = "busybox",
            .dst = try std.fmt.allocPrint(arena, "sbin/{s}", .{applet}),
        });
        try links.append(arena, .{
            .src = "/bin/busybox",
            .dst = try std.fmt.allocPrint(arena, "usr/bin/{s}", .{applet}),
        });
    }

    const out_file = try cwd.createFile(io, output_path, .{});
    defer out_file.close(io);
    var out_buf: [4096]u8 = undefined;
    var out_w = out_file.writer(io, &out_buf);
    const symlink_file: oci.build.Layer.SymlinkFile = links.items;
    try std.zon.stringify.serialize(symlink_file, .{}, &out_w.interface);
    try out_w.interface.flush();
}
