//! KConfig parser and data models for Busybox configuration.
//!
//! This module parses Busybox Kconfig definitions (from `Config.in`, `Config.src`,
//! and inline `//config:` C comments) into a structured schema (`KConfig`) stored in
//! `src/generated/KConfig.zon`.
//!
//! Key capabilities:
//! - topological sorting: options are ordered such that all prerequisite
//!   dependencies appear before dependants.
//! - Default-empty initialization: `KConfig` has default values on all fields, allowing
//!   `src/generated/KConfig.zon` to be initialized to `.{}` for easy removal and regeneration.
//! - Runtime configuration headers: avoids compile-time branch quota exhaustion from
//!   `ConfigHeader` by using `make_autoconf_h` at runtime.
//! - Source file tracking: records C and assembly files along with their enabling conditions.

const std = @import("std");
const KConfig = @This();

pub const Index = u32;

mainmenu: ?[]const u8 = null,

/// All KConfig configuration options, topoligically sorted with dependencies before dependants.
options: []const Option = &.{},

/// All menu sections declared via `menu` ... `endmenu`.
menus: []const Menu = &.{},

/// All comment entries declared via `comment "..."`.
comments: []const Comment = &.{},

/// All source files and their enabling condition symbols extracted from `Kbuild.src` and `//kbuild:` comments.
cfiles: []const CFile = &.{},

pub fn deinit(self: KConfig, allocator: std.mem.Allocator) void {
    if (self.mainmenu) |m| allocator.free(m);
    for (self.options) |opt| {
        if (opt.name.len > 0) allocator.free(opt.name);
        if (opt.prompt) |p| allocator.free(p);
        if (opt.default) |d| {
            switch (d) {
                .STRING => |s| allocator.free(s),
                .HEX => |h| allocator.free(h),
                else => {},
            }
        }
        for (opt.depdendencies) |dep| {
            allocator.free(dep.option);
        }
        if (opt.depdendencies.len > 0) allocator.free(opt.depdendencies);
        for (opt.selects) |sel| {
            allocator.free(sel);
        }
        if (opt.selects.len > 0) allocator.free(opt.selects);
        if (opt.range) |r| {
            if (r.min.symbolOrNull()) |s| allocator.free(s);
            if (r.max.symbolOrNull()) |s| allocator.free(s);
        }
        if (opt.help.len > 0) allocator.free(opt.help);
    }
    if (self.options.len > 0) allocator.free(self.options);

    for (self.menus) |menu| {
        if (menu.name.len > 0) allocator.free(menu.name);
        for (menu.depdendencies) |dep| {
            allocator.free(dep.option);
        }
        if (menu.depdendencies.len > 0) allocator.free(menu.depdendencies);
    }
    if (self.menus.len > 0) allocator.free(self.menus);

    for (self.comments) |comment| {
        if (comment.prompt.len > 0) allocator.free(comment.prompt);
        for (comment.depdendencies) |dep| {
            allocator.free(dep.option);
        }
        if (comment.depdendencies.len > 0) allocator.free(comment.depdendencies);
    }
    if (self.comments.len > 0) allocator.free(self.comments);

    for (self.cfiles) |cfile| {
        allocator.free(cfile.name);
        for (cfile.conditions) |cond| {
            allocator.free(cond);
        }
        if (cfile.conditions.len > 0) allocator.free(cfile.conditions);
    }
    if (self.cfiles.len > 0) allocator.free(self.cfiles);
}

/// A configuration option entry (`config <NAME>`).
pub const Option = struct {
    name: []const u8 = "",
    type: OptType,
    prompt: ?[]const u8 = null,
    default: ?OptValue = null,
    menu: ?Index = null,
    depdendencies: []const Dependency = &.{},
    selects: []const []const u8 = &.{},
    range: ?Range = null,
    help: []const u8 = "",
};

/// Type of an option's value.
pub const OptType = enum {
    BOOL,
    TRISTATE,
    STRING,
    HEX,
    INT,
};

/// Strongly-typed option value tagged union.
pub const OptValue = union(OptType) {
    BOOL: bool,
    TRISTATE: enum {
        yes,
        no,
        unset,
    },
    STRING: []const u8,
    HEX: []const u8,
    INT: i64,
};

pub const OptKeyValue = struct {
    []const u8,
    OptValue,
};

pub const Options = []const OptKeyValue;

/// Range constraint on an integer option (`range <min> <max>`).
pub const Range = struct {
    min: Bound,
    max: Bound,

    /// A range bound on an integer option (an integer value or reference to another config symbol).
    pub const Bound = union(enum) {
        int: i64,
        symbol: []const u8,

        pub fn resolve(self: Bound, map: Result.Map) ?i64 {
            return switch (self) {
                .int => |v| v,
                .symbol => |s| if (map.get(s)) |val| switch (val) {
                    .INT => |v| v,
                    .HEX => |h| std.fmt.parseInt(i64, h, 16) catch null,
                    else => null,
                } else null,
            };
        }

        pub fn symbolOrNull(self: Bound) ?[]const u8 {
            return switch (self) {
                .symbol => |s| s,
                .int => null,
            };
        }
    };
};

/// A prerequisite option dependency (`depends on [!]option`).
pub const Dependency = struct {
    option: []const u8 = "",
    negated: bool = false,
};

/// A menu section container (`menu "<name>"`).
pub const Menu = struct {
    name: []const u8 = "",
    depdendencies: []const Dependency = &.{},

    pub const init: Menu = .{};
};

/// A comment displayed in configuration menus (`comment "<prompt>"`).
pub const Comment = struct {
    prompt: []const u8 = "",
    depdendencies: []const Dependency = &.{},
};

/// A C/Assembly source file and the conditions under which it should be compiled.
pub const CFile = struct {
    name: []const u8,
    conditions: []const []const u8 = &.{},

    /// Returns true if this source file is enabled according to the given configuration map.
    /// If `conditions` is empty or includes `"y"`, it is unconditionally enabled.
    /// Any negated condition (starting with `!`) acts as an exclusion filter: if active, the file is disabled.
    /// Positive conditions act as an OR filter: at least one must be active for the file to be enabled.
    pub fn isEnabled(self: CFile, result: Result) bool {
        if (self.conditions.len == 0) return true;

        var has_positives = false;
        var any_positive_satisfied = false;

        for (self.conditions) |cond| {
            if (std.mem.eql(u8, cond, "y")) return true;

            const is_negated = std.mem.startsWith(u8, cond, "!");
            const raw_name = if (is_negated) cond[1..] else cond;
            const opt_name = if (std.mem.startsWith(u8, raw_name, "CONFIG_"))
                raw_name["CONFIG_".len..]
            else
                raw_name;

            var is_active = false;
            if (result.get(opt_name)) |val| {
                is_active = switch (val) {
                    .BOOL => |b| b,
                    .INT => |i| i != 0,
                    .STRING => |s| s.len > 0,
                    .HEX => |h| h.len > 0,
                    .TRISTATE => |t| t == .yes,
                };
            }

            if (is_negated) {
                if (is_active) return false;
            } else {
                has_positives = true;
                if (is_active) any_positive_satisfied = true;
            }
        }

        if (!has_positives) return true;
        return any_positive_satisfied;
    }
};

/// Evaluates whether an option's prerequisite dependencies are satisfied.
fn areDependenciesSatisfied(dependencies: []const Dependency, map: Result.Map) bool {
    if (dependencies.len == 0) return true;

    // Check negated dependencies: all negated dependencies must be satisfied (!X means X must be false)
    for (dependencies) |dep| {
        if (dep.negated) {
            if (map.get(dep.option)) |val| {
                switch (val) {
                    .BOOL => if (val.BOOL) return false,
                    else => {},
                }
            }
        }
    }

    // Check positive dependencies: at least one positive dependency must be satisfied (supports OR expressions)
    var has_positive = false;
    var any_positive_satisfied = false;
    for (dependencies) |dep| {
        if (!dep.negated) {
            has_positive = true;
            if (map.get(dep.option)) |val| {
                switch (val) {
                    .BOOL => if (val.BOOL) {
                        any_positive_satisfied = true;
                        break;
                    },
                    else => {},
                }
            }
        }
    }

    if (has_positive and !any_positive_satisfied) {
        return false;
    }

    return true;
}

/// result of all options added to std.Build
pub const Result = struct {
    const Map = std.array_hash_map.String(OptValue);

    map: Map,

    pub fn init(allocator: std.mem.Allocator) !@This() {
        return .{ .map = try Map.init(allocator, &.{}, &.{}) };
    }

    pub fn put(self: *@This(), allocator: std.mem.Allocator, key: []const u8, value: OptValue) !void {
        try self.map.put(allocator, key, value);
    }

    pub fn get(self: @This(), key: []const u8) ?OptValue {
        return self.map.get(key);
    }

    pub fn toZon(self: @This(), allocator: std.mem.Allocator) ![]const u8 {
        // Format active configuration into a line-delimited config file (removing JSON concept)
        var config_list = std.ArrayList(OptKeyValue).empty;
        defer config_list.deinit(allocator);

        var it = self.map.iterator();
        while (it.next()) |entry| {
            try config_list.append(allocator, .{ entry.key_ptr.*, entry.value_ptr.* });
        }

        std.mem.sort(OptKeyValue, config_list.items, {}, struct {
            fn lessThan(_: void, a: OptKeyValue, b: OptKeyValue) bool {
                return std.mem.order(u8, a[0], b[0]) == .lt;
            }
        }.lessThan);

        var config_text = std.Io.Writer.Allocating.init(allocator);
        try std.zon.stringify.serialize(config_list.items, .{}, &config_text.writer);
        return config_text.toOwnedSlice();
    }

    pub fn toDotConfig(self: @This(), allocator: std.mem.Allocator) ![]const u8 {
        var out = std.Io.Writer.Allocating.init(allocator);
        var it = self.map.iterator();
        while (it.next()) |entry| {
            const key = entry.key_ptr.*;
            switch (entry.value_ptr.*) {
                .BOOL => |b| {
                    if (b) {
                        try out.writer.print("CONFIG_{s}=y\n", .{key});
                    } else {
                        try out.writer.print("# CONFIG_{s} is not set\n", .{key});
                    }
                },
                .TRISTATE => |tri| {
                    switch (tri) {
                        .yes => try out.writer.print("CONFIG_{s}=y\n", .{key}),
                        .no, .unset => try out.writer.print("# CONFIG_{s} is not set\n", .{key}),
                    }
                },
                .STRING => |s| {
                    try out.writer.print("CONFIG_{s}=\"{s}\"\n", .{ key, s });
                },
                .INT => |i| {
                    try out.writer.print("CONFIG_{s}={d}\n", .{ key, i });
                },
                .HEX => |h| {
                    try out.writer.print("CONFIG_{s}=0x{s}\n", .{ key, h });
                },
            }
        }
        return out.toOwnedSlice();
    }
};

