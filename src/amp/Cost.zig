const std = @import("std");
const rubr = @import("../rubr.zig");

const Cost = @This();

/// Total cost in hours.
value: u32,

pub fn parse(text: []const u8) ?Cost {
    var input: rubr.strng.Strange = .{ .content = text };
    var amount = input.popInt(u32) orelse return null;
    if (input.empty())
        return .{ .value = amount };

    const hours_per_day = 8;
    const hours_per_week = 5 * hours_per_day;
    const hours_per_month = 4 * hours_per_week;
    var total: u32 = 0;
    while (true) {
        const unit = input.popOne() orelse return null;
        const hours_per_unit: u32 = switch (unit) {
            'h' => 1,
            'd' => hours_per_day,
            'w' => hours_per_week,
            'm' => hours_per_month,
            else => return null,
        };
        const hours = std.math.mul(u32, amount, hours_per_unit) catch return null;
        total = std.math.add(u32, total, hours) catch return null;
        if (input.empty())
            return .{ .value = total };
        amount = input.popInt(u32) orelse return null;
    }
}

test "AMP cost parses hours and compound work durations" {
    for ([_][]const u8{ "13", "13h", "1d5h" }) |text|
        try std.testing.expectEqual(@as(?Cost, .{ .value = 13 }), parse(text));

    try std.testing.expectEqual(@as(?Cost, .{ .value = 0 }), parse("0"));
    try std.testing.expectEqual(@as(?Cost, .{ .value = 160 }), parse("1m"));
    try std.testing.expectEqual(@as(?Cost, .{ .value = 160 }), parse("4w"));
    try std.testing.expectEqual(@as(?Cost, .{ .value = 160 }), parse("20d"));
    try std.testing.expectEqual(@as(?Cost, .{ .value = 268 }), parse("1m2w3d4h"));
}

test "AMP cost rejects malformed durations and overflow" {
    for ([_][]const u8{ "", "-1", "h", "1y", "1.5d", "1d5", "1d 5h", "4294967296", "4294967295d", "4294967295h1h" }) |text|
        try std.testing.expectEqual(null, parse(text));
}
