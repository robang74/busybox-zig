const std = @import("std");
const libbb = @import("libbb");

pub fn main() !void {
    std.debug.print("Hello from Zig linked against libbb!\n\n", .{});

    // 1. Calling bb_basename from translated libbb
    const sample_path: [:0]const u8 = "/var/log/busybox/messages.log";
    const base = libbb.bb_basename(sample_path.ptr);
    std.debug.print("bb_basename(\"{s}\") = \"{s}\"\n\n", .{ sample_path, std.mem.span(base) });

    // 2. Calling make_human_readable_str from translated libbb
    const sizes: []const c_ulonglong = &.{ 1024, 1048576, 1048576 * 50, 1073741824 * 3 };
    for (sizes) |sz| {
        const readable = libbb.make_human_readable_str(sz, 1, 0);
        std.debug.print("make_human_readable_str({d}) = \"{s}\"\n", .{ sz, std.mem.span(readable) });
    }
    std.debug.print("\n", .{});

    // 3. Calling echo_main from translated libbb
    std.debug.print("Calling echo_main from translated C module:\n  > ", .{});
    var echo_args = [_][*c]u8{
        @constCast("echo"),
        @constCast("Hello from BusyBox echo_main in Zig!"),
        null,
    };

    // BusyBox applets expect bb_errno and applet_name to be initialized:
    const errno_ptr: *[*c]c_int = @constCast(&libbb.bb_errno);
    errno_ptr.* = std.c._errno();
    libbb.applet_name = "echo";
    const ret = libbb.echo_main(echo_args.len - 1, &echo_args);
    std.debug.print("  (exit code: {d})\n", .{ret});
}
