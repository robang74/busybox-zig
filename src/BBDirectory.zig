const std = @import("std");
const KConfig = @import("KConfig.zig");

cfiles: []const u8,
config: KConfig,

pub const Wip = struct {
    config: KConfig.Wip,
};
