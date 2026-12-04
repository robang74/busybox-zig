const std = @import("std");

const usage =
    \\usage: testsuite_runner --busybox=<path> --testsuite=<path> [--autoconf=<path>] [--config=<path>] [-v|--verbose] [--show=<settings>] [applets...]
    \\
    \\Runs the BusyBox testsuite against a built busybox binary.
    \\
    \\Options:
    \\  --busybox=<path>      Path to the busybox executable to test (required)
    \\  --lib=<path>          Path to the shared library (e.g. libbusybox.so)
    \\  --testsuite=<path>    Path to the upstream testsuite directory (required)
    \\  --tmpdir=<path>       Path to a temporary directory
    \\  --keep-tmp            Keep the temporary directory on exit 
    \\  --autoconf=<path>     Path to generated autoconf.h for extracting .config
    \\  --config=<path>       Path to existing .config or configuration file
    \\  -v, --verbose         Enable verbose test output
    \\  --skip-internet       Set SKIP_INTERNET_TESTS=1 (default: true)
    \\  --no-skip-internet    Do not skip tests requiring internet access
    \\  --skip-known-bugs     Set SKIP_KNOWN_BUGS=1 (default: true)
    \\  --no-skip-known-bugs  Do not skip tests marked as known upstream bugs
    \\  --show=<settings>     Filter displayed test statuses (comma-separated).
    \\                        Settings: [no-]passed, [no-]skipped, [no-]untested, [no-]failed,
    \\                        all, none, only-passed, only-skipped, only-untested, only-failed.
    \\                        (default: no-passed,skipped,untested,failed)
    \\  applets...            Optional list of specific applets to test (e.g. cat echo date)
    \\
;

pub const Options = struct {
    busybox_path: []const u8,
    lib_path: ?[]const u8 = null,
    testsuite_path: []const u8,
    autoconf_path: ?[]const u8 = null,
    config_path: ?[]const u8 = null,
    tmpdir_path: ?[]const u8 = null,
    keep_tmp: bool = false,
    verbose: bool = false,
    skip_internet: bool = true,
    skip_known_bugs: bool = true,
    show_passed: bool = false,
    show_skipped: bool = true,
    show_untested: bool = true,
    show_failed: bool = true,
    applets: []const []const u8 = &.{},

    pub fn shouldShowLine(self: Options, line: []const u8) bool {
        const trimmed = std.mem.trim(u8, line, " \t\r\n");
        if (std.mem.startsWith(u8, trimmed, "PASS:")) {
            return self.show_passed;
        } else if (std.mem.startsWith(u8, trimmed, "SKIPPED:")) {
            return self.show_skipped;
        } else if (std.mem.startsWith(u8, trimmed, "UNTESTED:")) {
            return self.show_untested;
        } else if (std.mem.startsWith(u8, trimmed, "FAIL:")) {
            return self.show_failed;
        }
        return true;
    }
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    return main_args(init, args[1..]);
}

