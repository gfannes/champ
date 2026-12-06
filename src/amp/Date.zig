const std = @import("std");
const rubr = @import("../rubr.zig");

const Self = @This();

date: rubr.datex.Date,

pub const Options = struct {
    strict_end: bool = true,
    allow_yyyy: bool = true,
};

pub fn findDate(str: []const u8, options: Options) ?Self {
    var strange: rubr.strng.Strange = .{ .content = str };
    while (!strange.empty()) : (_ = strange.popFront(1)) {
        if (parse(&strange, options)) |date|
            return date;
    }
    return null;
}

pub fn parse(strange: *rubr.strng.Strange, options: Options) ?Self {
    var maybe_sp: ?rubr.strng.Strange = strange.*;
    defer {
        if (maybe_sp) |sp| strange.* = sp;
    }

    // YEAR
    var year: u16 = 0;
    var is_yyyy: bool = false;
    if (strange.popChar('y')) {
        year = strange.popInt(u16) orelse return null;
        if (year < 100)
            year += 2000;
    } else if (strange.popFront(4)) |yyyy| {
        year = std.fmt.parseInt(u16, yyyy, 10) catch return null;
        is_yyyy = true;
    } else {
        // We expect a year to be given
        return null;
    }
    if (year < 1970)
        return null;

    const sep_minus = strange.popChar('-');
    const sep_slash = strange.popChar('/');
    if (sep_minus and sep_slash)
        return null;

    var days: u47 = 0;
    var is_fully_specified: bool = false;

    if (strange.popChar('w')) {
        // WEEK

        // Process the full years, keeping track at what offset w1 starts
        // 1970/1/1 was a Thursday: offset 3 when starting from Monday
        var offset_w1: u32 = 3;
        for (1970..year) |y| {
            const days_in_year = std.time.epoch.getDaysInYear(@intCast(y));
            days += days_in_year;
            offset_w1 = (offset_w1 + days_in_year) % 7;
        }

        const week = strange.popInt(u32) orelse return null;
        if (week == 0 or week > 53) {
            return null;
        } else if (week > 1) {
            days += (7 - offset_w1) + 7 * (week - 2);
        }

        is_yyyy = false;
        is_fully_specified = true;
    } else {
        for (1970..year) |y|
            days += std.time.epoch.getDaysInYear(@intCast(y));

        if (strange.popChar('q')) {
            // QUARTER
            const q = strange.popInt(u3) orelse return null;

            const leap: u47 = if (std.time.epoch.isLeapYear(year)) 1 else 0;
            switch (q) {
                1 => days += 0,
                2 => days += 31 + 28 + leap + 31,
                3 => days += 31 + 28 + leap + 31 + 30 + 31 + 30,
                4 => days += 31 + 28 + leap + 31 + 30 + 31 + 30 + 31 + 31 + 30,
                else => return null,
            }

            is_yyyy = false;
            is_fully_specified = true;
        } else {
            if (strange.popIntMaxCount(u16, 2)) |month| {
                if (month < 1 or month > 12)
                    return null;
                for (1..month) |m|
                    days += std.time.epoch.getDaysInMonth(@intCast(year), @fromBackingInt(@intCast(m)));

                if (sep_minus) {
                    _ = strange.popChar('-');
                } else if (sep_slash) {
                    _ = strange.popChar('/');
                }

                if (strange.popIntMaxCount(u16, 2)) |day| {
                    if (day < 1)
                        return null;
                    days += (day - 1);

                    is_fully_specified = true;
                }

                is_yyyy = false;
            }
        }
    }

    // After the date itself, we support a shift into the future (+) or past (-)
    // &reldate
    const shift_back = strange.popChar('+');
    const shift_front = strange.popChar('-');
    if (shift_back and shift_front)
        return null;
    if (shift_back or shift_front) {
        var count: u47 = strange.popInt(u32) orelse return null;
        if (strange.popChar('d')) {
            // Days
        } else if (strange.popChar('w')) {
            // Weeks
            count *= 7;
        } else if (strange.popChar('m')) {
            // Months
            count *= 30;
        } else if (strange.popChar('q')) {
            // Quarter
            count *= 3 * 30;
        } else if (strange.popChar('y')) {
            // Quarter
            count *= 365;
        } else return null;

        if (shift_back) {
            days += count;
        } else if (shift_front) {
            if (sep_minus and !is_fully_specified)
                // Shifting a date into the past (preplanning) is only supported for fully-specified dates or dates that use '/' as separator
                // Otherwise, there can be confusion wrt the interpretation of '-'
                return null;
            if (count > days)
                return null;
            days -= count;
        }
    }

    if (options.strict_end and !strange.empty())
        return null;

    if (!options.allow_yyyy and is_yyyy)
        return null;

    maybe_sp = null;
    return Self{ .date = rubr.datex.Date.fromEpochDays(days) };
}

