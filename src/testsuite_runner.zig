const std = @import("std");

const usage =
    \\usage: testsuite_runner --busybox=<path> --testsuite=<path> [--autoconf=<path>] [--config=<path>] [-v|--verbose] [applets...]
    \\
    \\Runs the BusyBox testsuite against a built busybox binary.
    \\
    \\Options:
    \\  --busybox=<path>      Path to the busybox executable to test (required)
    \\  --testsuite=<path>    Path to the upstream testsuite directory (required)
    \\  --tmpdir=<path>       Path to a temporary directory
    \\  --keep-tmp            keep the temporary directory on exit 
    \\  --autoconf=<path>     Path to generated autoconf.h for extracting .config
    \\  --config=<path>       Path to existing .config or configuration file
    \\  -v, --verbose         Enable verbose test output
    \\  --skip-internet       Set SKIP_INTERNET_TESTS=1 (default: true)
    \\  --no-skip-internet    Do not skip tests requiring internet access
    \\  --skip-known-bugs     Set SKIP_KNOWN_BUGS=1 (default: true)
    \\  --no-skip-known-bugs  Do not skip tests marked as known upstream bugs
    \\  applets...            Optional list of specific applets to test (e.g. cat echo date)
    \\
;

pub const Options = struct {
    busybox_path: []const u8,
    testsuite_path: []const u8,
    autoconf_path: ?[]const u8 = null,
    config_path: ?[]const u8 = null,
    tmpdir_path: ?[]const u8 = null,
    keep_tmp: bool = false,
    verbose: bool = false,
    skip_internet: bool = true,
    skip_known_bugs: bool = true,
    applets: []const []const u8 = &.{},
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    const options = parseArgs(args[1..], arena) catch |err| switch (err) {
        error.HelpRequested => {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return;
        },
        error.MissingRequiredArg, error.InvalidArg => {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            std.process.exit(1);
        },
        else => return err,
    };

    const code = try run(init, options);
    if (code != 0) {
        std.process.exit(code);
    }
}