pub fn main_args(init: std.process.Init, args: []const [:0]const u8) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    const options = parseArgs(args, arena) catch |err| switch (err) {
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

    if (options.lib_path) |lib_path| {
        try std.Io.Dir.copyFile(cwd, lib_path, bin_dst, std.fs.path.basename(lib_path), io, .{});
        try std.Io.Dir.copyFile(cwd, lib_path, tmp_dir, std.fs.path.basename(lib_path), io, .{});
    }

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
    const abs_tmp_path = try cwd.realPathFileAlloc(io, tmp_rel_path, arena);
    const abs_ts_path = try std.fmt.allocPrint(arena, "{s}/testsuite", .{abs_tmp_path});
    const abs_sh_bin = try std.fmt.allocPrint(arena, "{s}/bin/sh", .{abs_tmp_path});
    const echo_bin_str = try std.fmt.allocPrint(arena, "{s}/bin/busybox echo", .{abs_tmp_path});
    const abs_bin_path = std.fs.path.dirname(abs_sh_bin).?;

    // 5. Update environment variables
    try init.environ_map.put("bindir", abs_bin_path);
    try init.environ_map.put("tsdir", abs_ts_path);
    try init.environ_map.put("ECHO", echo_bin_str);
    try init.environ_map.put("SHELL", abs_sh_bin);
    try init.environ_map.put("SKIP_INTERNET_TESTS", if (options.skip_internet) "1" else "");
    try init.environ_map.put("SKIP_KNOWN_BUGS", if (options.skip_known_bugs) "1" else "");
    try init.environ_map.put("SKIP_MOUNT_MAND_TESTS", "1");

    const existing_path = init.environ_map.get("PATH") orelse "/bin:/usr/bin";
    const new_path = try std.fmt.allocPrint(arena, "{s}:{s}", .{ abs_bin_path, existing_path });
    try init.environ_map.put("PATH", new_path);

    // Clear host locale variables so LOCALE_SUPPORT=y tests run in the default C locale
    // while still allowing individual tests to set LANG=... explicitly.
    for ([_][]const u8{
        "LANG",
        "LANGUAGE",
        "LC_ALL",
        "LC_COLLATE",
        "LC_CTYPE",
        "LC_MESSAGES",
        "LC_MONETARY",
        "LC_NUMERIC",
        "LC_TIME",
        "LC_ADDRESS",
        "LC_IDENTIFICATION",
        "LC_MEASUREMENT",
        "LC_NAME",
        "LC_PAPER",
        "LC_TELEPHONE",
    }) |locale_var| {
        _ = init.environ_map.swapRemove(locale_var);
    }

    if (options.lib_path) |lib_path| {
        if (std.fs.path.dirname(lib_path)) |lib_dir| {
            if (cwd.realPathFileAlloc(io, lib_dir, arena)) |abs_lib_dir| {
                const existing_ld = init.environ_map.get("LD_LIBRARY_PATH");
                const new_ld = if (existing_ld) |curr|
                    try std.fmt.allocPrint(arena, "{s}:{s}:{s}", .{ abs_bin_path, abs_lib_dir, curr })
                else
                    try std.fmt.allocPrint(arena, "{s}:{s}", .{ abs_bin_path, abs_lib_dir });
                try init.environ_map.put("LD_LIBRARY_PATH", new_ld);
            } else |_| {}
        }
    } else if (std.fs.path.dirname(options.busybox_path)) |bb_dir| {
        if (cwd.realPathFileAlloc(io, bb_dir, arena)) |abs_bb_dir| {
            const existing_ld = init.environ_map.get("LD_LIBRARY_PATH");
            const new_ld = if (existing_ld) |curr|
                try std.fmt.allocPrint(arena, "{s}:{s}:{s}", .{ abs_bin_path, abs_bb_dir, curr })
            else
                try std.fmt.allocPrint(arena, "{s}:{s}", .{ abs_bin_path, abs_bb_dir });
            try init.environ_map.put("LD_LIBRARY_PATH", new_ld);
        } else |_| {}
    }

    // 6. Build argv for running testsuite
    var argv_list = std.ArrayList([]const u8).empty;
    defer argv_list.deinit(arena);

    try argv_list.append(arena, abs_sh_bin);
    try argv_list.append(arena, "runtest");
    if (options.verbose) {
        try argv_list.append(arena, "-v");
    }
    for (options.applets) |applet| {
        try argv_list.append(arena, applet);
    }

    if (options.verbose) {
        std.log.info("PATH: {f}", .{std.json.fmt(new_path, .{})});
        std.log.info("CWD: {f}", .{std.json.fmt(abs_ts_path, .{})});
        std.log.info("argv: {f}", .{std.json.fmt(argv_list.items, .{})});
    }

    // 7. Spawn child process and pipe stdout to stream and count results
    var child = try std.process.spawn(io, .{
        .argv = argv_list.items,
        .cwd = .{ .path = abs_ts_path },
        .environ_map = init.environ_map,
        .stdin = .inherit,
        .stdout = .pipe,
        .stderr = .inherit,
    });

    const child_stdout = &child.stdout.?;
    var summary = TestSummary{};
    const stdout_file = std.Io.File.stdout();
    var stdout_buf: [4096]u8 = undefined;
    var stdout_w = stdout_file.writerStreaming(io, &stdout_buf);
    const stdout_writer = &stdout_w.interface;

    var filter = OutputFilter.init(gpa, options, &summary);
    defer filter.deinit();

    var line_buf = std.ArrayList(u8).empty;
    defer line_buf.deinit(gpa);

    var read_buf: [4096]u8 = undefined;
    var iov = [_][]u8{&read_buf};

    while (true) {
        const bytes_read = child_stdout.readStreaming(io, &iov) catch |err| switch (err) {
            error.EndOfStream => break,
            else => |e| return e,
        };
        if (bytes_read == 0) break;

        const chunk = read_buf[0..bytes_read];

        for (chunk) |byte| {
            try line_buf.append(gpa, byte);
            if (byte == '\n') {
                try filter.processLine(line_buf.items, stdout_writer);
                line_buf.clearRetainingCapacity();
            }
        }
    }
    if (line_buf.items.len > 0) {
        try filter.processLine(line_buf.items, stdout_writer);
        line_buf.clearRetainingCapacity();
    }
    try filter.finish(stdout_writer);
    try stdout_writer.flush();

    const term = try child.wait(io);
    try summary.print(io);

    const code = switch (term) {
        .exited => |c| c,
        else => 1,
    };
    if (summary.failed > 0 and code == 0) {
        return 1;
    }
    return code;
}