pub const AddOptionsError = error{
    OutOfRange,
    OutOfMemory,
    InvalidUserInput,
};

/// Populates an active configuration map using `std.Build` options with sane defaults
/// based on the provided baseline result and prerequisite dependency constraints.
pub fn addOptions(
    self: @This(),
    b: *std.Build,
    baseline: Result,
) AddOptionsError!Result {
    const zon_config = b.option([]const u8, "kconfigzonfile", "load kconfig from a saved zon file");
    const dot_config = b.option([]const u8, "kconfigfile", "load kconfig from a saved .config file");

    if (zon_config != null and dot_config != null) {
        std.log.err("cannot specify both -Dkconfigzonfile and -Dkconfigfile", .{});
        b.invalid_user_input = true;
        return error.InvalidUserInput;
    }

    var map = baseline.map;

    if (zon_config) |kconfig| {
        const lazy_path: std.Build.LazyPath = if (std.fs.path.isAbsolute(kconfig))
            b.graph.cwdRelativePath(kconfig)
        else
            b.path(kconfig);
        b.dependOnFileContents(lazy_path);

        const config_bytes = std.Io.Dir.cwd().readFileAllocOptions(b.graph.io, kconfig, b.allocator, .unlimited, .@"1", 0) catch |err| {
            std.log.err("read config file '{s}': {}", .{ kconfig, err });
            b.invalid_user_input = true;
            return error.InvalidUserInput;
        };

        const parsed_options = parseZonConfig(b.allocator, config_bytes) catch |err| {
            std.log.err("parse config file '{s}': {}", .{ kconfig, err });
            b.invalid_user_input = true;
            return error.InvalidUserInput;
        };

        for (parsed_options) |entry| {
            try map.put(b.allocator, entry[0], entry[1]);
        }
    } else if (dot_config) |kconfig| {
        const lazy_path: std.Build.LazyPath = if (std.fs.path.isAbsolute(kconfig))
            b.graph.cwdRelativePath(kconfig)
        else
            b.path(kconfig);
        b.dependOnFileContents(lazy_path);

        const config_bytes = std.Io.Dir.cwd().readFileAllocOptions(b.graph.io, kconfig, b.allocator, .unlimited, .@"1", 0) catch |err| {
            std.log.err("read config file '{s}': {}", .{ kconfig, err });
            b.invalid_user_input = true;
            return error.InvalidUserInput;
        };

        self.parseKConfigFile(b.allocator, config_bytes, &map) catch |err| {
            std.log.err("parse config file '{s}': {}", .{ kconfig, err });
            b.invalid_user_input = true;
            return error.InvalidUserInput;
        };
    }

    return try self.resolveDefaultOptions(b, &map);
}

/// Evaluates options and applies defaults, user overrides, and dependency constraints.
/// If `map` already contains options (from baseline overrides or a loaded config file), those configured values are used,
/// while missing (partial) options receive their appropriate default values.
pub fn resolveDefaultOptions(
    self: @This(),
    b: *std.Build,
    map: *Result.Map,
) AddOptionsError!Result {
    var selected = std.StringHashMap(void).init(b.allocator);
    defer selected.deinit();

    for (self.options) |opt| {
        if (map.get(opt.name)) |val| {
            if (val == .BOOL and val.BOOL) {
                for (opt.selects) |sel| {
                    try selected.put(sel, {});
                }
            }
        }
    }

    for (self.options) |option| {
        const is_selected = selected.contains(option.name);
        const deps_satisfied = areDependenciesSatisfied(option.depdendencies, map.*);
        const config_val = map.get(option.name);

        switch (option.type) {
            .BOOL => {
                const user_override = b.option(bool, option.name, option.help);
                const baseline_default: bool = if (option.default) |d| d.BOOL else false;

                const value = if (user_override) |val|
                    val
                else if (is_selected)
                    true
                else if (!deps_satisfied)
                    false
                else if (config_val) |cv|
                    cv.BOOL
                else
                    baseline_default;

                try map.put(b.allocator, option.name, .{ .BOOL = value });
                if (value) {
                    for (option.selects) |sel| {
                        try selected.put(sel, {});
                    }
                }
            },
            .STRING => {
                const user_override = b.option([]const u8, option.name, option.help);
                const default_str = if (option.default) |d| d.STRING else "";
                const value = if (user_override) |val|
                    val
                else if (!deps_satisfied)
                    ""
                else if (config_val) |cv|
                    cv.STRING
                else
                    default_str;

                try map.put(b.allocator, option.name, .{ .STRING = value });
            },
            .INT => {
                const user_override = b.option(i64, option.name, option.help);
                const default_int = if (option.default) |d| d.INT else 0;
                const value = if (user_override) |val|
                    val
                else if (!deps_satisfied)
                    0
                else if (config_val) |cv|
                    cv.INT
                else
                    default_int;

                if (deps_satisfied and (user_override != null or config_val != null)) {
                    if (option.range) |range| {
                        const min_val = range.min.resolve(map.*);
                        const max_val = range.max.resolve(map.*);

                        if (min_val) |min| {
                            if (value < min) {
                                b.invalid_user_input = true;
                                std.log.err("Option '{s}' value {d} is less than range minimum {d}", .{ option.name, value, min });
                                std.log.err("Range: {any}", .{range});
                                return error.OutOfRange;
                            }
                        }
                        if (max_val) |max| {
                            if (value > max) {
                                b.invalid_user_input = true;
                                std.log.err("Option '{s}' value {d} is greater than range maximum {d}", .{ option.name, value, max });
                                std.log.err("Range: {any}", .{range});
                                return error.OutOfRange;
                            }
                        }
                    }
                }

                try map.put(b.allocator, option.name, .{ .INT = value });
            },
            .HEX => {
                const user_override = b.option([]const u8, option.name, option.help);
                const default_hex = if (option.default) |d| d.HEX else "";
                const value = if (user_override) |val|
                    val
                else if (!deps_satisfied)
                    ""
                else if (config_val) |cv|
                    cv.HEX
                else
                    default_hex;

                try map.put(b.allocator, option.name, .{ .HEX = value });
            },
            .TRISTATE => {
                const default_tri = if (option.default) |d| d.TRISTATE else .unset;
                const value = if (!deps_satisfied)
                    .no
                else if (config_val) |cv|
                    cv.TRISTATE
                else
                    default_tri;
                try map.put(b.allocator, option.name, .{ .TRISTATE = value });
            },
        }
    }
    return .{
        .map = map.*,
    };
}

pub fn parseZonConfig(allocator: std.mem.Allocator, source: [:0]const u8) !Options {
    var diag: std.zon.parse.Diagnostics = undefined;
    return std.zon.parse.fromSlice(Options, .{
        .source = source,
        .gpa = allocator,
        .arena = allocator,
        .diagnostics = &diag,
    });
}

pub fn parseKConfigFile(self: @This(), allocator: std.mem.Allocator, source: []const u8, map: *Result.Map) !void {
    var opt_types = std.StringHashMap(OptType).init(allocator);
    defer opt_types.deinit();
    try opt_types.ensureTotalCapacity(@intCast(self.options.len));
    for (self.options) |opt| {
        opt_types.putAssumeCapacity(opt.name, opt.type);
    }

    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (trimmed.len == 0) continue;

        if (trimmed[0] == '#') {
            var after_hash = trimmed[1..];
            if (after_hash.len > 0 and after_hash[0] == ' ') after_hash = after_hash[1..];
            if (std.mem.indexOf(u8, after_hash, " is not set")) |idx| {
                var name = std.mem.trim(u8, after_hash[0..idx], " \t");
                if (std.mem.startsWith(u8, name, "CONFIG_")) name = name["CONFIG_".len..];
                if (name.len == 0) continue;

                if (opt_types.get(name)) |opt_type| {
                    switch (opt_type) {
                        .BOOL => try map.put(allocator, name, .{ .BOOL = false }),
                        .TRISTATE => try map.put(allocator, name, .{ .TRISTATE = .no }),
                        .STRING => try map.put(allocator, name, .{ .STRING = "" }),
                        .INT => try map.put(allocator, name, .{ .INT = 0 }),
                        .HEX => try map.put(allocator, name, .{ .HEX = "" }),
                    }
                } else {
                    try map.put(allocator, name, .{ .BOOL = false });
                }
            }
            continue;
        }

        const eq_idx = std.mem.indexOfScalar(u8, trimmed, '=') orelse continue;
        const key_raw = std.mem.trim(u8, trimmed[0..eq_idx], " \t");
        const val_raw = std.mem.trim(u8, trimmed[eq_idx + 1 ..], " \t");

        const name = if (std.mem.startsWith(u8, key_raw, "CONFIG_"))
            key_raw["CONFIG_".len..]
        else
            key_raw;
        if (name.len == 0) continue;

        if (opt_types.get(name)) |opt_type| {
            switch (opt_type) {
                .BOOL => {
                    const b_val = std.mem.eql(u8, val_raw, "y") or std.mem.eql(u8, val_raw, "1");
                    try map.put(allocator, name, .{ .BOOL = b_val });
                },
                .TRISTATE => {
                    const tri_val: @TypeOf(@as(OptValue, undefined).TRISTATE) =
                        if (std.mem.eql(u8, val_raw, "y") or std.mem.eql(u8, val_raw, "m") or std.mem.eql(u8, val_raw, "1"))
                            .yes
                        else
                            .no;
                    try map.put(allocator, name, .{ .TRISTATE = tri_val });
                },
                .STRING => {
                    const str = try unquoteString(allocator, val_raw);
                    try map.put(allocator, name, .{ .STRING = str });
                },
                .INT => {
                    const int_val = std.fmt.parseInt(i64, val_raw, 0) catch 0;
                    try map.put(allocator, name, .{ .INT = int_val });
                },
                .HEX => {
                    var hex_val = val_raw;
                    if (std.mem.startsWith(u8, hex_val, "0x") or std.mem.startsWith(u8, hex_val, "0X")) {
                        hex_val = hex_val[2..];
                    }
                    try map.put(allocator, name, .{ .HEX = hex_val });
                },
            }
        } else {
            if (std.mem.eql(u8, val_raw, "y") or std.mem.eql(u8, val_raw, "1")) {
                try map.put(allocator, name, .{ .BOOL = true });
            } else if (std.mem.eql(u8, val_raw, "n") or std.mem.eql(u8, val_raw, "0")) {
                try map.put(allocator, name, .{ .BOOL = false });
            } else if (val_raw.len >= 2 and val_raw[0] == '"' and val_raw[val_raw.len - 1] == '"') {
                const str = try unquoteString(allocator, val_raw);
                try map.put(allocator, name, .{ .STRING = str });
            } else if (std.fmt.parseInt(i64, val_raw, 0)) |int_val| {
                try map.put(allocator, name, .{ .INT = int_val });
            } else |_| {
                try map.put(allocator, name, .{ .STRING = val_raw });
            }
        }
    }
}

