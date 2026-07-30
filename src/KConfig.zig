const std = @import("std");
const KConfig = @This();

// zig-pkg/N-V-__8AAPeNnQASY6taHrShjUcWbCd52cRZDuwfeg8t6UBq/docs/Kconfig-language.txt

options: []const Option,

pub const Option = struct {
    name: []const u8,
    type: OptType,
    prompt: ?[]const u8,
    depdendencies: []const Dependency,
    description: struct {
        short: []const u8,
        long: []const u8,
    },
};

pub const OptType = enum {
    TRISTATE,
    STRING,
    HEX,
    INT,
};

pub const Dependency = struct {
    option: []const u8,
};

pub const Wip = struct {
    options: std.ArrayList(Option),
    buffer: []u8,
    pos: usize,
    state: enum { init } = .init,

    pub fn feedstr(self: *Wip, bytes: []const u8) !void {
        if (self.pos + bytes.len > self.buffer.len) return error.CannotHandle;
        @memcpy(self.buffer[self.pos .. self.pos + bytes.len], bytes);
        self.pos += bytes.len;
        const slice = self.buffer[0..self.pos];
        var split = std.mem.splitAny(u8, slice, "\r\n");
        while (split.next()) |line| {
            _ = line;
        }
        self.pos = 0;
    }

    pub fn config(self: Wip) KConfig {
        return .{
            .options = self.options.items,
        };
    }
};