pub fn parseArgs(args: []const []const u8, allocator: std.mem.Allocator) !Options {
    var busybox_path: ?[]const u8 = null;
    var lib_path: ?[]const u8 = null;
    var testsuite_path: ?[]const u8 = null;
    var autoconf_path: ?[]const u8 = null;
    var config_path: ?[]const u8 = null;
    var tmpdir_path: ?[]const u8 = null;
    var keep_tmp = false;
    var verbose = false;
    var skip_internet = true;
    var skip_known_bugs = true;
    var show_passed = false;
    var show_skipped = true;
    var show_untested = true;
    var show_failed = true;
    var applets: std.ArrayList([]const u8) = .empty;
    errdefer applets.deinit(allocator);

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--busybox=")) {
            busybox_path = arg["--busybox=".len..];
        } else if (std.mem.startsWith(u8, arg, "--lib=")) {
            lib_path = arg["--lib=".len..];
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
        } else if (std.mem.startsWith(u8, arg, "--show=")) {
            const val = arg["--show=".len..];
            var it = std.mem.splitScalar(u8, val, ',');
            while (it.next()) |item| {
                const trimmed = std.mem.trim(u8, item, " \t");
                if (std.mem.eql(u8, trimmed, "passed") or std.mem.eql(u8, trimmed, "pass")) {
                    show_passed = true;
                } else if (std.mem.eql(u8, trimmed, "no-passed") or std.mem.eql(u8, trimmed, "no-pass") or std.mem.eql(u8, trimmed, "nopassed")) {
                    show_passed = false;
                } else if (std.mem.eql(u8, trimmed, "skipped") or std.mem.eql(u8, trimmed, "skip")) {
                    show_skipped = true;
                } else if (std.mem.eql(u8, trimmed, "no-skipped") or std.mem.eql(u8, trimmed, "no-skip") or std.mem.eql(u8, trimmed, "noskipped")) {
                    show_skipped = false;
                } else if (std.mem.eql(u8, trimmed, "untested")) {
                    show_untested = true;
                } else if (std.mem.eql(u8, trimmed, "no-untested") or std.mem.eql(u8, trimmed, "nountested")) {
                    show_untested = false;
                } else if (std.mem.eql(u8, trimmed, "failed") or std.mem.eql(u8, trimmed, "fail")) {
                    show_failed = true;
                } else if (std.mem.eql(u8, trimmed, "no-failed") or std.mem.eql(u8, trimmed, "no-fail") or std.mem.eql(u8, trimmed, "nofailed")) {
                    show_failed = false;
                } else if (std.mem.eql(u8, trimmed, "all")) {
                    show_passed = true;
                    show_skipped = true;
                    show_untested = true;
                    show_failed = true;
                } else if (std.mem.eql(u8, trimmed, "none")) {
                    show_passed = false;
                    show_skipped = false;
                    show_untested = false;
                    show_failed = false;
                } else if (std.mem.eql(u8, trimmed, "only-passed")) {
                    show_passed = true;
                    show_skipped = false;
                    show_untested = false;
                    show_failed = false;
                } else if (std.mem.eql(u8, trimmed, "only-skipped")) {
                    show_passed = false;
                    show_skipped = true;
                    show_untested = false;
                    show_failed = false;
                } else if (std.mem.eql(u8, trimmed, "only-untested")) {
                    show_passed = false;
                    show_skipped = false;
                    show_untested = true;
                    show_failed = false;
                } else if (std.mem.eql(u8, trimmed, "only-failed")) {
                    show_passed = false;
                    show_skipped = false;
                    show_untested = false;
                    show_failed = true;
                } else {
                    std.log.err("unknown setting for --show: {s}", .{trimmed});
                    return error.InvalidArg;
                }
            }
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
        .lib_path = lib_path,
        .testsuite_path = testsuite_path.?,
        .tmpdir_path = tmpdir_path,
        .keep_tmp = keep_tmp,
        .autoconf_path = autoconf_path,
        .config_path = config_path,
        .verbose = verbose,
        .skip_internet = skip_internet,
        .skip_known_bugs = skip_known_bugs,
        .show_passed = show_passed,
        .show_skipped = show_skipped,
        .show_untested = show_untested,
        .show_failed = show_failed,
        .applets = try applets.toOwnedSlice(allocator),
    };
}

