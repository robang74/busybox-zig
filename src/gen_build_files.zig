//! Generator for build files from Busybox source tree.
//!
//! Generates:
//! - `applet_insert.h`: injected into `include/applets.h`
//! - `autoconf_if.h`: fallback `#define IF_*` macros
//! - `Config.in`: concatenated master Kconfig file
//! - `BBConfig.zon`: serialized `KConfig` database containing all options (canonically sorted),
//!   menus, comments, and conditional source files (`cfiles`).

const std = @import("std");
const KConfig = @import("KConfig.zig");

const usage =
    \\usage: gen_build_files <applets_h> <autoconf_if> <config_in> <config_zon> <input_base> [dir1 dir2 ...]
    \\
;

/// Scanner for parsing `Kbuild.src` and `//kbuild:` comments to discover source files and conditions.
const KbuildScanner = struct {
    arena: std.mem.Allocator,
    io: std.Io,
    basedir: std.Io.Dir,
    cfile_map: std.StringHashMap(std.ArrayList([]const u8)),

    fn init(arena: std.mem.Allocator, io: std.Io, basedir: std.Io.Dir) KbuildScanner {
        return .{
            .arena = arena,
            .io = io,
            .basedir = basedir,
            .cfile_map = std.StringHashMap(std.ArrayList([]const u8)).init(arena),
        };
    }

    fn addFileCondition(self: *KbuildScanner, target: []const u8, cond: []const u8) !void {
        const clean_cond = if (std.mem.startsWith(u8, cond, "CONFIG_"))
            cond["CONFIG_".len..]
        else
            cond;

        const gop = try self.cfile_map.getOrPut(target);
        if (!gop.found_existing) {
            gop.value_ptr.* = std.ArrayList([]const u8).empty;
        }

        for (gop.value_ptr.items) |c| {
            if (std.mem.eql(u8, c, clean_cond)) return;
        }
        try gop.value_ptr.append(self.arena, try self.arena.dupe(u8, clean_cond));
    }

    fn parseKbuildLine(
        self: *KbuildScanner,
        line: []const u8,
        input_dir_stripped: []const u8,
        vars: *std.StringHashMap([]const u8),
    ) !void {
        const trimmed = std.mem.trim(u8, line, &std.ascii.whitespace);
        if (trimmed.len == 0 or std.mem.startsWith(u8, trimmed, "#")) return;

        // Check for variable assignment: VAR := VAL
        if (std.mem.indexOf(u8, trimmed, ":=")) |pos| {
            const var_name = std.mem.trim(u8, trimmed[0..pos], &std.ascii.whitespace);
            const var_val = std.mem.trim(u8, trimmed[pos + 2 ..], &std.ascii.whitespace);
            try vars.put(var_name, var_val);
            if (std.mem.startsWith(u8, var_name, "lib-") or std.mem.startsWith(u8, var_name, "obj-")) {
                try self.handleTargetAssignment(var_name, var_val, input_dir_stripped, vars);
            }
            return;
        }

        // Check for += assignment
        if (std.mem.indexOf(u8, trimmed, "+=")) |pos| {
            const target_part = std.mem.trim(u8, trimmed[0..pos], &std.ascii.whitespace);
            const val_part = std.mem.trim(u8, trimmed[pos + 2 ..], &std.ascii.whitespace);
            try self.handleTargetAssignment(target_part, val_part, input_dir_stripped, vars);
            return;
        }
    }

    fn handleTargetAssignment(
        self: *KbuildScanner,
        lhs: []const u8,
        rhs: []const u8,
        input_dir_stripped: []const u8,
        vars: *std.StringHashMap([]const u8),
    ) !void {
        var cond: []const u8 = "y";
        if (std.mem.startsWith(u8, lhs, "lib-") or std.mem.startsWith(u8, lhs, "obj-")) {
            const cond_part = lhs[4..];
            if (std.mem.eql(u8, cond_part, "y")) {
                cond = "y";
            } else if (std.mem.startsWith(u8, cond_part, "$(") and std.mem.endsWith(u8, cond_part, ")")) {
                cond = cond_part[2 .. cond_part.len - 1];
            } else {
                return;
            }
        } else {
            return;
        }

        var tokens = std.mem.tokenizeAny(u8, rhs, &std.ascii.whitespace);
        while (tokens.next()) |token| {
            if (std.mem.startsWith(u8, token, "$(") and std.mem.endsWith(u8, token, ")")) {
                const var_name = token[2 .. token.len - 1];
                if (vars.get(var_name)) |expanded| {
                    var exp_tokens = std.mem.tokenizeAny(u8, expanded, &std.ascii.whitespace);
                    while (exp_tokens.next()) |exp_token| {
                        try self.resolveAndAddObject(exp_token, cond, input_dir_stripped);
                    }
                }
            } else {
                try self.resolveAndAddObject(token, cond, input_dir_stripped);
            }
        }
    }

    fn resolveAndAddObject(
        self: *KbuildScanner,
        token: []const u8,
        cond: []const u8,
        input_dir_stripped: []const u8,
    ) !void {
        if (!std.mem.endsWith(u8, token, ".o")) return;
        const obj_base = token[0 .. token.len - 2];

        const rel_c = if (input_dir_stripped.len > 0)
            try std.fmt.allocPrint(self.arena, "{s}/{s}.c", .{ input_dir_stripped, obj_base })
        else
            try std.fmt.allocPrint(self.arena, "{s}.c", .{obj_base});

        const rel_s = if (input_dir_stripped.len > 0)
            try std.fmt.allocPrint(self.arena, "{s}/{s}.S", .{ input_dir_stripped, obj_base })
        else
            try std.fmt.allocPrint(self.arena, "{s}.S", .{obj_base});

        if (self.basedir.access(self.io, rel_c, .{})) |_| {
            try self.addFileCondition(rel_c, cond);
            return;
        } else |_| {}

        if (self.basedir.access(self.io, rel_s, .{})) |_| {
            try self.addFileCondition(rel_s, cond);
            return;
        } else |_| {}
    }

    fn toCFileList(self: *KbuildScanner) ![]KConfig.CFile {
        var list = std.ArrayList(KConfig.CFile).empty;
        var iter = self.cfile_map.iterator();
        while (iter.next()) |entry| {
            const fname = entry.key_ptr.*;
            const conds = entry.value_ptr.*;

            var has_y = false;
            for (conds.items) |c| {
                if (std.mem.eql(u8, c, "y")) {
                    has_y = true;
                    break;
                }
            }

            const final_conds = if (has_y)
                &.{}
            else blk: {
                std.mem.sort([]const u8, conds.items, {}, struct {
                    fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                        return std.mem.order(u8, a, b) == .lt;
                    }
                }.lessThan);
                break :blk conds.items;
            };

            try list.append(self.arena, .{
                .name = fname,
                .conditions = final_conds,
            });
        }

        std.mem.sort(KConfig.CFile, list.items, {}, struct {
            fn lessThan(_: void, a: KConfig.CFile, b: KConfig.CFile) bool {
                return std.mem.order(u8, a.name, b.name) == .lt;
            }
        }.lessThan);

        return list.toOwnedSlice(self.arena);
    }
};

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const cwd = std.Io.Dir.cwd();

    if (args.len <= 5) {
        try std.Io.File.stdout().writeStreamingAll(io, usage);
        std.log.err("not enough arguments. expected 5 or more, got {d}", .{args.len});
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

    const basedir = try cwd.openDir(io, input_base, .{});
    defer basedir.close(io);

    var kbuild_scanner = KbuildScanner.init(arena, io, basedir);

    {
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

        var dir_vars = std.StringHashMap([]const u8).init(arena);

        // Parse Kbuild.src if present in this directory
        if (indir.readFileAlloc(io, "Kbuild.src", arena, .unlimited)) |kbuild_content| {
            var klines = std.mem.splitAny(u8, kbuild_content, "\r\n");
            while (klines.next()) |kline| {
                try kbuild_scanner.parseKbuildLine(kline, input_dir_stripped, &dir_vars);
            }
        } else |_| {}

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
                if (std.mem.startsWith(u8, line, "//kbuild:")) {
                    const kline = line["//kbuild:".len..];
                    try kbuild_scanner.parseKbuildLine(kline, input_dir_stripped, &dir_vars);
                }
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

    const cfiles_list = try kbuild_scanner.toCFileList();
    try config.cfiles.appendSlice(arena, cfiles_list);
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