fn unquoteString(allocator: std.mem.Allocator, raw: []const u8) ![]const u8 {
    if (raw.len >= 2 and raw[0] == '"' and raw[raw.len - 1] == '"') {
        const inner = raw[1 .. raw.len - 1];
        if (std.mem.indexOfScalar(u8, inner, '\\') == null) {
            return inner;
        }
        var buf = try allocator.alloc(u8, inner.len);
        var i: usize = 0;
        var j: usize = 0;
        while (i < inner.len) {
            if (inner[i] == '\\' and i + 1 < inner.len) {
                i += 1;
                buf[j] = inner[i];
            } else {
                buf[j] = inner[i];
            }
            j += 1;
            i += 1;
        }
        return buf[0..j];
    }
    return raw;
}

/// Builder struct that parses Kconfig lines and Kbuild sources during `zig build update-src`.
pub const Wip = struct {
    gpa: std.mem.Allocator,
    io: std.Io = undefined,
    basedir: std.Io.Dir = undefined,
    mainmenu: ?[]const u8 = null,
    source_cb: ?SourceCallback = null,
    cfile_map: ?std.StringHashMap(std.ArrayList([]const u8)) = null,
    current_guard: ?[]const u8 = null,
    current_file: ?[]const u8 = null,

    options: std.ArrayList(Option) = .empty,
    option_has_type: bool = false,
    option: Option = .{ .type = undefined },
    option_deps: std.ArrayList(Dependency) = .empty,
    option_selects: std.ArrayList([]const u8) = .empty,
    help: std.ArrayList(u8) = .empty,
    menus: std.ArrayList(Menu) = .empty,
    comments: std.ArrayList(Comment) = .empty,
    cfiles: std.ArrayList(CFile) = .empty,

    menu_stack: std.ArrayList(Index) = .empty,
    menu_deps_stack: std.ArrayList(std.ArrayList([]const u8)) = .empty,
    if_stack: std.ArrayList([]const u8) = .empty,

    in_choice: bool = false,
    choice_default: ?[]const u8 = null,
    choice_depends: std.ArrayList([]const u8) = .empty,

    state: enum {
        init,
        config,
        help,
        choice,
        menu,
        comment,
        finished,
    } = .init,
    verbose: bool = false,

    pub const SourceCallback = struct {
        context: *anyopaque,
        source_cb: *const fn (context: *anyopaque, wip: *Wip, source_path: []const u8) anyerror!void,

        pub fn call(self: SourceCallback, wip: *Wip, source_path: []const u8) anyerror!void {
            return self.source_cb(self.context, wip, source_path);
        }

        pub fn init(
            context: anytype,
            comptime func: anytype,
        ) SourceCallback {
            const Ptr = @TypeOf(context);
            const gen = struct {
                fn wrapper(c: *anyopaque, wip: *Wip, source_path: []const u8) anyerror!void {
                    if (comptime Ptr == *anyopaque or Ptr == ?*anyopaque) {
                        return func(c, wip, source_path);
                    } else {
                        const typed_ctx: Ptr = @ptrCast(@alignCast(c));
                        return func(typed_ctx, wip, source_path);
                    }
                }
            };
            return .{
                .context = @ptrCast(context),
                .source_cb = gen.wrapper,
            };
        }
    };

    pub fn init(gpa: std.mem.Allocator, io: std.Io, basedir: std.Io.Dir) Wip {
        return .{
            .gpa = gpa,
            .io = io,
            .basedir = basedir,
            .cfile_map = std.StringHashMap(std.ArrayList([]const u8)).init(gpa),
        };
    }

    pub fn setGuard(self: *Wip, guard: ?[]const u8) void {
        if (self.current_guard) |old| self.gpa.free(old);
        self.current_guard = guard;
    }

    pub fn deinit(self: *Wip) void {
        if (self.mainmenu) |m| self.gpa.free(m);
        self.mainmenu = null;
        self.setGuard(null);
        self.current_file = null;

        // Clean up in-flight option if not finished
        if (self.option.name.len > 0) self.gpa.free(self.option.name);
        if (self.option.prompt) |p| self.gpa.free(p);
        if (self.option.default) |d| {
            switch (d) {
                .STRING => |s| self.gpa.free(s),
                .HEX => |h| self.gpa.free(h),
                else => {},
            }
        }
        if (self.option.range) |r| {
            if (r.min.symbolOrNull()) |s| self.gpa.free(s);
            if (r.max.symbolOrNull()) |s| self.gpa.free(s);
        }
        for (self.option_deps.items) |dep| self.gpa.free(dep.option);
        self.option_deps.deinit(self.gpa);
        for (self.option_selects.items) |sel| self.gpa.free(sel);
        self.option_selects.deinit(self.gpa);
        for (self.option.depdendencies) |dep| self.gpa.free(dep.option);
        if (self.option.depdendencies.len > 0) self.gpa.free(self.option.depdendencies);
        for (self.option.selects) |sel| self.gpa.free(sel);
        if (self.option.selects.len > 0) self.gpa.free(self.option.selects);
        if (self.option.help.len > 0) self.gpa.free(self.option.help);
        self.option = .{ .type = undefined };

        self.help.deinit(self.gpa);

        // If finalize was NOT called, free unfinished options/menus/comments/cfiles:
        for (self.options.items) |opt| {
            if (opt.name.len > 0) self.gpa.free(opt.name);
            if (opt.prompt) |p| self.gpa.free(p);
            if (opt.default) |d| {
                switch (d) {
                    .STRING => |s| self.gpa.free(s),
                    .HEX => |h| self.gpa.free(h),
                    else => {},
                }
            }
            for (opt.depdendencies) |dep| self.gpa.free(dep.option);
            if (opt.depdendencies.len > 0) self.gpa.free(opt.depdendencies);
            for (opt.selects) |sel| self.gpa.free(sel);
            if (opt.selects.len > 0) self.gpa.free(opt.selects);
            if (opt.range) |r| {
                if (r.min.symbolOrNull()) |s| self.gpa.free(s);
                if (r.max.symbolOrNull()) |s| self.gpa.free(s);
            }
            if (opt.help.len > 0) self.gpa.free(opt.help);
        }
        self.options.deinit(self.gpa);

        for (self.menus.items) |menu| {
            if (menu.name.len > 0) self.gpa.free(menu.name);
            for (menu.depdendencies) |dep| self.gpa.free(dep.option);
            if (menu.depdendencies.len > 0) self.gpa.free(menu.depdendencies);
        }
        self.menus.deinit(self.gpa);

        for (self.comments.items) |comment| {
            if (comment.prompt.len > 0) self.gpa.free(comment.prompt);
            for (comment.depdendencies) |dep| self.gpa.free(dep.option);
            if (comment.depdendencies.len > 0) self.gpa.free(comment.depdendencies);
        }
        self.comments.deinit(self.gpa);

        for (self.cfiles.items) |cfile| {
            self.gpa.free(cfile.name);
            for (cfile.conditions) |cond| self.gpa.free(cond);
            if (cfile.conditions.len > 0) self.gpa.free(cfile.conditions);
        }
        self.cfiles.deinit(self.gpa);

        // Clean up stacks
        self.menu_stack.deinit(self.gpa);
        for (self.menu_deps_stack.items) |*lvl| {
            for (lvl.items) |dep| self.gpa.free(dep);
            lvl.deinit(self.gpa);
        }
        self.menu_deps_stack.deinit(self.gpa);

        for (self.if_stack.items) |cond| self.gpa.free(cond);
        self.if_stack.deinit(self.gpa);

        if (self.choice_default) |d| self.gpa.free(d);
        self.choice_default = null;
        for (self.choice_depends.items) |dep| self.gpa.free(dep);
        self.choice_depends.deinit(self.gpa);

        if (self.cfile_map) |*map| {
            var iter = map.iterator();
            while (iter.next()) |entry| {
                self.gpa.free(entry.key_ptr.*);
                for (entry.value_ptr.items) |c| self.gpa.free(c);
                entry.value_ptr.deinit(self.gpa);
            }
            map.deinit();
            self.cfile_map = null;
        }
    }

    fn addFileCondition(self: *Wip, target: []const u8, cond: []const u8, guard: ?[]const u8) !void {
        if (self.cfile_map == null) {
            self.cfile_map = std.StringHashMap(std.ArrayList([]const u8)).init(self.gpa);
        }
        const clean_cond = if (std.mem.startsWith(u8, cond, "CONFIG_"))
            cond["CONFIG_".len..]
        else
            cond;

        const gop = try self.cfile_map.?.getOrPut(target);
        if (!gop.found_existing) {
            gop.key_ptr.* = try self.gpa.dupe(u8, target);
            gop.value_ptr.* = std.ArrayList([]const u8).empty;
        }

        var exists = false;
        for (gop.value_ptr.items) |c| {
            if (std.mem.eql(u8, c, clean_cond)) {
                exists = true;
                break;
            }
        }
        if (!exists) {
            try gop.value_ptr.append(self.gpa, try self.gpa.dupe(u8, clean_cond));
        }

        if (guard) |g| {
            var guard_exists = false;
            for (gop.value_ptr.items) |c| {
                if (std.mem.eql(u8, c, g)) {
                    guard_exists = true;
                    break;
                }
            }
            if (!guard_exists) {
                try gop.value_ptr.append(self.gpa, try self.gpa.dupe(u8, g));
            }
        }
    }

    pub fn parseKbuildLine(
        self: *Wip,
        line: []const u8,
        input_dir_stripped: []const u8,
        vars: *std.StringHashMap([]const u8),
    ) !void {
        const trimmed = std.mem.trim(u8, line, &std.ascii.whitespace);
        if (trimmed.len == 0 or std.mem.startsWith(u8, trimmed, "#")) return;

        // Check for ifeq / ifneq conditional directives
        if (std.mem.startsWith(u8, trimmed, "ifeq ") or std.mem.startsWith(u8, trimmed, "ifneq ")) {
            const is_eq = std.mem.startsWith(u8, trimmed, "ifeq ");
            const rest = std.mem.trim(u8, trimmed[5..], &std.ascii.whitespace);
            if (std.mem.startsWith(u8, rest, "(") and std.mem.endsWith(u8, rest, ")")) {
                const inner = rest[1 .. rest.len - 1];
                if (std.mem.indexOf(u8, inner, ",")) |comma_pos| {
                    const arg1 = std.mem.trim(u8, inner[0..comma_pos], &std.ascii.whitespace);
                    const arg2 = std.mem.trim(u8, inner[comma_pos + 1 ..], &std.ascii.whitespace);
                    if (std.mem.eql(u8, arg2, "y") and std.mem.startsWith(u8, arg1, "$(") and std.mem.endsWith(u8, arg1, ")")) {
                        var sym = arg1[2 .. arg1.len - 1];
                        if (std.mem.startsWith(u8, sym, "CONFIG_")) {
                            sym = sym["CONFIG_".len..];
                        }
                        if (is_eq) {
                            self.setGuard(try self.gpa.dupe(u8, sym));
                        } else {
                            self.setGuard(try std.fmt.allocPrint(self.gpa, "!{s}", .{sym}));
                        }
                        return;
                    }
                }
            }
            return;
        }

        if (std.mem.eql(u8, trimmed, "else")) {
            if (self.current_guard) |g| {
                if (std.mem.startsWith(u8, g, "!")) {
                    self.setGuard(try self.gpa.dupe(u8, g[1..]));
                } else {
                    self.setGuard(try std.fmt.allocPrint(self.gpa, "!{s}", .{g}));
                }
            }
            return;
        }

        if (std.mem.eql(u8, trimmed, "endif")) {
            self.setGuard(null);
            return;
        }

        // Check for variable assignment: VAR := VAL
        if (std.mem.indexOf(u8, trimmed, ":=")) |pos| {
            const var_name = std.mem.trim(u8, trimmed[0..pos], &std.ascii.whitespace);
            const var_val = std.mem.trim(u8, trimmed[pos + 2 ..], &std.ascii.whitespace);
            const gop = try vars.getOrPut(var_name);
            if (!gop.found_existing) {
                gop.key_ptr.* = try vars.allocator.dupe(u8, var_name);
            } else {
                vars.allocator.free(gop.value_ptr.*);
            }
            gop.value_ptr.* = try vars.allocator.dupe(u8, var_val);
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
        self: *Wip,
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
        self: *Wip,
        token: []const u8,
        cond: []const u8,
        input_dir_stripped: []const u8,
    ) !void {
        if (!std.mem.endsWith(u8, token, ".o")) return;
        const obj_base = token[0 .. token.len - 2];

        const should_apply_guard = blk: {
            if (self.current_guard == null) break :blk false;
            if (self.current_file) |cf| {
                break :blk std.mem.startsWith(u8, obj_base, cf);
            }
            break :blk true;
        };
        const active_guard = if (should_apply_guard) self.current_guard else null;

        {
            const rel_c = if (input_dir_stripped.len > 0)
                try std.fmt.allocPrint(self.gpa, "{s}/{s}.c", .{ input_dir_stripped, obj_base })
            else
                try std.fmt.allocPrint(self.gpa, "{s}.c", .{obj_base});
            defer self.gpa.free(rel_c);

            if (self.basedir.access(self.io, rel_c, .{})) |_| {
                try self.addFileCondition(rel_c, cond, active_guard);
                return;
            } else |_| {}
        }

        {
            const rel_s = if (input_dir_stripped.len > 0)
                try std.fmt.allocPrint(self.gpa, "{s}/{s}.S", .{ input_dir_stripped, obj_base })
            else
                try std.fmt.allocPrint(self.gpa, "{s}.S", .{obj_base});
            defer self.gpa.free(rel_s);

            if (self.basedir.access(self.io, rel_s, .{})) |_| {
                try self.addFileCondition(rel_s, cond, active_guard);
                return;
            } else |_| {}
        }
    }

    pub fn toCFileList(self: *Wip) ![]CFile {
        if (self.cfiles.items.len > 0) return self.cfiles.items;
        if (self.cfile_map == null) return &.{};

        var iter = self.cfile_map.?.iterator();
        while (iter.next()) |entry| {
            const fname = entry.key_ptr.*;
            var conds = entry.value_ptr.*;

            var has_y = false;
            for (conds.items) |c| {
                if (std.mem.eql(u8, c, "y")) {
                    has_y = true;
                    break;
                }
            }

            const final_conds = if (has_y) blk: {
                for (conds.items) |c| {
                    self.gpa.free(c);
                }
                conds.deinit(self.gpa);
                break :blk @as([]const []const u8, &.{});
            } else blk: {
                std.mem.sort([]const u8, conds.items, {}, struct {
                    fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                        return std.mem.order(u8, a, b) == .lt;
                    }
                }.lessThan);
                break :blk try conds.toOwnedSlice(self.gpa);
            };

            try self.cfiles.append(self.gpa, .{
                .name = fname,
                .conditions = final_conds,
            });
        }

        self.cfile_map.?.deinit();
        self.cfile_map = null;

        std.mem.sort(CFile, self.cfiles.items, {}, struct {
            fn lessThan(_: void, a: CFile, b: CFile) bool {
                return std.mem.order(u8, a.name, b.name) == .lt;
            }
        }.lessThan);

        return self.cfiles.items;
    }

    fn appendMenuOrCommentDeps(self: *Wip, target_deps: *[]const Dependency, expr: []const u8) !void {
        const old_deps = target_deps.*;
        var deps = std.ArrayList(Dependency).empty;
        errdefer {
            for (deps.items[old_deps.len..]) |d| self.gpa.free(d.option);
            deps.deinit(self.gpa);
        }
        try deps.appendSlice(self.gpa, old_deps);
        try self.extractSymbolsToDeps(expr, &deps);
        target_deps.* = if (deps.items.len > 0)
            try deps.toOwnedSlice(self.gpa)
        else
            &.{};
        if (old_deps.len > 0) self.gpa.free(old_deps);
    }

    pub const ParseKConfigError = error{
        OutOfMemory,
        TypeNotKnown,
        Malformed,
        TODO,
        Finished,
    };

    /// Feeds a chunk of Kconfig text (or file content) into the parser.
    pub fn parseKconfigLine(self: *Wip, bytes: []const u8) anyerror!void {
        if (self.state == .finished) return error.Finished;
        var split = std.mem.splitAny(u8, bytes, "\r\n");

        line: while (split.next()) |line| {
            if (self.verbose) std.log.debug("Kconfig line: {s}", .{line});

            const trimmed_line = std.mem.trim(u8, line, &std.ascii.whitespace);
            if (std.mem.startsWith(u8, trimmed_line, "#")) {
                continue :line;
            }

            if (trimmed_line.len == 0) {
                if (self.state == .help) try self.help.append(self.gpa, '\n');
                continue :line;
            }

            if (self.state == .help) {
                if (line.len == 0 or line[0] == ' ' or line[0] == '\t') {
                    try self.help.appendSlice(self.gpa, trimmed_line);
                    try self.help.append(self.gpa, '\n');
                    continue :line;
                } else {
                    try self.finishBlock();
                }
            }

            const line_no_comment = if (std.mem.find(u8, trimmed_line, "#")) |pos|
                std.mem.trim(u8, trimmed_line[0..pos], &std.ascii.whitespace)
            else
                trimmed_line;

            // Handle 'comment "prompt"'
            if (std.mem.startsWith(u8, trimmed_line, "comment ")) {
                try self.finishBlock();
                const rest = std.mem.trim(u8, trimmed_line["comment ".len..], &std.ascii.whitespace);
                const title = try self.getId(rest);
                errdefer self.gpa.free(title);
                var comment_deps = std.ArrayList(Dependency).empty;
                errdefer {
                    for (comment_deps.items) |d| self.gpa.free(d.option);
                    comment_deps.deinit(self.gpa);
                }
                for (self.if_stack.items) |cond| {
                    try self.extractSymbolsToDeps(cond, &comment_deps);
                }
                for (self.menu_deps_stack.items) |menu_level| {
                    for (menu_level.items) |cond| {
                        try self.extractSymbolsToDeps(cond, &comment_deps);
                    }
                }
                const c_deps = if (comment_deps.items.len > 0)
                    try comment_deps.toOwnedSlice(self.gpa)
                else
                    &.{};
                try self.comments.append(self.gpa, .{
                    .prompt = title,
                    .depdendencies = c_deps,
                });
                self.state = .comment;
                continue :line;
            }

            // Handle 'menu "title"'
            if (std.mem.startsWith(u8, trimmed_line, "menu ")) {
                try self.finishBlock();
                const rest = std.mem.trim(u8, trimmed_line["menu ".len..], &std.ascii.whitespace);
                const title = try self.getId(rest);
                errdefer self.gpa.free(title);
                var menu_initial_deps = std.ArrayList(Dependency).empty;
                errdefer {
                    for (menu_initial_deps.items) |d| self.gpa.free(d.option);
                    menu_initial_deps.deinit(self.gpa);
                }
                for (self.if_stack.items) |cond| {
                    try self.extractSymbolsToDeps(cond, &menu_initial_deps);
                }
                const m_deps = if (menu_initial_deps.items.len > 0)
                    try menu_initial_deps.toOwnedSlice(self.gpa)
                else
                    &.{};
                try self.menus.append(self.gpa, .{
                    .name = title,
                    .depdendencies = m_deps,
                });
                const menu_idx: Index = @intCast(self.menus.items.len - 1);
                try self.menu_stack.append(self.gpa, menu_idx);
                const new_level = std.ArrayList([]const u8).empty;
                try self.menu_deps_stack.append(self.gpa, new_level);
                self.state = .menu;
                continue :line;
            }

            if (std.mem.eql(u8, line_no_comment, "endmenu") or std.mem.startsWith(u8, line_no_comment, "endmenu ")) {
                try self.finishBlock();
                _ = self.menu_stack.pop();
                if (self.menu_deps_stack.pop()) |popped| {
                    var p = popped;
                    for (p.items) |dep| self.gpa.free(dep);
                    p.deinit(self.gpa);
                }
                self.state = .init;
                continue :line;
            }

            // Handle 'choice' ... 'endchoice'
            if (std.mem.eql(u8, line_no_comment, "choice") or std.mem.startsWith(u8, line_no_comment, "choice ")) {
                try self.finishBlock();
                self.in_choice = true;
                if (self.choice_default) |d| self.gpa.free(d);
                self.choice_default = null;
                for (self.choice_depends.items) |dep| self.gpa.free(dep);
                self.choice_depends.clearRetainingCapacity();
                self.state = .choice;
                continue :line;
            }

            if (std.mem.eql(u8, line_no_comment, "endchoice") or std.mem.startsWith(u8, line_no_comment, "endchoice ")) {
                try self.finishBlock();
                self.in_choice = false;
                if (self.choice_default) |d| self.gpa.free(d);
                self.choice_default = null;
                for (self.choice_depends.items) |dep| self.gpa.free(dep);
                self.choice_depends.clearRetainingCapacity();
                self.state = .init;
                continue :line;
            }

            // Handle 'if <condition>' ... 'endif'
            if (std.mem.startsWith(u8, trimmed_line, "if ")) {
                try self.finishBlock();
                const cond = std.mem.trim(u8, trimmed_line["if ".len..], &std.ascii.whitespace);
                try self.if_stack.append(self.gpa, try self.gpa.dupe(u8, cond));
                continue :line;
            }

            if (std.mem.eql(u8, line_no_comment, "endif") or std.mem.startsWith(u8, line_no_comment, "endif ")) {
                try self.finishBlock();
                if (self.if_stack.pop()) |popped| {
                    self.gpa.free(popped);
                }
                continue :line;
            }

            // Handle 'source <path>'
            if (std.mem.startsWith(u8, line_no_comment, "source") and
                line_no_comment.len > "source".len and
                (line_no_comment["source".len] == ' ' or line_no_comment["source".len] == '\t'))
            {
                try self.finishBlock();
                const rest = std.mem.trim(u8, line_no_comment["source".len..], &std.ascii.whitespace);
                const source_path = try self.getId(rest);
                defer self.gpa.free(source_path);
                if (self.source_cb) |cb| {
                    try cb.call(self, source_path);
                    try self.finishBlock();
                }
                continue :line;
            }

            // Handle 'mainmenu <title>'
            if (std.mem.startsWith(u8, line_no_comment, "mainmenu") and
                line_no_comment.len > "mainmenu".len and
                (line_no_comment["mainmenu".len] == ' ' or line_no_comment["mainmenu".len] == '\t'))
            {
                try self.finishBlock();
                const rest = std.mem.trim(u8, line_no_comment["mainmenu".len..], &std.ascii.whitespace);
                const title = try self.getId(rest);
                if (self.mainmenu) |old| self.gpa.free(old);
                self.mainmenu = title;
                continue :line;
            }

            // Handle 'config <NAME>'
            if (std.mem.startsWith(u8, trimmed_line, "config ")) {
                try self.finishBlock();
                self.option.name = try self.getId(trimmed_line["config ".len..]);
                if (self.menu_stack.items.len > 0) {
                    self.option.menu = self.menu_stack.getLast();
                }
                // Inherit active 'if' block conditions
                for (self.if_stack.items) |cond| {
                    try self.parseExprDependencies(cond);
                }
                // Inherit active menu conditions
                for (self.menu_deps_stack.items) |menu_level| {
                    for (menu_level.items) |cond| {
                        try self.parseExprDependencies(cond);
                    }
                }
                // Inherit choice conditions
                if (self.in_choice) {
                    for (self.choice_depends.items) |cond| {
                        try self.parseExprDependencies(cond);
                    }
                    if (self.choice_default) |def_sym| {
                        if (std.mem.eql(u8, self.option.name, def_sym)) {
                            self.option.default = .{ .BOOL = true };
                        } else {
                            self.option.default = .{ .BOOL = false };
                        }
                    }
                }
                self.state = .config;
                continue :line;
            }

            // Option type definitions
            inline for (&.{
                .{ "bool", OptType.BOOL },
                .{ "int", OptType.INT },
                .{ "string", OptType.STRING },
                .{ "tristate", OptType.TRISTATE },
                .{ "hex", OptType.HEX },
            }) |typet| {
                if ((self.state == .config or self.state == .choice) and std.mem.startsWith(u8, trimmed_line, typet[0])) {
                    if (trimmed_line.len == typet[0].len or trimmed_line[typet[0].len] == ' ' or trimmed_line[typet[0].len] == '\t' or trimmed_line[typet[0].len] == '#') {
                        const rest = trimmed_line[typet[0].len..];
                        self.option_has_type = true;
                        self.option.type = typet[1];
                        const rest_clean = std.mem.trim(u8, if (std.mem.find(u8, rest, "#")) |pos| rest[0..pos] else rest, &std.ascii.whitespace);
                        if (rest_clean.len > 0) {
                            if (self.option.prompt) |old| self.gpa.free(old);
                            self.option.prompt = try self.getId(rest_clean);
                        }
                        continue :line;
                    }
                }
            }

            // Handle 'prompt "..."' inside choice or config
            if (std.mem.startsWith(u8, trimmed_line, "prompt ")) {
                const rest = std.mem.trim(u8, trimmed_line["prompt ".len..], &std.ascii.whitespace);
                if (self.state == .config) {
                    if (self.option.prompt) |old| self.gpa.free(old);
                    self.option.prompt = try self.getId(rest);
                }
                continue :line;
            }

            // Handle 'default <VAL>'
            if (std.mem.startsWith(u8, trimmed_line, "default ")) {
                const rest = trimmed_line["default ".len..];
                const rest_no_comment = std.mem.trim(u8, if (std.mem.find(u8, rest, "#")) |endpos|
                    rest[0..endpos]
                else
                    rest, &std.ascii.whitespace);

                if (self.in_choice and (self.state == .choice or self.state == .init)) {
                    if (self.choice_default) |old| self.gpa.free(old);
                    self.choice_default = try self.getId(rest_no_comment);
                    continue :line;
                }

                if (!self.option_has_type) return error.TypeNotKnown;
                if (self.option.default) |old| {
                    switch (old) {
                        .STRING => |s| self.gpa.free(s),
                        .HEX => |h| self.gpa.free(h),
                        else => {},
                    }
                }
                switch (self.option.type) {
                    .BOOL => {
                        if (std.mem.eql(u8, rest_no_comment, "y")) {
                            self.option.default = .{ .BOOL = true };
                            continue :line;
                        }
                        if (std.mem.eql(u8, rest_no_comment, "n")) {
                            self.option.default = .{ .BOOL = false };
                            continue :line;
                        }
                        if (self.choice_default) |def_sym| {
                            self.option.default = .{ .BOOL = std.mem.eql(u8, self.option.name, def_sym) };
                        } else {
                            self.option.default = .{ .BOOL = false };
                        }
                    },
                    .INT => {
                        const intval = if (std.mem.startsWith(u8, rest_no_comment, "0x") or std.mem.startsWith(u8, rest_no_comment, "0X"))
                            std.fmt.parseInt(i64, rest_no_comment[2..], 16) catch 0
                        else
                            std.fmt.parseInt(i64, rest_no_comment, 10) catch 0;

                        self.option.default = .{ .INT = intval };
                    },
                    .STRING => {
                        const strval = try self.getId(rest_no_comment);
                        self.option.default = .{ .STRING = strval };
                    },
                    .HEX => {
                        const hexval = try self.getId(rest_no_comment);
                        self.option.default = .{ .HEX = hexval };
                    },
                    else => {},
                }
                continue :line;
            }

            // Handle 'depends on <EXPR>'
            if (std.mem.startsWith(u8, trimmed_line, "depends on ")) {
                const expr = std.mem.trim(u8, trimmed_line["depends on ".len..], &std.ascii.whitespace);
                if (self.state == .config) {
                    try self.parseExprDependencies(expr);
                } else if (self.in_choice or self.state == .choice) {
                    try self.choice_depends.append(self.gpa, try self.gpa.dupe(u8, expr));
                } else if (self.state == .comment) {
                    if (self.comments.items.len > 0) {
                        try self.appendMenuOrCommentDeps(&self.comments.items[self.comments.items.len - 1].depdendencies, expr);
                    }
                } else if (self.state == .menu) {
                    if (self.menus.items.len > 0) {
                        try self.appendMenuOrCommentDeps(&self.menus.items[self.menus.items.len - 1].depdendencies, expr);
                    }
                    if (self.menu_deps_stack.items.len > 0) {
                        try self.menu_deps_stack.items[self.menu_deps_stack.items.len - 1].append(self.gpa, try self.gpa.dupe(u8, expr));
                    }
                } else {
                    if (self.menu_deps_stack.items.len > 0) {
                        try self.menu_deps_stack.items[self.menu_deps_stack.items.len - 1].append(self.gpa, try self.gpa.dupe(u8, expr));
                        if (self.menus.items.len > 0) {
                            try self.appendMenuOrCommentDeps(&self.menus.items[self.menus.items.len - 1].depdendencies, expr);
                        }
                    }
                }
                continue :line;
            }

            // Handle 'select <SYM>'
            if (std.mem.startsWith(u8, trimmed_line, "select ")) {
                const rest = std.mem.trim(u8, trimmed_line["select ".len..], &std.ascii.whitespace);
                const sym = if (std.mem.find(u8, rest, " ")) |sp| rest[0..sp] else rest;
                try self.addSelect(sym);
                continue :line;
            }

            // Handle 'range <min> <max>'
            if ((std.mem.startsWith(u8, line_no_comment, "range ") or std.mem.startsWith(u8, line_no_comment, "range\t")) or
                (std.mem.startsWith(u8, trimmed_line, "range ") or std.mem.startsWith(u8, trimmed_line, "range\t")))
            {
                const line_range = line_no_comment;
                const rest = std.mem.trim(u8, line_range["range".len..], &std.ascii.whitespace);
                var tokens = std.mem.tokenizeAny(u8, rest, &std.ascii.whitespace);
                if (tokens.next()) |min_s| {
                    if (tokens.next()) |max_s| {
                        const min_b = try self.parseBound(min_s);
                        errdefer if (min_b.symbolOrNull()) |s| self.gpa.free(s);
                        const max_b = try self.parseBound(max_s);
                        if (self.option.range) |old_r| {
                            if (old_r.min.symbolOrNull()) |s| self.gpa.free(s);
                            if (old_r.max.symbolOrNull()) |s| self.gpa.free(s);
                        }
                        self.option.range = .{ .min = min_b, .max = max_b };
                    }
                }
                continue :line;
            }

            // Handle 'help'
            if (std.mem.startsWith(u8, line, "\thelp") or std.mem.eql(u8, trimmed_line, "help")) {
                self.state = .help;
                continue :line;
            }

            if (self.state == .choice) {
                continue :line;
            }

            if (self.state == .comment or self.state == .menu) {
                self.state = .init;
            }

            std.log.err("state: {} unknown line:\"{f}\"", .{ self.state, std.zig.fmtString(line) });
            return error.TODO;
        }
    }

    /// Finalizes parsing, performs topological sort, populates cfiles, and returns the finished KConfig.
    /// Caller owns the returned KConfig and must deinit it with final_config.deinit(allocator).
    pub fn finalize(self: *Wip) !KConfig {
        try self.finishBlock();
        if (self.cfiles.items.len == 0 and self.cfile_map != null) {
            _ = try self.toCFileList();
        }
        const final_cfiles = try self.cfiles.toOwnedSlice(self.gpa);
        self.cfiles = .empty;

        const sorted_options = if (self.options.items.len > 1) blk: {
            const sorted = try topologicalSort(self.gpa, self.options.items);
            self.options.deinit(self.gpa);
            break :blk sorted;
        } else blk: {
            break :blk try self.options.toOwnedSlice(self.gpa);
        };
        self.options = .empty;

        const final_menus = try self.menus.toOwnedSlice(self.gpa);
        self.menus = .empty;

        const final_comments = try self.comments.toOwnedSlice(self.gpa);
        self.comments = .empty;

        const final_mainmenu = self.mainmenu;
        self.mainmenu = null;

        self.state = .finished;

        return KConfig{
            .mainmenu = final_mainmenu,
            .options = sorted_options,
            .menus = final_menus,
            .comments = final_comments,
            .cfiles = final_cfiles,
        };
    }

    /// Converts the WIP state into the final immutable `KConfig` instance.
    pub fn config(self: Wip) KConfig {
        return .{
            .mainmenu = self.mainmenu,
            .options = self.options.items,
            .menus = self.menus.items,
            .comments = self.comments.items,
            .cfiles = self.cfiles.items,
        };
    }

    fn parseBound(self: *Wip, token: []const u8) !Range.Bound {
        const trimmed = std.mem.trim(u8, token, &std.ascii.whitespace);
        const unquoted = if (trimmed.len >= 2 and
            ((trimmed[0] == '"' and trimmed[trimmed.len - 1] == '"') or
                (trimmed[0] == '\'' and trimmed[trimmed.len - 1] == '\'')))
            trimmed[1 .. trimmed.len - 1]
        else
            trimmed;

        if (std.fmt.parseInt(i64, unquoted, 0)) |val| {
            return .{ .int = val };
        } else |_| {
            const sym = if (std.mem.startsWith(u8, unquoted, "CONFIG_"))
                unquoted["CONFIG_".len..]
            else
                unquoted;
            return .{ .symbol = try self.gpa.dupe(u8, sym) };
        }
    }

    fn getId(self: Wip, bytes: []const u8) ![]u8 {
        const trimmed = std.mem.trim(u8, bytes, &std.ascii.whitespace);
        var slice = trimmed;

        if (slice.len >= 2) {
            if ((slice[0] == '"' and slice[slice.len - 1] == '"') or
                (slice[0] == '\'' and slice[slice.len - 1] == '\''))
            {
                slice = slice[1 .. slice.len - 1];
            } else if (std.mem.find(u8, slice, "\"")) |startpos| {
                if (std.mem.find(u8, slice[startpos + 1 ..], "\"")) |endpos| {
                    slice = slice[startpos + 1 .. startpos + 1 + endpos];
                }
            } else if (std.mem.find(u8, slice, "'")) |startpos| {
                if (std.mem.find(u8, slice[startpos + 1 ..], "'")) |endpos| {
                    slice = slice[startpos + 1 .. startpos + 1 + endpos];
                }
            }
        }

        if (std.mem.find(u8, slice, "#")) |hash_pos| {
            slice = std.mem.trim(u8, slice[0..hash_pos], &std.ascii.whitespace);
        }

        var unescaped = std.ArrayList(u8).empty;
        errdefer unescaped.deinit(self.gpa);
        var i: usize = 0;
        while (i < slice.len) {
            if (slice[i] == '\\' and i + 1 < slice.len) {
                switch (slice[i + 1]) {
                    'n' => try unescaped.append(self.gpa, '\n'),
                    't' => try unescaped.append(self.gpa, '\t'),
                    'r' => try unescaped.append(self.gpa, '\r'),
                    '\\', '"', '\'' => try unescaped.append(self.gpa, slice[i + 1]),
                    else => {
                        try unescaped.append(self.gpa, slice[i]);
                        try unescaped.append(self.gpa, slice[i + 1]);
                    },
                }
                i += 2;
            } else {
                try unescaped.append(self.gpa, slice[i]);
                i += 1;
            }
        }
        return try unescaped.toOwnedSlice(self.gpa);
    }

    fn addOptionDependency(self: *Wip, opt_name: []const u8, negated: bool) !void {
        if (opt_name.len == 0) return;
        if (std.mem.eql(u8, opt_name, "y") or std.mem.eql(u8, opt_name, "n") or std.mem.eql(u8, opt_name, "m")) return;

        const clean_name = if (std.mem.startsWith(u8, opt_name, "CONFIG_"))
            opt_name["CONFIG_".len..]
        else
            opt_name;

        for (self.option_deps.items) |dep| {
            if (std.mem.eql(u8, dep.option, clean_name)) return;
        }

        try self.option_deps.append(self.gpa, .{
            .option = try self.gpa.dupe(u8, clean_name),
            .negated = negated,
        });
    }

    fn parseExprDependencies(self: *Wip, expr: []const u8) !void {
        var i: usize = 0;
        while (i < expr.len) {
            while (i < expr.len and !std.ascii.isAlphanumeric(expr[i]) and expr[i] != '_') : (i += 1) {}
            if (i >= expr.len) break;
            const start = i;
            var is_negated = false;
            var j = start;
            while (j > 0) {
                j -= 1;
                if (expr[j] == '!') {
                    is_negated = true;
                    break;
                } else if (!std.ascii.isWhitespace(expr[j])) {
                    break;
                }
            }
            while (i < expr.len and (std.ascii.isAlphanumeric(expr[i]) or expr[i] == '_')) : (i += 1) {}
            const token = expr[start..i];
            if (!std.ascii.isDigit(token[0])) {
                try self.addOptionDependency(token, is_negated);
            }
        }
    }

    fn extractSymbolsToDeps(self: *Wip, expr: []const u8, deps: *std.ArrayList(Dependency)) !void {
        var i: usize = 0;
        while (i < expr.len) {
            while (i < expr.len and !std.ascii.isAlphanumeric(expr[i]) and expr[i] != '_') : (i += 1) {}
            if (i >= expr.len) break;
            const start = i;
            var is_negated = false;
            var j = start;
            while (j > 0) {
                j -= 1;
                if (expr[j] == '!') {
                    is_negated = true;
                    break;
                } else if (!std.ascii.isWhitespace(expr[j])) {
                    break;
                }
            }
            while (i < expr.len and (std.ascii.isAlphanumeric(expr[i]) or expr[i] == '_')) : (i += 1) {}
            const token = expr[start..i];
            if (!std.ascii.isDigit(token[0]) and !std.mem.eql(u8, token, "y") and !std.mem.eql(u8, token, "n")) {
                const clean = if (std.mem.startsWith(u8, token, "CONFIG_")) token["CONFIG_".len..] else token;
                var already = false;
                for (deps.items) |d| {
                    if (std.mem.eql(u8, d.option, clean)) {
                        already = true;
                        break;
                    }
                }
                if (!already) {
                    try deps.append(self.gpa, .{
                        .option = try self.gpa.dupe(u8, clean),
                        .negated = is_negated,
                    });
                }
            }
        }
    }

    fn addSelect(self: *Wip, sym_name: []const u8) !void {
        if (sym_name.len == 0) return;
        const clean_name = if (std.mem.startsWith(u8, sym_name, "CONFIG_"))
            sym_name["CONFIG_".len..]
        else
            sym_name;

        for (self.option_selects.items) |sel| {
            if (std.mem.eql(u8, sel, clean_name)) return;
        }

        try self.option_selects.append(self.gpa, try self.gpa.dupe(u8, clean_name));
    }

    pub fn finishBlock(self: *Wip) ParseKConfigError!void {
        if (self.state == .help) {
            if (self.option.name.len > 0) {
                if (self.option.help.len > 0) self.gpa.free(self.option.help);
                self.option.help = try self.help.toOwnedSlice(self.gpa);
            } else {
                self.help.deinit(self.gpa);
            }
            self.help = .empty;
        }

        if ((self.state == .config or self.state == .help) and self.option.name.len > 0) {
            if (!self.option_has_type) {
                std.log.err("Option '{s}' has unknown type!", .{self.option.name});
                return error.TypeNotKnown;
            }
            self.option.depdendencies = if (self.option_deps.items.len > 0)
                try self.option_deps.toOwnedSlice(self.gpa)
            else
                &.{};
            self.option_deps = .empty;

            self.option.selects = if (self.option_selects.items.len > 0)
                try self.option_selects.toOwnedSlice(self.gpa)
            else
                &.{};
            self.option_selects = .empty;

            try self.options.append(self.gpa, self.option);
            self.option_has_type = false;
            self.option = .{ .type = undefined };
        } else {
            for (self.option_deps.items) |dep| self.gpa.free(dep.option);
            self.option_deps.clearRetainingCapacity();
            for (self.option_selects.items) |sel| self.gpa.free(sel);
            self.option_selects.clearRetainingCapacity();
        }
        self.state = if (self.in_choice) .choice else .init;
    }
};