pub const TestSummary = struct {
    passed: usize = 0,
    skipped: usize = 0,
    untested: usize = 0,
    failed: usize = 0,

    pub fn total(self: TestSummary) usize {
        return self.passed + self.skipped + self.untested + self.failed;
    }

    pub fn updateLine(self: *TestSummary, line: []const u8) void {
        const trimmed = std.mem.trim(u8, line, " \t\r\n");
        if (std.mem.startsWith(u8, trimmed, "PASS:")) {
            self.passed += 1;
        } else if (std.mem.startsWith(u8, trimmed, "SKIPPED:")) {
            self.skipped += 1;
        } else if (std.mem.startsWith(u8, trimmed, "UNTESTED:")) {
            self.untested += 1;
        } else if (std.mem.startsWith(u8, trimmed, "FAIL:")) {
            self.failed += 1;
        }
    }

    pub fn print(self: TestSummary, io: std.Io) !void {
        var buf: [512]u8 = undefined;
        const msg = try std.fmt.bufPrint(&buf,
            \\
            \\--------------------------------------------------
            \\BusyBox Testsuite Summary:
            \\  Passed:   {d}
            \\  Skipped:  {d}
            \\  Untested: {d}
            \\  Failed:   {d}
            \\  Total:    {d}
            \\--------------------------------------------------
            \\
        , .{
            self.passed,
            self.skipped,
            self.untested,
            self.failed,
            self.total(),
        });
        try std.Io.File.stdout().writeStreamingAll(io, msg);
    }
};

pub const OutputFilter = struct {
    allocator: std.mem.Allocator,
    options: Options,
    summary: *TestSummary,
    pre_buffer: std.ArrayList(u8),
    hide_failure_trailing: bool = false,

    pub fn init(allocator: std.mem.Allocator, options: Options, summary: *TestSummary) OutputFilter {
        return .{
            .allocator = allocator,
            .options = options,
            .summary = summary,
            .pre_buffer = .empty,
            .hide_failure_trailing = false,
        };
    }

    pub fn deinit(self: *OutputFilter) void {
        self.pre_buffer.deinit(self.allocator);
    }

    pub fn processLine(self: *OutputFilter, line: []const u8, writer: *std.Io.Writer) !void {
        const trimmed = std.mem.trim(u8, line, " \t\r\n");
        const is_sep = std.mem.startsWith(u8, trimmed, "========");
        const is_pass = std.mem.startsWith(u8, trimmed, "PASS:");
        const is_fail = std.mem.startsWith(u8, trimmed, "FAIL:");
        const is_skipped = std.mem.startsWith(u8, trimmed, "SKIPPED:");
        const is_untested = std.mem.startsWith(u8, trimmed, "UNTESTED:");

        if (is_sep) {
            // New verbose test header starts.
            if (self.pre_buffer.items.len > 0) {
                try writer.writeAll(self.pre_buffer.items);
                self.pre_buffer.clearRetainingCapacity();
            }
            self.hide_failure_trailing = false;
            try self.pre_buffer.appendSlice(self.allocator, line);
        } else if (is_pass) {
            self.summary.passed += 1;
            self.hide_failure_trailing = false;
            if (self.options.show_passed) {
                if (self.pre_buffer.items.len > 0) {
                    try writer.writeAll(self.pre_buffer.items);
                }
                try writer.writeAll(line);
            }
            self.pre_buffer.clearRetainingCapacity();
        } else if (is_fail) {
            self.summary.failed += 1;
            if (self.options.show_failed) {
                self.hide_failure_trailing = false;
                if (self.pre_buffer.items.len > 0) {
                    try writer.writeAll(self.pre_buffer.items);
                }
                try writer.writeAll(line);
            } else {
                self.hide_failure_trailing = true;
            }
            self.pre_buffer.clearRetainingCapacity();
        } else if (is_skipped) {
            self.summary.skipped += 1;
            self.hide_failure_trailing = false;
            if (self.options.show_skipped) {
                if (self.pre_buffer.items.len > 0) {
                    try writer.writeAll(self.pre_buffer.items);
                }
                try writer.writeAll(line);
            }
            self.pre_buffer.clearRetainingCapacity();
        } else if (is_untested) {
            self.summary.untested += 1;
            self.hide_failure_trailing = false;
            if (self.options.show_untested) {
                if (self.pre_buffer.items.len > 0) {
                    try writer.writeAll(self.pre_buffer.items);
                }
                try writer.writeAll(line);
            }
            self.pre_buffer.clearRetainingCapacity();
        } else {
            if (self.pre_buffer.items.len > 0) {
                try self.pre_buffer.appendSlice(self.allocator, line);
            } else if (self.hide_failure_trailing) {
                // Suppress trailing diff or script output of hidden failure
            } else {
                try writer.writeAll(line);
            }
        }
    }

    pub fn finish(self: *OutputFilter, writer: *std.Io.Writer) !void {
        if (self.pre_buffer.items.len > 0) {
            try writer.writeAll(self.pre_buffer.items);
            self.pre_buffer.clearRetainingCapacity();
        }
    }
};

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

