const std = @import("std");
pub const KConfig = @import("KConfig.zig");
pub const Result = KConfig.Result;
pub const OptKeyValue = KConfig.OptKeyValue;

pub const baseline_windows: KConfig.Options = @import("baseline_windows.zon");
pub const baseline_linux: KConfig.Options = @import("baseline_linux.zon");

/// Populates an active configuration map using `std.Build` options with sane defaults
/// based on the selected target and prerequisite dependency constraints.
pub fn addOptions(
    b: *std.Build,
    kconfig: KConfig,
    target: std.Build.ResolvedTarget,
) KConfig.AddOptionsError!Result {
    var baseline = try Result.init(b.allocator);
    const baseline_zon = switch (target.result.os.tag) {
        .windows => baseline_windows,
        else => baseline_linux,
    };
    for (baseline_zon) |entry| {
        try baseline.put(b.allocator, entry[0], entry[1]);
    }
    return kconfig.addOptions(b, baseline);
}