/// Topologically sorts configuration options so that prerequisite dependencies appear before dependants.
/// Ties are broken deterministically by alphabetical order of option names.
/// Cycles (if any) are broken gracefully by scheduling the option with the minimum remaining prerequisites.
fn topologicalSort(allocator: std.mem.Allocator, options: []Option) ![]Option {
    const n = options.len;
    if (n <= 1) return options;

    var name_to_index = std.StringHashMap(usize).init(allocator);
    defer name_to_index.deinit();
    try name_to_index.ensureTotalCapacity(@intCast(n));

    for (options, 0..) |opt, i| {
        try name_to_index.put(opt.name, i);
    }

    var in_degree = try allocator.alloc(usize, n);
    defer allocator.free(in_degree);
    @memset(in_degree, 0);

    var dependants = try allocator.alloc(std.ArrayList(usize), n);
    defer {
        for (dependants) |*list| list.deinit(allocator);
        allocator.free(dependants);
    }
    for (dependants) |*list| list.* = .empty;

    for (options, 0..) |opt, i| {
        var seen_prereqs = std.AutoHashMap(usize, void).init(allocator);
        defer seen_prereqs.deinit();

        for (opt.depdendencies) |dep| {
            if (name_to_index.get(dep.option)) |p_idx| {
                if (p_idx != i and !seen_prereqs.contains(p_idx)) {
                    try seen_prereqs.put(p_idx, {});
                    try dependants[p_idx].append(allocator, i);
                    in_degree[i] += 1;
                }
            }
        }

        if (opt.range) |r| {
            if (r.min.symbolOrNull()) |sym| {
                if (name_to_index.get(sym)) |p_idx| {
                    if (p_idx != i and !seen_prereqs.contains(p_idx)) {
                        try seen_prereqs.put(p_idx, {});
                        try dependants[p_idx].append(allocator, i);
                        in_degree[i] += 1;
                    }
                }
            }
            if (r.max.symbolOrNull()) |sym| {
                if (name_to_index.get(sym)) |p_idx| {
                    if (p_idx != i and !seen_prereqs.contains(p_idx)) {
                        try seen_prereqs.put(p_idx, {});
                        try dependants[p_idx].append(allocator, i);
                        in_degree[i] += 1;
                    }
                }
            }
        }
    }

    var result = try allocator.alloc(Option, n);
    var scheduled = try allocator.alloc(bool, n);
    defer allocator.free(scheduled);
    @memset(scheduled, false);

    var scheduled_count: usize = 0;

    while (scheduled_count < n) {
        var best_idx: ?usize = null;
        for (0..n) |i| {
            if (!scheduled[i] and in_degree[i] == 0) {
                if (best_idx == null or std.mem.order(u8, options[i].name, options[best_idx.?].name) == .lt) {
                    best_idx = i;
                }
            }
        }

        if (best_idx == null) {
            var min_degree: usize = std.math.maxInt(usize);
            for (0..n) |i| {
                if (!scheduled[i]) {
                    if (in_degree[i] < min_degree or
                        (in_degree[i] == min_degree and
                            (best_idx == null or std.mem.order(u8, options[i].name, options[best_idx.?].name) == .lt)))
                    {
                        min_degree = in_degree[i];
                        best_idx = i;
                    }
                }
            }
        }

        const chosen = best_idx orelse break;
        scheduled[chosen] = true;
        result[scheduled_count] = options[chosen];
        scheduled_count += 1;

        for (dependants[chosen].items) |dep_idx| {
            if (in_degree[dep_idx] > 0) {
                in_degree[dep_idx] -= 1;
            }
        }
    }

    return result;
}