pub fn replaceInFile(io: std.Io, gpa: std.mem.Allocator, dir: std.Io.Dir, path: []const u8, target: []const u8, replacement: []const u8) !void {
    const content = dir.readFileAlloc(io, path, gpa, .unlimited) catch return;
    defer gpa.free(content);

    if (std.mem.indexOf(u8, content, target) == null) return;

    var new_content = std.ArrayList(u8).empty;
    defer new_content.deinit(gpa);

    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, content, pos, target)) |idx| {
        try new_content.appendSlice(gpa, content[pos..idx]);
        try new_content.appendSlice(gpa, replacement);
        pos = idx + target.len;
    }
    try new_content.appendSlice(gpa, content[pos..]);

    const f = try dir.createFile(io, path, .{});
    defer f.close(io);
    try f.writeStreamingAll(io, new_content.items);
}

pub fn prependToFile(io: std.Io, gpa: std.mem.Allocator, dir: std.Io.Dir, path: []const u8, prefix: []const u8) !void {
    const content = dir.readFileAlloc(io, path, gpa, .unlimited) catch return;
    defer gpa.free(content);

    var new_content = try gpa.alloc(u8, prefix.len + content.len);
    defer gpa.free(new_content);
    @memcpy(new_content[0..prefix.len], prefix);
    @memcpy(new_content[prefix.len..], content);

    const f = try dir.createFile(io, path, .{});
    defer f.close(io);
    try f.writeStreamingAll(io, new_content);
}