pub fn format(self: Self, w: *std.Io.Writer) !void {
    try self.date.format(w);
}

pub fn order(maybe_a: ?Self, maybe_b: ?Self) std.math.Order {
    if (maybe_a) |a| {
        if (maybe_b) |b| {
            return std.math.order(a.date.epoch_day.day, b.date.epoch_day.day);
        } else {
            return .gt;
        }
    } else {
        // &node:sort: null comes first: that is consistent with 'unscheduled is shown first'
        return if (maybe_b) |_| .lt else .eq;
    }
}

test "amp.Date" {
    const ut = std.testing;

    const Scn = struct {
        str: []const u8,
        exp: ?[]const u8,
        options: Options = .{},
    };

    const scns = [_]Scn{
        .{ .str = "y2025", .exp = "20250101" },
        .{ .str = "y25", .exp = "20250101" },
        .{ .str = "q1", .exp = null },
        .{ .str = "q2", .exp = null },
        .{ .str = "q3", .exp = null },
        .{ .str = "q4", .exp = null },
        .{ .str = "y25q1", .exp = "20250101" },
        .{ .str = "y25q2", .exp = "20250401" },
        .{ .str = "y25q3", .exp = "20250701" },
        .{ .str = "y25q4", .exp = "20251001" },
        .{ .str = "y26q2", .exp = "20260401" },
        .{ .str = "w1", .exp = null },
        .{ .str = "w2", .exp = null },
        .{ .str = "y25w1", .exp = "20250101" },
        .{ .str = "y25w2", .exp = "20250106" },
        .{ .str = "y25w52", .exp = "20251222" },
        .{ .str = "y26w2", .exp = "20260105" },
        .{ .str = "19780105", .exp = "19780105" },
        .{ .str = "2025", .exp = "20250101" },
        .{ .str = "202502", .exp = "20250201" },
        .{ .str = "1231", .exp = null },
        .{ .str = "2025-01-02", .exp = "20250102" },
        .{ .str = "2026-08-25", .exp = "20260825" },
        .{ .str = "2025-1-2", .exp = "20250102" },
        .{ .str = "2025-2", .exp = "20250201" },
        .{ .str = "2025-01-02+1w", .exp = "20250109" },
        .{ .str = "2025-2 ", .exp = "20250201", .options = .{ .strict_end = false } },
        .{ .str = "2025-01-02rest", .exp = "20250102", .options = .{ .strict_end = false } },
    };

    for (&scns) |scn| {
        std.debug.print("[Scn](str:{s})(exp:{?s})\n", .{ scn.str, scn.exp });
        var strange: rubr.strng.Strange = .{ .content = scn.str };
        if (parse(&strange, scn.options)) |date| {
            var aw = std.Io.Writer.Allocating.init(ut.allocator);
            try aw.writer.print("{f}", .{date});
            const act = try aw.toOwnedSlice();
            defer ut.allocator.free(act);

            try ut.expect(scn.exp != null);
            try ut.expectEqualStrings(scn.exp.?, act);
        } else {
            try ut.expect(scn.exp == null);
        }
    }
}