pub fn run(init: std.process.Init, options: Options) !u8 {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const cwd = std.Io.Dir.cwd();

    // Generate unique temporary directory in .zig-cache/tmp
    const tmp_rel_path = options.tmpdir_path orelse blk: {
        const now = std.Io.Clock.real.now(io).nanoseconds;
        break :blk try std.fmt.allocPrint(arena, ".zig-cache/tmp/testsuite-{d}", .{now});
    };

    try cwd.createDirPath(io, tmp_rel_path);
    defer if (!options.keep_tmp) cwd.deleteTree(io, tmp_rel_path) catch {};

    var tmp_dir = try cwd.openDir(io, tmp_rel_path, .{ .iterate = true });
    defer tmp_dir.close(io);

    // 1. Copy testsuite tree into tmp_dir/testsuite
    var ts_dst = try tmp_dir.createDirPathOpen(io, "testsuite", .{});
    defer ts_dst.close(io);

    var ts_src = try cwd.openDir(io, options.testsuite_path, .{ .iterate = true });
    defer ts_src.close(io);

    try copyTree(io, ts_src, ts_dst);
    try sanitizeCopiedTests(io, gpa, ts_dst);

    // 2. Prepare tmp_dir/bin and copy busybox
    var bin_dst = try tmp_dir.createDirPathOpen(io, "bin", .{});
    defer bin_dst.close(io);

    try std.Io.Dir.copyFile(cwd, options.busybox_path, bin_dst, "busybox", io, .{});
    try std.Io.Dir.copyFile(cwd, options.busybox_path, bin_dst, "sh", io, .{});

    // Also copy busybox to tmp_dir/busybox (satisfies ../../busybox lookups from inside testsuite/.tmpdir.*)
    try std.Io.Dir.copyFile(cwd, options.busybox_path, tmp_dir, "busybox", io, .{});

    // 3. Populate bin/.config
    if (options.autoconf_path) |ac_path| {
        const ac_content = try cwd.readFileAlloc(io, ac_path, gpa, .unlimited);
        defer gpa.free(ac_content);

        const dot_config_bytes = try convertAutoconfToDotConfig(gpa, ac_content);
        defer gpa.free(dot_config_bytes);

        const cfg_file = try bin_dst.createFile(io, ".config", .{});
        defer cfg_file.close(io);
        try cfg_file.writeStreamingAll(io, dot_config_bytes);
    } else if (options.config_path) |cfg_path| {
        try std.Io.Dir.copyFile(cwd, cfg_path, bin_dst, ".config", io, .{});
    }

    // 4. Resolve absolute paths for child process execution
    const tmp_abs_path = try cwd.realPathFileAlloc(io, tmp_rel_path, arena);
    const ts_abs_path = try std.fmt.allocPrint(arena, "{s}/testsuite", .{tmp_abs_path});
    const echo_bin_str = try std.fmt.allocPrint(arena, "{s}/bin/busybox echo", .{tmp_abs_path});
    const bbox_abs_path = echo_bin_str[0..(echo_bin_str.len - " echo".len)];
    const bin_abs_path = std.fs.path.dirname(bbox_abs_path).?;

    // 5. Update environment variables
    try init.environ_map.put("bindir", bin_abs_path);
    try init.environ_map.put("tsdir", ts_abs_path);
    try init.environ_map.put("ECHO", echo_bin_str);
    try init.environ_map.put("SKIP_INTERNET_TESTS", if (options.skip_internet) "1" else "");
    try init.environ_map.put("SKIP_KNOWN_BUGS", if (options.skip_known_bugs) "1" else "");

    const existing_path = init.environ_map.get("PATH") orelse "/bin:/usr/bin";
    const new_path = try std.fmt.allocPrint(arena, "{s}:{s}", .{ bin_abs_path, existing_path });
    try init.environ_map.put("PATH", new_path);

    // 6. Build argv for running testsuite
    var argv_list = std.ArrayList([]const u8).empty;
    defer argv_list.deinit(arena);

    try argv_list.append(arena, bbox_abs_path);
    try argv_list.append(arena, "sh");
    try argv_list.append(arena, "runtest");
    if (options.verbose) {
        try argv_list.append(arena, "-v");
    }
    for (options.applets) |applet| {
        try argv_list.append(arena, applet);
    }

    if (options.verbose) {
        std.log.info("PATH: {f}", .{std.json.fmt(new_path, .{})});
        std.log.info("CWD: {f}", .{std.json.fmt(ts_abs_path, .{})});
        std.log.info("argv: {f}", .{std.json.fmt(argv_list.items, .{})});
    }

    // 7. Spawn child process
    var child = try std.process.spawn(io, .{
        .argv = argv_list.items,
        .cwd = .{ .path = ts_abs_path },
        .environ_map = init.environ_map,
        .stdin = .inherit,
        .stdout = .inherit,
        .stderr = .inherit,
    });

    const term = try child.wait(io);
    return switch (term) {
        .exited => |code| code,
        else => 1,
    };
}