test "KConfig default empty initialization" {
    const empty: KConfig = .{};
    try std.testing.expectEqual(@as(usize, 0), empty.options.len);
    try std.testing.expectEqual(@as(usize, 0), empty.menus.len);
    try std.testing.expectEqual(@as(usize, 0), empty.comments.len);
    try std.testing.expectEqual(@as(usize, 0), empty.cfiles.len);
}

test "topologicalSort orders dependencies before dependants" {
    const allocator = std.testing.allocator;
    var opts = [_]Option{
        .{
            .name = "B_DEPENDANT",
            .type = .BOOL,
            .depdendencies = &.{.{ .option = "A_DEPENDENCY" }},
        },
        .{
            .name = "A_DEPENDENCY",
            .type = .BOOL,
        },
        .{
            .name = "C_INDEPENDENT",
            .type = .BOOL,
        },
    };

    const sorted = try topologicalSort(allocator, &opts);
    defer allocator.free(sorted);

    // Prerequisite A must appear before B
    var a_idx: ?usize = null;
    var b_idx: ?usize = null;
    for (sorted, 0..) |opt, i| {
        if (std.mem.eql(u8, opt.name, "A_DEPENDENCY")) a_idx = i;
        if (std.mem.eql(u8, opt.name, "B_DEPENDANT")) b_idx = i;
    }

    try std.testing.expect(a_idx != null);
    try std.testing.expect(b_idx != null);
    try std.testing.expect(a_idx.? < b_idx.?);
}