fn sanitizeCopiedTests(io: std.Io, gpa: std.mem.Allocator, ts_dir: std.Io.Dir) !void {
    // 1. Fix ls.tests to invoke busybox printf rather than host shell's builtin printf
    try replaceInFile(io, gpa, ts_dir, "ls.tests", "printf \"ls.testdir/", "busybox printf \"ls.testdir/");

    // 2. Fix hostname-d-works if host has no domain name configured
    try prependToFile(io, gpa, ts_dir, "hostname/hostname-d-works", "busybox hostname -f >/dev/null 2>&1 || exit 0\n");

    // 3. Skip makedevs when running in unprivileged containers where root cannot mknod block/char devices
    try replaceInFile(
        io,
        gpa,
        ts_dir,
        "makedevs.tests",
        "test x\"`id -u`\" = x\"0\" || {\n\techo \"SKIPPED: makedevs (must be root to test this)\"\n\texit 0\n}",
        "test x\"`id -u`\" = x\"0\" || {\n\techo \"SKIPPED: makedevs (must be root to test this)\"\n\texit 0\n}\n(mknod makedevs.nodetest_c c 1 3 && mknod makedevs.nodetest_b b 7 0) 2>/dev/null || {\n\trm -f makedevs.nodetest_c makedevs.nodetest_b 2>/dev/null\n\techo \"SKIPPED: makedevs (cannot create device nodes in this environment)\"\n\texit 0\n}\nrm -f makedevs.nodetest_c makedevs.nodetest_b 2>/dev/null",
    );

    // 4. Skip mount tests when running in containers without CAP_SYS_ADMIN / loop / shared mount capabilities
    try replaceInFile(
        io,
        gpa,
        ts_dir,
        "mount.tests",
        "mkdir \"$testdir\" 2>/dev/null\numount -d \"$testdir\" 2>/dev/null",
        "mkdir \"$testdir\" 2>/dev/null\numount -d \"$testdir\" 2>/dev/null\nif ! mount -o loop mount.image1m \"$testdir\" 2>/dev/null; then\n\techo \"SKIPPED: mount (mount/loop not permitted in this environment)\"\n\trm -rf \"$testdir\" mount.image1m 2>/dev/null\n\texit 0\nfi\numount -d \"$testdir\" 2>/dev/null",
    );
    try replaceInFile(
        io,
        gpa,
        ts_dir,
        "mount.tests",
        "umount -d \"$testdir\"\nrmdir \"$testdir\"\nrm mount.image1m",
        "umount -d \"$testdir\" 2>/dev/null || true\nrmdir \"$testdir\" 2>/dev/null || true\nrm -f mount.image1m 2>/dev/null || true",
    );
    try replaceInFile(
        io,
        gpa,
        ts_dir,
        "mount.tests",
        "optional FEATURE_LS_RECURSIVE FEATURE_LS_SORTFILES\ntesting \"mount bind+rshared\"",
        "optional FEATURE_LS_RECURSIVE FEATURE_LS_SORTFILES\nmkdir -p mount.chk_shared 2>/dev/null\nif ! mount --bind mount.chk_shared mount.chk_shared 2>/dev/null; then\n\tSKIP=1\nelif ! mount --make-rshared mount.chk_shared 2>/dev/null; then\n\tumount mount.chk_shared 2>/dev/null\n\tSKIP=1\nelse\n\tumount mount.chk_shared 2>/dev/null\nfi\nrmdir mount.chk_shared 2>/dev/null\ntesting \"mount bind+rshared\"",
    );
    try replaceInFile(
        io,
        gpa,
        ts_dir,
        "mount.tests",
        "testing \"mount RO loop\"",
        "mkdir -p mount.chk_tmpfs 2>/dev/null\nmount -t tmpfs tmpfs mount.chk_tmpfs 2>/dev/null || SKIP=1\numount mount.chk_tmpfs 2>/dev/null\nrmdir mount.chk_tmpfs 2>/dev/null\ntesting \"mount RO loop\"",
    );

    // 5. Fix taskset when $SHELL is unset or when sched_setaffinity lacks CAP_SYS_NICE in container
    try replaceInFile(
        io,
        gpa,
        ts_dir,
        "taskset.tests",
        "testing \"taskset (set_aff, needs CAP_SYS_NICE)\" \\\n\t\"$a 0x1 $SHELL -c '$a -p \\$\\$ | grep \\\"current affinity mask: 1\\\" >/dev/null'; echo \\$?\" \\\n\t\"0\\n\" \"\" \"\"",
        "$a 0x1 true 2>/dev/null || SKIP=1\ntesting \"taskset (set_aff, needs CAP_SYS_NICE)\" \\\n\t\"$a 0x1 ${SHELL:-sh} -c '$a -p \\$\\$ | grep \\\"current affinity mask: 1\\\" >/dev/null'; echo \\$?\" \\\n\t\"0\\n\" \"\" \"\"\nSKIP=",
    );

    // 6. Fix cpio.tests to use $ECHO instead of host shell's builtin echo -e (dash prints literal "-e")
    try replaceInFile(io, gpa, ts_dir, "cpio.tests", "echo -e '../dont_write", "$ECHO -e '../dont_write");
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

test "TestSummary parses counts correctly" {
    const output =
        \\PASS: cat-prints-a-file
        \\PASS: date-works
        \\SKIPPED: cpio extract file outside of destination
        \\UNTESTED: gzip-compression-levels
        \\FAIL: bad-test
        \\Some other log line
        \\
    ;
    var summary = TestSummary{};
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |line| {
        summary.updateLine(line);
    }
    try std.testing.expectEqual(@as(usize, 2), summary.passed);
    try std.testing.expectEqual(@as(usize, 1), summary.skipped);
    try std.testing.expectEqual(@as(usize, 1), summary.untested);
    try std.testing.expectEqual(@as(usize, 1), summary.failed);
    try std.testing.expectEqual(@as(usize, 5), summary.total());
}

test "parseArgs sets default and custom show options" {
    // Default: passed=false, skipped=true, untested=true, failed=true
    const default_args = &[_][]const u8{
        "--busybox=bin/busybox",
        "--testsuite=testsuite",
    };
    const def_opts = try parseArgs(default_args, std.testing.allocator);
    defer std.testing.allocator.free(def_opts.applets);
    try std.testing.expect(!def_opts.show_passed);
    try std.testing.expect(def_opts.show_skipped);
    try std.testing.expect(def_opts.show_untested);
    try std.testing.expect(def_opts.show_failed);

    // --show=passed enables passed
    const show_p_args = &[_][]const u8{
        "--busybox=bin/busybox",
        "--testsuite=testsuite",
        "--show=passed",
    };
    const sp_opts = try parseArgs(show_p_args, std.testing.allocator);
    defer std.testing.allocator.free(sp_opts.applets);
    try std.testing.expect(sp_opts.show_passed);
    try std.testing.expect(sp_opts.show_skipped);

    // --show=no-passed explicitly disables passed
    const show_np_args = &[_][]const u8{
        "--busybox=bin/busybox",
        "--testsuite=testsuite",
        "--show=no-passed",
    };
    const snp_opts = try parseArgs(show_np_args, std.testing.allocator);
    defer std.testing.allocator.free(snp_opts.applets);
    try std.testing.expect(!snp_opts.show_passed);

    // --show=only-failed shows only failed
    const fail_only_args = &[_][]const u8{
        "--busybox=bin/busybox",
        "--testsuite=testsuite",
        "--show=only-failed",
    };
    const fo_opts = try parseArgs(fail_only_args, std.testing.allocator);
    defer std.testing.allocator.free(fo_opts.applets);
    try std.testing.expect(!fo_opts.show_passed);
    try std.testing.expect(!fo_opts.show_skipped);
    try std.testing.expect(!fo_opts.show_untested);
    try std.testing.expect(fo_opts.show_failed);

    // --show=no-skipped,no-untested
    const filter_args = &[_][]const u8{
        "--busybox=bin/busybox",
        "--testsuite=testsuite",
        "--show=no-skipped,no-untested",
    };
    const f_opts = try parseArgs(filter_args, std.testing.allocator);
    defer std.testing.allocator.free(f_opts.applets);
    try std.testing.expect(!f_opts.show_passed);
    try std.testing.expect(!f_opts.show_skipped);
    try std.testing.expect(!f_opts.show_untested);
    try std.testing.expect(f_opts.show_failed);

    // --show=all and --show=none
    const all_args = &[_][]const u8{ "--busybox=bin/busybox", "--testsuite=testsuite", "--show=all" };
    const all_opts = try parseArgs(all_args, std.testing.allocator);
    defer std.testing.allocator.free(all_opts.applets);
    try std.testing.expect(all_opts.show_passed and all_opts.show_skipped and all_opts.show_untested and all_opts.show_failed);

    const none_args = &[_][]const u8{ "--busybox=bin/busybox", "--testsuite=testsuite", "--show=none" };
    const none_opts = try parseArgs(none_args, std.testing.allocator);
    defer std.testing.allocator.free(none_opts.applets);
    try std.testing.expect(!none_opts.show_passed and !none_opts.show_skipped and !none_opts.show_untested and !none_opts.show_failed);
}

test "Options.shouldShowLine filters lines correctly" {
    var opts = Options{
        .busybox_path = "bin/busybox",
        .testsuite_path = "testsuite",
        .show_passed = false,
        .show_skipped = true,
        .show_untested = true,
        .show_failed = true,
    };

    try std.testing.expect(!opts.shouldShowLine("PASS: cat-works\n"));
    try std.testing.expect(opts.shouldShowLine("SKIPPED: mdev test\n"));
    try std.testing.expect(opts.shouldShowLine("UNTESTED: gzip\n"));
    try std.testing.expect(opts.shouldShowLine("FAIL: date-fail\n"));
    try std.testing.expect(opts.shouldShowLine("--- expected diff\n"));

    opts.show_passed = true;
    try std.testing.expect(opts.shouldShowLine("PASS: cat-works\n"));

    opts.show_failed = false;
    try std.testing.expect(!opts.shouldShowLine("FAIL: date-fail\n"));
}

fn runFilterStream(allocator: std.mem.Allocator, opts: Options, input: []const u8, summary: *TestSummary) ![]u8 {
    var alloc_w = std.Io.Writer.Allocating.init(allocator);
    errdefer alloc_w.deinit();
    const writer = &alloc_w.writer;

    var filter = OutputFilter.init(allocator, opts, summary);
    defer filter.deinit();

    var line_buf = std.ArrayList(u8).empty;
    defer line_buf.deinit(allocator);

    for (input) |b| {
        try line_buf.append(allocator, b);
        if (b == '\n') {
            try filter.processLine(line_buf.items, writer);
            line_buf.clearRetainingCapacity();
        }
    }
    if (line_buf.items.len > 0) {
        try filter.processLine(line_buf.items, writer);
        line_buf.clearRetainingCapacity();
    }
    try filter.finish(writer);

    return alloc_w.toOwnedSlice();
}

test "OutputFilter hides verbose passed test by default" {
    const input =
        \\======================
        \\echo -ne '' >input
        \\echo -ne '[qwe]' | tr '[q-z]' '_Q-Z+'
        \\PASS: tr does not treat [] in [a-z] as special
        \\
    ;
    const opts = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_passed = false,
        .show_failed = true,
        .show_skipped = true,
        .show_untested = true,
    };
    var summary = TestSummary{};
    const output = try runFilterStream(std.testing.allocator, opts, input, &summary);
    defer std.testing.allocator.free(output);

    try std.testing.expectEqualStrings("", output);
    try std.testing.expectEqual(@as(usize, 1), summary.passed);
    try std.testing.expectEqual(@as(usize, 0), summary.failed);
}