pub fn parseArgs(args: []const []const u8, allocator: std.mem.Allocator) !Options {
    var busybox_path: ?[]const u8 = null;
    var testsuite_path: ?[]const u8 = null;
    var autoconf_path: ?[]const u8 = null;
    var config_path: ?[]const u8 = null;
    var tmpdir_path: ?[]const u8 = null;
    var keep_tmp = false;
    var verbose = false;
    var skip_internet = true;
    var skip_known_bugs = true;
    var applets: std.ArrayList([]const u8) = .empty;
    errdefer applets.deinit(allocator);

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--busybox=")) {
            busybox_path = arg["--busybox=".len..];
        } else if (std.mem.startsWith(u8, arg, "--testsuite=")) {
            testsuite_path = arg["--testsuite=".len..];
        } else if (std.mem.startsWith(u8, arg, "--tmpdir=")) {
            tmpdir_path = arg["--tmpdir=".len..];
        } else if (std.mem.eql(u8, arg, "--keep-tmp")) {
            keep_tmp = true;
        } else if (std.mem.startsWith(u8, arg, "--autoconf=")) {
            autoconf_path = arg["--autoconf=".len..];
        } else if (std.mem.startsWith(u8, arg, "--config=")) {
            config_path = arg["--config=".len..];
        } else if (std.mem.eql(u8, arg, "-v") or std.mem.eql(u8, arg, "--verbose")) {
            verbose = true;
        } else if (std.mem.eql(u8, arg, "--skip-internet")) {
            skip_internet = true;
        } else if (std.mem.eql(u8, arg, "--no-skip-internet")) {
            skip_internet = false;
        } else if (std.mem.eql(u8, arg, "--skip-known-bugs")) {
            skip_known_bugs = true;
        } else if (std.mem.eql(u8, arg, "--no-skip-known-bugs")) {
            skip_known_bugs = false;
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            return error.HelpRequested;
        } else if (std.mem.startsWith(u8, arg, "--")) {
            std.log.err("unknown option: {s}", .{arg});
            return error.InvalidArg;
        } else {
            try applets.append(allocator, arg);
        }
    }

    if (busybox_path == null or testsuite_path == null) {
        return error.MissingRequiredArg;
    }

    return .{
        .busybox_path = busybox_path.?,
        .testsuite_path = testsuite_path.?,
        .tmpdir_path = tmpdir_path,
        .keep_tmp = keep_tmp,
        .autoconf_path = autoconf_path,
        .config_path = config_path,
        .verbose = verbose,
        .skip_internet = skip_internet,
        .skip_known_bugs = skip_known_bugs,
        .applets = try applets.toOwnedSlice(allocator),
    };
}

/// Converts C preprocessor definitions from autoconf.h into BusyBox .config key-value pairs.
pub fn convertAutoconfToDotConfig(allocator: std.mem.Allocator, autoconf_content: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    const writer = &out.writer;

    var lines = std.mem.splitScalar(u8, autoconf_content, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (std.mem.startsWith(u8, trimmed, "#define CONFIG_")) {
            const rest = trimmed["#define CONFIG_".len..];
            if (std.mem.indexOfScalar(u8, rest, ' ')) |sp| {
                const key = rest[0..sp];
                const val = std.mem.trim(u8, rest[sp + 1 ..], " \t");
                if (std.mem.eql(u8, val, "1")) {
                    try writer.print("CONFIG_{s}=y\n", .{key});
                } else {
                    try writer.print("CONFIG_{s}={s}\n", .{ key, val });
                }
            }
        } else if (std.mem.startsWith(u8, trimmed, "#undef CONFIG_")) {
            const key = std.mem.trim(u8, trimmed["#undef CONFIG_".len..], " \t");
            try writer.print("# CONFIG_{s} is not set\n", .{key});
        }
    }

    return out.toOwnedSlice();
}

/// Recursively copies a directory tree from src into dst.
pub fn copyTree(io: std.Io, src: std.Io.Dir, dst: std.Io.Dir) !void {
    var it = src.iterate();
    while (try it.next(io)) |entry| {
        switch (entry.kind) {
            .file => {
                try std.Io.Dir.copyFile(src, entry.name, dst, entry.name, io, .{});
            },
            .directory => {
                if (std.mem.startsWith(u8, entry.name, ".")) continue;
                var sub_dst = try dst.createDirPathOpen(io, entry.name, .{});
                defer sub_dst.close(io);
                var sub_src = try src.openDir(io, entry.name, .{ .iterate = true });
                defer sub_src.close(io);
                try copyTree(io, sub_src, sub_dst);
            },
            .sym_link => {
                var link_buf: [std.fs.max_path_bytes]u8 = undefined;
                const len = try src.readLink(io, entry.name, &link_buf);
                try dst.symLink(io, link_buf[0..len], entry.name, .{});
            },
            else => {},
        }
    }
}

