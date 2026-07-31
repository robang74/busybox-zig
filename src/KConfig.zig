const std = @import("std");
const KConfig = @This();

pub const Index = u32;

// zig-pkg/N-V-__8AAPeNnQASY6taHrShjUcWbCd52cRZDuwfeg8t6UBq/docs/Kconfig-language.txt

options: []const Option,
menues: []const Menu,

pub const Option = struct {
    name: []const u8,
    type: OptType,
    prompt: ?[]const u8 = null,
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
    options: std.ArrayList(Option),
    help: std.ArrayList(u8) = .empty,
    option: Option = .init,
    menu: Menu = .init,
    state: enum {
        init,
        config,
        help,
        choice,
    } = .init,

    pub fn feedstr(self: *Wip, bytes: []const u8) !void {
        var split = std.mem.splitAny(u8, bytes, "\r\n");

        line: while (split.next()) |line| {
            if (std.mem.startsWith(u8, line, "#")) {
                continue :line;
            }

            if (std.mem.trim(u8, line, &std.ascii.whitespace).len == 0) {
                if (self.state == .help) try self.help.append(self.gpa, '\n');
                continue :line;
            }
            if (std.mem.startsWith(u8, line, "config ")) {
                try self.newBlock();

                self.option.name = try self.gpa.dupe(u8, line["config ".len..]);
                self.state = .config;
                continue :line;
            }
            inline for (&.{
                .{ "bool", OptType.BOOL },
                .{ "int", OptType.INT },
                .{ "string", OptType.STRING },
            }) |typet| {
                const prefix = "\t" ++ typet[0] ++ " ";
                if (std.mem.startsWith(u8, line, prefix)) {
                    const rest = line[prefix.len..];
                    if (std.mem.find(u8, rest, "\"")) |startpos| {
                        if (std.mem.find(u8, rest[startpos + 1 ..], "\"")) |endpos| {
                            self.option.type = typet[1];
                            self.option.prompt = try self.gpa.dupe(u8, rest[startpos + 1 .. endpos + 1]);
                            std.log.info("option: {s} {} {s}", .{
                                self.option.name,
                                self.option.type,
                                self.option.prompt.?,
                            });
                            continue :line;
                        } else {
                            return error.Malformed;
                        }
                    } else {
                        self.option.type = typet[1];
                        continue :line;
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
            if (self.state == .help) {
                const trimmed_line = std.mem.trim(u8, line, &std.ascii.whitespace);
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
            if (self.state == .choice) {
                continue :line;
            }

            std.log.err("state: {} unknown line:\"{f}\"", .{ self.state, std.zig.fmtString(line) });
            return error.TODO;
        }
    }
    pub fn newBlock(self: *Wip) !void {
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
    }

    pub fn config(self: Wip) KConfig {
        return .{
            .options = self.options.items,
            .menues = &.{},
        };
    }
};