test "OutputFilter shows verbose passed test when show_passed is true" {
    const input =
        \\======================
        \\echo -ne '' >input
        \\echo -ne '[qwe]' | tr '[q-z]' '_Q-Z+'
        \\PASS: tr does not treat [] in [a-z] as special
        \\
    ;
    const opts = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_passed = true,
    };
    var summary = TestSummary{};
    const output = try runFilterStream(std.testing.allocator, opts, input, &summary);
    defer std.testing.allocator.free(output);

    try std.testing.expectEqualStrings(input, output);
    try std.testing.expectEqual(@as(usize, 1), summary.passed);
}

test "OutputFilter shows verbose failed test with diff by default" {
    const input =
        \\======================
        \\echo -ne 'foo' >input
        \\FAIL: my-failing-test
        \\--- expected
        \\+++ actual
        \\@@ -1 +1 @@
        \\-foo
        \\+bar
        \\
    ;
    const opts = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_failed = true,
    };
    var summary = TestSummary{};
    const output = try runFilterStream(std.testing.allocator, opts, input, &summary);
    defer std.testing.allocator.free(output);

    try std.testing.expectEqualStrings(input, output);
    try std.testing.expectEqual(@as(usize, 1), summary.failed);
}

test "OutputFilter hides verbose failed test and its diff when show_failed is false" {
    const input =
        \\======================
        \\echo -ne 'foo' >input
        \\FAIL: my-failing-test
        \\--- expected
        \\+++ actual
        \\@@ -1 +1 @@
        \\-foo
        \\+bar
        \\PASS: next-test
        \\
    ;
    const opts = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_failed = false,
        .show_passed = true,
    };
    var summary = TestSummary{};
    const output = try runFilterStream(std.testing.allocator, opts, input, &summary);
    defer std.testing.allocator.free(output);

    try std.testing.expectEqualStrings("PASS: next-test\n", output);
    try std.testing.expectEqual(@as(usize, 1), summary.failed);
    try std.testing.expectEqual(@as(usize, 1), summary.passed);
}

