const std = @import("std");
const KConfig = @This();

// zig-pkg/N-V-__8AAPeNnQASY6taHrShjUcWbCd52cRZDuwfeg8t6UBq/docs/Kconfig-language.txt

options: []const Option,
menues: []const Menu,

pub const Option = struct {
    name: []const u8,
    type: OptType,
    prompt: ?[]const u8,
    depdendencies: []const Dependency,
    help: []const u8,
};

pub const OptType = enum {
    BOOL,
    TRISTATE,
    STRING,
    HEX,
    INT,
};

pub const Dependency = struct {
    option: []const u8,
};

pub const Menu = struct {
    name: []const u8,
};

pub const Wip = struct {
    gpa: std.mem.Allocator,
    options: std.ArrayList(Option),
    state: enum {
        init,
        config,
        help,
    } = .init,

    pub fn feedstr(self: *Wip, bytes: []const u8) !void {
        var split = std.mem.splitAny(u8, bytes, "\r\n");
        var option: Option = .{
            .name = "",
            .prompt = null,
            .depdendencies = &.{},
            .help = "",
            .type = undefined,
        };
        var help: std.ArrayList(u8) = .empty;

        line: while (split.next()) |line| {
            if (std.mem.startsWith(u8, line, "#")) {
                continue :line;
            }

            if (std.mem.trim(u8, line, &std.ascii.whitespace).len == 0) {
                if (self.state == .help) try help.append(self.gpa, '\n');
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "config ")) {
                if (self.state == .help) {
                    option.help = try help.toOwnedSlice(self.gpa);
                    help = .empty;
                }

                if (self.state == .config or self.state == .help) {
                    try self.options.append(self.gpa, option);
                }

                option.name = line["config ".len..];
                self.state = .config;
                continue :line;
            }
            inline for (&.{
                "bool",
                "int",
                "string",
            }) |typet| {
                const prefix = "\t" ++ typet ++ " \"";
                if (std.mem.startsWith(u8, line, prefix)) {
                    const rest = line[prefix.len..];
                    if (std.mem.find(u8, rest, "\"")) |endpos| {
                        option.type = .BOOL;
                        option.prompt = rest[0..endpos];
                        std.log.info("option: {s} {} {s}", .{ option.name, option.type, option.prompt.? });
                        continue :line;
                    } else {
                        return error.Malformed;
                    }
                }
            }
            if (std.mem.startsWith(u8, line, "\tdefault ")) {
                std.log.err("TODO: default:\"{f}\"", .{std.zig.fmtString(line)});
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "\thelp")) {
                self.state = .help;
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
            if (self.state == .help) {
                const trimmed_line = std.mem.trim(u8, line, &std.ascii.whitespace);
                try help.appendSlice(self.gpa, trimmed_line);
                try help.append(self.gpa, '\n');
                continue :line;
            }

            std.log.err("state: {} unknown line:\"{f}\"", .{ self.state, std.zig.fmtString(line) });
            return error.TODO;
        }
    }

    pub fn config(self: Wip) KConfig {
        return .{
            .options = self.options.items,
        };
    }
};