test "CFile isEnabled evaluation" {
    const allocator = std.testing.allocator;
    var map = Result.Map.init(allocator, &.{}, &.{}) catch unreachable;
    defer map.deinit(allocator);

    try map.put(allocator, "ECHO", .{ .BOOL = true });
    try map.put(allocator, "FALSE", .{ .BOOL = false });

    const cfile1 = CFile{ .name = "coreutils/echo.c", .conditions = &.{"ECHO"} };
    const cfile2 = CFile{ .name = "coreutils/false.c", .conditions = &.{"FALSE"} };
    const cfile_uncond = CFile{ .name = "libbb/common.c", .conditions = &.{} };

    const res = Result{ .map = map };
    try std.testing.expect(cfile1.isEnabled(res));
    try std.testing.expect(!cfile2.isEnabled(res));
    try std.testing.expect(cfile_uncond.isEnabled(res));
}

test "parseZonConfig parses options from ZON string" {
    const allocator = std.testing.allocator;
    const zon_source: [:0]const u8 =
        \\.{
        \\    .{ "ACPID", .{ .BOOL = true } },
        \\    .{ "BUSYBOX_EXEC_PATH", .{ .STRING = "/proc/self/exe" } },
        \\    .{ "BZIP2_SMALL", .{ .INT = 8 } },
        \\}
    ;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();

    const parsed = try parseZonConfig(arena.allocator(), zon_source);
    try std.testing.expectEqual(@as(usize, 3), parsed.len);
    try std.testing.expectEqualStrings("ACPID", parsed[0][0]);
    try std.testing.expect(parsed[0][1].BOOL);
    try std.testing.expectEqualStrings("BUSYBOX_EXEC_PATH", parsed[1][0]);
    try std.testing.expectEqualStrings("/proc/self/exe", parsed[1][1].STRING);
    try std.testing.expectEqualStrings("BZIP2_SMALL", parsed[2][0]);
    try std.testing.expectEqual(@as(i64, 8), parsed[2][1].INT);
}