test "OutputFilter hides old-style test failure script trace when show_failed is false" {
    const input =
        \\FAIL: gzip-compression-levels
        \\+ wc -c
        \\+ which busybox
        \\+ busybox gzip -c -1 busybox
        \\SKIPPED: cpio extract
        \\
    ;
    const opts = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_failed = false,
        .show_skipped = true,
    };
    var summary = TestSummary{};
    const output = try runFilterStream(std.testing.allocator, opts, input, &summary);
    defer std.testing.allocator.free(output);

    try std.testing.expectEqualStrings("SKIPPED: cpio extract\n", output);
    try std.testing.expectEqual(@as(usize, 1), summary.failed);
    try std.testing.expectEqual(@as(usize, 1), summary.skipped);
}

test "OutputFilter handles tsort separator" {
    const input =
        \\============
        \\echo "a b" | tsort >actual
        \\PASS: tsort simple
        \\
    ;
    const opts_hide = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_passed = false,
    };
    var summary_hide = TestSummary{};
    const output_hide = try runFilterStream(std.testing.allocator, opts_hide, input, &summary_hide);
    defer std.testing.allocator.free(output_hide);
    try std.testing.expectEqualStrings("", output_hide);

    const opts_show = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_passed = true,
    };
    var summary_show = TestSummary{};
    const output_show = try runFilterStream(std.testing.allocator, opts_show, input, &summary_show);
    defer std.testing.allocator.free(output_show);
    try std.testing.expectEqualStrings(input, output_show);
}

test "OutputFilter preserves diagnostics outside test blocks" {
    const input =
        \\info: starting tests
        \\======================
        \\echo -ne '' >input
        \\PASS: test1
        \\warning: something happened
        \\======================
        \\echo -ne '' >input
        \\PASS: test2
        \\
    ;
    const opts = Options{
        .busybox_path = "bb",
        .testsuite_path = "ts",
        .show_passed = false,
    };
    var summary = TestSummary{};
    const output = try runFilterStream(std.testing.allocator, opts, input, &summary);
    defer std.testing.allocator.free(output);

    try std.testing.expectEqualStrings("info: starting tests\nwarning: something happened\n", output);
    try std.testing.expectEqual(@as(usize, 2), summary.passed);
}