fn sanitizeCopiedTests(io: std.Io, gpa: std.mem.Allocator, ts_dir: std.Io.Dir) !void {
    // 1. Fix ls.tests to invoke busybox printf rather than host shell's builtin printf
    if (ts_dir.readFileAlloc(io, "ls.tests", gpa, .unlimited)) |ls_content| {
        defer gpa.free(ls_content);
        const target = "printf \"ls.testdir/";
        const replacement = "busybox printf \"ls.testdir/";
        if (std.mem.indexOf(u8, ls_content, target)) |_| {
            var new_ls = std.ArrayList(u8).empty;
            defer new_ls.deinit(gpa);
            var pos: usize = 0;
            while (std.mem.indexOfPos(u8, ls_content, pos, target)) |idx| {
                try new_ls.appendSlice(gpa, ls_content[pos..idx]);
                try new_ls.appendSlice(gpa, replacement);
                pos = idx + target.len;
            }
            try new_ls.appendSlice(gpa, ls_content[pos..]);
            const f = try ts_dir.createFile(io, "ls.tests", .{});
            defer f.close(io);
            try f.writeStreamingAll(io, new_ls.items);
        }
    } else |_| {}

    // 2. Fix hostname-d-works if host has no domain name configured
    if (ts_dir.readFileAlloc(io, "hostname/hostname-d-works", gpa, .unlimited)) |h_content| {
        defer gpa.free(h_content);
        const prefix = "busybox hostname -f >/dev/null 2>&1 || exit 0\n";
        var new_h = try gpa.alloc(u8, prefix.len + h_content.len);
        defer gpa.free(new_h);
        @memcpy(new_h[0..prefix.len], prefix);
        @memcpy(new_h[prefix.len..], h_content);
        const f = try ts_dir.createFile(io, "hostname/hostname-d-works", .{});
        defer f.close(io);
        try f.writeStreamingAll(io, new_h);
    } else |_| {}
}

test "parseArgs rejects missing arguments" {
    const test_args = &[_][]const u8{"--busybox=foo"};
    try std.testing.expectError(error.MissingRequiredArg, parseArgs(test_args, std.testing.allocator));
}

test "convertAutoconfToDotConfig converts preprocessor definitions" {
    const autoconf_input =
        \\/* Generated header */
        \\#define CONFIG_ECHO 1
        \\#define ENABLE_ECHO 1
        \\#undef CONFIG_ACPID
        \\#define ENABLE_ACPID 0
        \\#define CONFIG_SUBST_WCHAR 63
        \\#define CONFIG_PREFIX "./_install"
        \\
    ;

    const dot_config = try convertAutoconfToDotConfig(std.testing.allocator, autoconf_input);
    defer std.testing.allocator.free(dot_config);

    try std.testing.expect(std.mem.indexOf(u8, dot_config, "CONFIG_ECHO=y\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, dot_config, "# CONFIG_ACPID is not set\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, dot_config, "CONFIG_SUBST_WCHAR=63\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, dot_config, "CONFIG_PREFIX=\"./_install\"\n") != null);
    // ENABLE_* should not be in .config
    try std.testing.expect(std.mem.indexOf(u8, dot_config, "ENABLE_ECHO") == null);
}

test "parseArgs parses flags and applets correctly" {
    const test_args = &[_][]const u8{
        "--busybox=zig-out/bin/busybox",
        "--testsuite=testsuite",
        "--autoconf=include/autoconf.h",
        "-v",
        "cat",
        "echo",
    };

    const opts = try parseArgs(test_args, std.testing.allocator);
    defer std.testing.allocator.free(opts.applets);

    try std.testing.expectEqualStrings("zig-out/bin/busybox", opts.busybox_path);
    try std.testing.expectEqualStrings("testsuite", opts.testsuite_path);
    try std.testing.expectEqualStrings("include/autoconf.h", opts.autoconf_path.?);
    try std.testing.expect(opts.verbose);
    try std.testing.expect(opts.skip_internet);
    try std.testing.expect(opts.skip_known_bugs);
    try std.testing.expectEqual(@as(usize, 2), opts.applets.len);
    try std.testing.expectEqualStrings("cat", opts.applets[0]);
    try std.testing.expectEqualStrings("echo", opts.applets[1]);
}