test "parseKConfigFile parses options from .config string" {
    const allocator = std.testing.allocator;
    const cfg_source =
        \\# Automatically generated make config
        \\CONFIG_ACPID=y
        \\# CONFIG_ADD_SHELL is not set
        \\CONFIG_BUSYBOX_EXEC_PATH="/proc/self/exe"
        \\CONFIG_BZIP2_SMALL=8
        \\CONFIG_HEX_VAL=0x12ab
        \\# CONFIG_COMMENTED_WITH_SUFFIX is not set - glob.h
    ;
    var cfg: KConfig = .{
        .options = &.{
            .{ .name = "ACPID", .type = .BOOL },
            .{ .name = "ADD_SHELL", .type = .BOOL },
            .{ .name = "BUSYBOX_EXEC_PATH", .type = .STRING },
            .{ .name = "BZIP2_SMALL", .type = .INT },
            .{ .name = "HEX_VAL", .type = .HEX },
            .{ .name = "COMMENTED_WITH_SUFFIX", .type = .BOOL },
        },
    };

    var map = try Result.Map.init(allocator, &.{}, &.{});
    defer map.deinit(allocator);

    try cfg.parseKConfigFile(allocator, cfg_source, &map);

    try std.testing.expectEqual(true, map.get("ACPID").?.BOOL);
    try std.testing.expectEqual(false, map.get("ADD_SHELL").?.BOOL);
    try std.testing.expectEqualStrings("/proc/self/exe", map.get("BUSYBOX_EXEC_PATH").?.STRING);
    try std.testing.expectEqual(@as(i64, 8), map.get("BZIP2_SMALL").?.INT);
    try std.testing.expectEqualStrings("12ab", map.get("HEX_VAL").?.HEX);
    try std.testing.expectEqual(false, map.get("COMMENTED_WITH_SUFFIX").?.BOOL);
}

