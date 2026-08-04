const std = @import("std");
const KConfig = @This();

pub const Index = u32;

// zig-pkg/N-V-__8AAPeNnQASY6taHrShjUcWbCd52cRZDuwfeg8t6UBq/docs/Kconfig-language.txt

options: []const Option,
menus: []const Menu,

pub const Option = struct {
    name: []const u8,
    type: OptType,
    prompt: ?[]const u8 = null,
    default: ?OptValue = null,
    menu: ?Index = null,
    depdendencies: []const Dependency,
    help: []const u8,

    pub const init: Option = .{
        .name = "",
        .prompt = null,
        .menu = null,
        .depdendencies = &.{},
        .help = "",
        .type = .UNKNOWN,
    };
};

pub const OptType = enum {
    UNKNOWN,
    BOOL,
    TRISTATE,
    STRING,
    HEX,
    INT,
};

pub const OptValue = union(OptType) {
    UNKNOWN: void,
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

pub const Dependency = struct {
    option: []const u8,
};

pub const Menu = struct {
    name: []const u8,

    pub const init: Menu = .{
        .name = "",
    };
};

pub const Wip = struct {
    gpa: std.mem.Allocator,
    options: std.ArrayList(Option) = .empty,
    option: Option = .init,
    help: std.ArrayList(u8) = .empty,
    menus: std.ArrayList(Menu) = .empty,
    menu: Menu = .init,
    state: enum {
        init,
        config,
        help,
        choice,
        finished,
    } = .init,

    pub const FeedError = error{
        OutOfMemory,
        TypeNotKnown,
        Malformed,
        TODO,
        Finished,
    };

    pub fn feedstr(self: *Wip, bytes: []const u8) FeedError!void {
        if (self.state == .finished) return error.Finished;
        var split = std.mem.splitAny(u8, bytes, "\r\n");

        line: while (split.next()) |line| {
            const trimmed_line = std.mem.trim(u8, line, &std.ascii.whitespace);
            if (std.mem.startsWith(u8, trimmed_line, "#")) {
                continue :line;
            }

            if (std.mem.startsWith(u8, line, "comment")) {
                std.log.err("TODO: comment:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }

            if (trimmed_line.len == 0) {
                if (self.state == .help) try self.help.append(self.gpa, '\n');
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "config ")) {
                try self.finishBlock();

                self.option.name = try self.getId(line["config ".len..]);
                self.state = .config;
                continue :line;
            }
            inline for (&.{
                .{ "bool", OptType.BOOL },
                .{ "int", OptType.INT },
                .{ "string", OptType.STRING },
            }) |typet| {
                const prefix = "\t" ++ typet[0];
                if (self.state == .config and std.mem.startsWith(u8, line, prefix)) {
                    const rest = line[@min(prefix.len + 1, line.len)..];
                    self.option.type = typet[1];
                    self.option.prompt = try self.getId(rest);
                    continue :line;
                }
            }
            if (std.mem.startsWith(u8, line, "\tdefault ")) {
                // std.log.err("TODO: default:\"{f}\"", .{std.zig.fmtString(line)});
                const rest = line["\tdefault ".len..];

                const rest_no_comment = std.mem.trim(u8, if (std.mem.find(u8, rest, "#")) |endpos|
                    rest[0..endpos]
                else
                    rest, &std.ascii.whitespace);

                switch (self.option.type) {
                    .UNKNOWN => return error.TypeNotKnown,
                    .BOOL => {
                        if (std.mem.eql(u8, rest_no_comment, "y")) {
                            self.option.default = .{ .BOOL = true };
                            continue :line;
                        }
                        if (std.mem.eql(u8, rest_no_comment, "n")) {
                            self.option.default = .{ .BOOL = false };
                            continue :line;
                        }

                        // default FEATURE_MAKEDEVS_TABLE
                        std.log.err("TODO:\"{f}\"", .{std.zig.fmtString(line)});
                        // return error.Malformed;
                    },
                    .INT => {
                        const intval = std.fmt.parseInt(i64, rest_no_comment, 10) catch |err| {
                            std.log.err("TODO: fix parseInt error: {} \"{f}\"", .{ err, std.zig.fmtString(rest_no_comment) });
                            self.option.default = null;
                            continue :line;
                        };

                        self.option.default = .{
                            .INT = intval,
                        };
                    },
                    .STRING => {
                        const strval = try self.getId(rest_no_comment);
                        self.option.default = .{ .STRING = strval };
                    },
                    else => {
                        std.log.err("TODO:\"{f}\"", .{std.zig.fmtString(line)});
                    },
                }
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "\thelp")) {
                self.state = .help;
                continue :line;
            }
            if (self.state == .help) {
                try self.help.appendSlice(self.gpa, trimmed_line);
                try self.help.append(self.gpa, '\n');
                continue :line;
            }

            if (std.mem.startsWith(u8, line, "\tdepends on ")) {
                std.log.err("TODO: depends on:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "\trange ")) {
                std.log.err("TODO: range:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "\tselect ")) {
                std.log.err("TODO: select:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "if ")) {
                std.log.err("TODO: if:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "endif")) {
                std.log.err("TODO: endif:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "endchoice")) {
                std.log.err("TODO: endchoice:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "menu")) {
                std.log.err("TODO: menu:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "endmenu")) {
                std.log.err("TODO: endmenu:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "source")) {
                std.log.err("TODO: source:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "choice")) {
                self.state = .choice;
                std.log.err("TODO: choice:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "mainmenu")) {
                std.log.err("TODO: mainmenu:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (self.state == .choice) {
                continue :line;
            }

            std.log.err("state: {} unknown line:\"{f}\"", .{ self.state, std.zig.fmtString(line) });
            return error.TODO;
        }
    }

    pub fn finish(self: *Wip) !void {
        try self.finishBlock();
        self.state = .finished;
    }

    pub fn config(self: Wip) KConfig {
        return .{
            .options = self.options.items,
            .menus = self.menus.items,
        };
    }

    fn getId(self: Wip, bytes: []const u8) ![]u8 {
        if (std.mem.find(u8, bytes, "\"")) |startpos| {
            if (std.mem.find(u8, bytes[startpos + 1 ..], "\"")) |endpos| {
                return self.gpa.dupe(u8, bytes[startpos + 1 .. endpos + 1]); // TODO: unescape string
            } else {
                return error.Malformed;
            }
        } else if (std.mem.find(u8, bytes, "#")) |endpos| {
            return self.gpa.dupe(u8, bytes[0..endpos]);
        }
        return self.gpa.dupe(u8, bytes);
    }

    fn finishBlock(self: *Wip) FeedError!void {
        if (self.state == .help) {
            self.option.help = try self.help.toOwnedSlice(self.gpa);
            self.help = .empty;
        }

        if (self.state == .config or self.state == .help) {
            if (self.option.type == .UNKNOWN) {
                // std.log.err("error type not known:\"{f}\"", .{std.zig.fmtString(line)});
                return error.TypeNotKnown;
            }
            try self.options.append(self.gpa, self.option);
            self.option = .init;
        }
        self.state = .init;
    }
};

pub const Map = std.array_hash_map.String(OptValue);

pub const JsonMap = std.json.ArrayHashMap(OptValue);

pub fn mapFormatJson(map: Map) JsonMap {
    return .{
        .map = map,
    };
}

pub fn addMap(self: @This(), b: *std.Build) Map {
    var map: Map = Map.init(b.allocator, &.{}, &.{}) catch @panic("OOM");
    for (self.options) |option| {
        switch (option.type) {
            .BOOL => {
                const option_name = option.name;
                const value = if (option.default) |default|
                    b.option(bool, option.name, option.help) orelse default.BOOL
                else
                    b.option(bool, option.name, option.help) orelse false;
                map.put(b.allocator, option_name, .{ .BOOL = value }) catch @panic("OOM");
            },
            .STRING => {
                const option_name = option.name;
                const default = if (option.default) |default| default.STRING else "";
                const value = b.option([]const u8, option.name, option.help) orelse default;
                map.put(b.allocator, option_name, .{ .STRING = value }) catch @panic("OOM");
            },
            .INT => {
                const option_name = option.name;
                const default = if (option.default) |default| default.INT else 0;
                const value = b.option(i64, option.name, option.help) orelse default;
                map.put(b.allocator, option_name, .{ .INT = value }) catch @panic("OOM");
            },
            else => continue,
        }
    }
    return map;
}

pub fn fromJsonFile(self: @This(), b: *std.Build, path: []const u8) Map {
    const bytes = std.Io.Dir.cwd().readFileAllocOptions(
        b.graph.io,
        path,
        b.allocator,
        .unlimited,
        .@"1",
        null,
    ) catch @panic("WTF");
    const config = std.json.parseFromSliceLeaky(
        JsonMap,
        b.allocator,
        bytes,
        .{
            .ignore_unknown_fields = true,
        },
    ) catch @panic("WTF2");

    var map: Map = Map.init(b.allocator, &.{}, &.{}) catch @panic("OOM");
    for (self.options) |option| {
        const default_value: OptValue = if (option.default) |default| default else switch (option.type) {
            .BOOL => .{ .BOOL = false },
            .STRING => .{ .STRING = "" },
            .INT => .{ .INT = 0 },
            else => continue,
        };
        map.put(b.allocator, option.name, default_value) catch @panic("OOM");
    }
    var iter = config.map.iterator();
    while (iter.next()) |entry| {
        const gop = map.getOrPut(b.allocator, entry.key_ptr.*) catch @panic("OOM");
        if (!gop.found_existing) {
            std.log.err("option not found: {s}", .{entry.key_ptr.*});
            @panic("UnknownOption");
        }
        gop.value_ptr.* = entry.value_ptr.*;
    }
    return map;
}

pub const ZigType = struct {
    cfg: KConfig,
    pub fn format(self: @This(), w: *std.Io.Writer) !void {
        var invalid_fields: usize = 0;

        for (self.cfg.options) |option| {
            const typename = switch (option.type) {
                .BOOL => "bool",
                .STRING => "[]const u8",
                .INT => "i64",
                else => {
                    invalid_fields += 1;
                    continue;
                },
            };
            const opt_str = if (option.default == null) "?" else "";
            try w.print("{s}: {s}{s}", .{ option.name, opt_str, typename });

            if (option.default) |default| {
                switch (default) {
                    .BOOL => |def| try w.print(" = {},\n", .{def}),
                    .STRING => |def| try w.print(" = \"{f}\",\n", .{std.zig.fmtString(def)}),
                    .INT => |def| try w.print(" = {d},\n", .{def}),
                    else => {},
                }
            } else {
                try w.print(" = null,\n", .{});
            }
        }
        try w.print("pub const field_count = {d};\n", .{self.cfg.options.len - invalid_fields});
    }
};

pub fn ConfigHeader(T: type, comptime kconfig: KConfig) type {
    return struct {
        pub const InnerType = T;
        pub const FieldCount: usize = std.meta.fieldNames(T).len;
        inner: InnerType,

        pub fn fromZonFile(b: *std.Build, path: []const u8) @This() {
            @setEvalBranchQuota(10000 * FieldCount);
            const bytes = std.Io.Dir.cwd().readFileAllocOptions(
                b.graph.io,
                path,
                b.allocator,
                .unlimited,
                .@"1",
                0,
            ) catch @panic("WTF");
            var diag: std.zon.parse.Diagnostics = .{};
            return .{
                .inner = std.zon.parse.fromSliceAlloc(
                    InnerType,
                    b.allocator,
                    bytes,
                    &diag,
                    .{},
                ) catch {
                    std.log.err("config parse: {f}", .{diag});
                    @panic("WTF2");
                },
            };
        }

        pub fn apply(b: *std.Build) @This() {
            @setEvalBranchQuota(2 * FieldCount);
            var inner: InnerType = undefined;
            inline for (kconfig.options) |option| {
                switch (option.type) {
                    .BOOL => {
                        const option_name = option.name;
                        const value = if (option.default) |default|
                            b.option(bool, option.name, option.help) orelse default.BOOL
                        else
                            b.option(bool, option.name, option.help) orelse false;
                        @field(inner, option_name) = value;
                    },
                    .STRING => {
                        const option_name = option.name;
                        const default = if (option.default) |default| default.STRING else "";
                        const value = b.option([]const u8, option.name, option.help) orelse default;
                        @field(inner, option_name) = value;
                    },
                    .INT => {
                        const option_name = option.name;
                        const default = if (option.default) |default| default.INT else 0;
                        const value = b.option(i64, option.name, option.help) orelse default;
                        @field(inner, option_name) = value;
                    },
                    else => continue,
                }
            }
            return .{
                .inner = inner,
            };
        }

        pub fn format(myself: @This(), w: *std.Io.Writer) !void {
            @setEvalBranchQuota(2 * FieldCount);
            try std.json.Stringify.value(myself, .{
                .emit_null_optional_fields = true,
            }, w);
        }
    };
}
