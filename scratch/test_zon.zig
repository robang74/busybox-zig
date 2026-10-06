const std = @import("std");

pub const Dependency = struct {
    option: []const u8,
};

pub const Range = struct {
    min: i64,
    max: i64,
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

pub const Option = struct {
    name: []const u8,
    type: OptType,
    prompt: ?[]const u8 = null,
    default: ?OptValue = null,
    menu: ?u32 = null,
    depdendencies: []const Dependency = &.{},
    selects: []const []const u8 = &.{},
    range: ?Range = null,
    help: []const u8 = "",
};

pub const Menu = struct {
    name: []const u8,
};

pub const CFile = struct {
    name: []const u8,
    conditions: []const []const u8 = &.{},
};

pub const KConfig = struct {
    options: []const Option,
    menus: []const Menu = &.{},
    cfiles: []const CFile = &.{},
};

test "zon serialization" {
    const cfg = KConfig{
        .options = &.{
            .{
                .name = "FOO",
                .type = .BOOL,
                .prompt = "Enable foo",
                .default = .{ .BOOL = true },
                .depdendencies = &.{.{ .option = "BAR" }},
                .selects = &.{"BAZ"},
                .help = "help for foo",
            },
        },
        .menus = &.{
            .{ .name = "Menu 1" },
        },
        .cfiles = &.{
            .{ .name = "coreutils/foo.c", .conditions = &.{"FOO"} },
            .{ .name = "libbb/bar.c", .conditions = &.{} },
        },
    };

    var buf: [4096]u8 = undefined;
    var fbs = std.Io.Writer.fixedBuffer(&buf);
    try std.zon.stringify.serialize(cfg, .{
        .emit_default_optional_fields = false,
    }, &fbs);

    std.debug.print("Serialized ZON:\n{s}\n", .{buf[0..fbs.end]});
}