test "toDotConfig produces valid round-trip .config" {
    const allocator = std.testing.allocator;
    var map = try Result.Map.init(allocator, &.{}, &.{});
    defer map.deinit(allocator);

    try map.put(allocator, "ACPID", .{ .BOOL = true });
    try map.put(allocator, "ADD_SHELL", .{ .BOOL = false });
    try map.put(allocator, "BUSYBOX_EXEC_PATH", .{ .STRING = "/proc/self/exe" });
    try map.put(allocator, "BZIP2_SMALL", .{ .INT = 8 });

    const res = Result{ .map = map };
    const dot_config = try res.toDotConfig(allocator);
    defer allocator.free(dot_config);

    var cfg: KConfig = .{
        .options = &.{
            .{ .name = "ACPID", .type = .BOOL },
            .{ .name = "ADD_SHELL", .type = .BOOL },
            .{ .name = "BUSYBOX_EXEC_PATH", .type = .STRING },
            .{ .name = "BZIP2_SMALL", .type = .INT },
        },
    };

    var parsed_map = try Result.Map.init(allocator, &.{}, &.{});
    defer parsed_map.deinit(allocator);

    try cfg.parseKConfigFile(allocator, dot_config, &parsed_map);

    try std.testing.expectEqual(true, parsed_map.get("ACPID").?.BOOL);
    try std.testing.expectEqual(false, parsed_map.get("ADD_SHELL").?.BOOL);
    try std.testing.expectEqualStrings("/proc/self/exe", parsed_map.get("BUSYBOX_EXEC_PATH").?.STRING);
    try std.testing.expectEqual(@as(i64, 8), parsed_map.get("BZIP2_SMALL").?.INT);
}

test "KbuildScanner file condition and CFile list generation" {
    var scanner = Wip.init(std.testing.allocator, undefined, undefined);
    defer scanner.deinit();

    try scanner.addFileCondition("shell/ash.c", "CONFIG_ASH", null);
    try scanner.addFileCondition("coreutils/echo.c", "ECHO", null);

    const cfiles = try scanner.toCFileList();
    try std.testing.expectEqual(@as(usize, 2), cfiles.len);
    try std.testing.expectEqualStrings("coreutils/echo.c", cfiles[0].name);
    try std.testing.expectEqualStrings("ECHO", cfiles[0].conditions[0]);
    try std.testing.expectEqualStrings("shell/ash.c", cfiles[1].name);
    try std.testing.expectEqualStrings("ASH", cfiles[1].conditions[0]);

    const cfg = try scanner.finalize();
    defer cfg.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 2), cfg.cfiles.len);
    try std.testing.expectEqualStrings("coreutils/echo.c", cfg.cfiles[0].name);
}

test "Wip parseKconfigLine and finalize memory leak check" {
    var scanner = Wip.init(std.testing.allocator, undefined, undefined);
    defer scanner.deinit();

    const sample_kconfig =
        \\menu "Coreutils"
        \\  depends on FOO
        \\
        \\config ECHO
        \\  bool "echo"
        \\  default y
        \\  depends on BAR && !BAZ
        \\  select COMMON
        \\  help
        \\    Echo the STRINGs to standard output.
        \\
        \\comment "End of coreutils"
        \\  depends on FOO
        \\endmenu
    ;

    try scanner.parseKconfigLine(sample_kconfig);

    const cfg = try scanner.finalize();
    defer cfg.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 1), cfg.menus.len);
    try std.testing.expectEqualStrings("Coreutils", cfg.menus[0].name);
    try std.testing.expectEqual(@as(usize, 1), cfg.options.len);
    try std.testing.expectEqualStrings("ECHO", cfg.options[0].name);
    try std.testing.expectEqual(@as(usize, 1), cfg.comments.len);
    try std.testing.expectEqualStrings("End of coreutils", cfg.comments[0].prompt);
}

test "Wip choices, ranges, and topological sort memory leak check" {
    var scanner = Wip.init(std.testing.allocator, undefined, undefined);
    defer scanner.deinit();

    const sample =
        \\if SOME_FEATURE
        \\
        \\choice
        \\  prompt "Choose implementation"
        \\  default IMPL_A
        \\  depends on PARENT_OPT
        \\
        \\config IMPL_A
        \\  bool "Implementation A"
        \\
        \\config IMPL_B
        \\  bool "Implementation B"
        \\
        \\endchoice
        \\
        \\config INT_PARAM
        \\  int "Integer parameter"
        \\  default 10
        \\  range 0 MAX_LIMIT
        \\
        \\config STR_PARAM
        \\  string "String parameter"
        \\  default "hello world"
        \\
        \\config HEX_PARAM
        \\  hex "Hex parameter"
        \\  default 0x1f
        \\
        \\endif
    ;

    try scanner.parseKconfigLine(sample);

    const cfg = try scanner.finalize();
    defer cfg.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 5), cfg.options.len);
}

test "Wip deinit without finalize frees all resources" {
    var scanner = Wip.init(std.testing.allocator, undefined, undefined);
    defer scanner.deinit();

    try scanner.addFileCondition("shell/ash.c", "CONFIG_ASH", "GUARD_FEATURE");
    scanner.setGuard(try std.testing.allocator.dupe(u8, "TEMP_GUARD"));

    const partial_kconfig =
        \\menu "Unfinished Menu"
        \\  depends on COND1
        \\
        \\if COND2
        \\
        \\choice
        \\  prompt "Choice"
        \\  default OPT1
        \\
        \\config OPT1
        \\  bool "Option 1"
        \\  select OTHER
        \\  help
        \\    Incomplete help text
    ;

    try scanner.parseKconfigLine(partial_kconfig);
    // Deliberately do NOT call finalize(). defer scanner.deinit() will run.
}

test "Wip source callback handles nested source statements" {
    const TestContext = struct {
        sourced_paths: std.ArrayList([]const u8),
        gpa: std.mem.Allocator,

        pub fn onSource(self: *@This(), wip: *Wip, source_path: []const u8) anyerror!void {
            try self.sourced_paths.append(self.gpa, try self.gpa.dupe(u8, source_path));

            if (std.mem.eql(u8, source_path, "sub/Config.in")) {
                const sub_kconfig =
                    \\config SUB_OPT
                    \\  bool "Sub Option"
                    \\  default y
                    \\  help
                    \\    Option defined in sourced file.
                ;
                try wip.parseKconfigLine(sub_kconfig);
            }
        }
    };

    var test_ctx: TestContext = .{
        .sourced_paths = .empty,
        .gpa = std.testing.allocator,
    };
    defer {
        for (test_ctx.sourced_paths.items) |p| std.testing.allocator.free(p);
        test_ctx.sourced_paths.deinit(std.testing.allocator);
    }

    var scanner = Wip.init(std.testing.allocator, undefined, undefined);
    defer scanner.deinit();
    scanner.source_cb = Wip.SourceCallback.init(&test_ctx, TestContext.onSource);

    const main_kconfig =
        \\menu "Main Menu"
        \\
        \\config MAIN_OPT
        \\  bool "Main Option"
        \\  default y
        \\
        \\source "sub/Config.in" # comment after source
        \\
        \\config AFTER_OPT
        \\  bool "After Option"
        \\  default n
        \\
        \\endmenu
    ;

    try scanner.parseKconfigLine(main_kconfig);
    const final_cfg = try scanner.finalize();
    defer final_cfg.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 1), test_ctx.sourced_paths.items.len);
    try std.testing.expectEqualStrings("sub/Config.in", test_ctx.sourced_paths.items[0]);

    try std.testing.expectEqual(@as(usize, 3), final_cfg.options.len);
    var found_main = false;
    var found_sub = false;
    var found_after = false;
    for (final_cfg.options) |opt| {
        if (std.mem.eql(u8, opt.name, "MAIN_OPT")) found_main = true;
        if (std.mem.eql(u8, opt.name, "SUB_OPT")) {
            found_sub = true;
            try std.testing.expectEqual(@as(?u32, 0), opt.menu);
        }
        if (std.mem.eql(u8, opt.name, "AFTER_OPT")) found_after = true;
    }
    try std.testing.expect(found_main);
    try std.testing.expect(found_sub);
    try std.testing.expect(found_after);
}
