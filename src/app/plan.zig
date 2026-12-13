const std = @import("std");

const rubr = @import("../rubr.zig");
const Env = rubr.Env;

const mero = @import("../mero.zig");
const qry = @import("../qry.zig");
const ReportFormat = @import("../cfg/cli.zig").ReportFormat;
const file_groups = @import("file_groups.zig");
const amp = @import("../amp.zig");

const Self = @This();
const Entry = struct {
    filepath: []const u8,
    content: []const u8,
    date: ?amp.Date,
    order: i32,
    active: bool,
    rows: rubr.idx.Range,
    cols: rubr.idx.Range,

    pub fn writeNaftMetadata(self: Entry, out: *std.Io.Writer, _: bool) !void {
        try out.print("(order:{})", .{self.order});
    }
};

env: Env,
forest: *const mero.Forest,
default_worker: ?[]const u8,

segments: std.ArrayList(file_groups.Group(Entry)) = .empty,
all_entries: std.ArrayList(Entry) = .empty,

pub fn deinit(self: *Self) void {
    self.segments.deinit(self.env.a);
    self.all_entries.deinit(self.env.a);
}

pub fn call(self: *Self, max_order: i32, query_inputs: []const []const u8) !void {
    var query: qry.Query = .init(self.env.a, try rubr.datex.Date.today(self.env.io), self.default_worker);
    defer query.deinit();

    for (query_inputs) |query_input|
        try query.setup(query_input);
    applyDefaultStatuses(&query);

    var matches = try query.collect(&self.forest.amp_tree, max_order);
    defer matches.deinit(self.env.a);

    for (matches.items) |match| {
        const node = self.forest.amp_tree.tree.cptr(match.id);
        const location = node.locations.items[0];
        const source = self.forest.mero_tree.cptr(location.mero_id);
        try self.all_entries.append(self.env.a, .{
            .filepath = location.path,
            .content = source.content,
            .date = match.rank.date,
            .order = match.rank.order,
            .active = match.rank.active,
            .rows = source.content_rows,
            .cols = source.content_cols,
        });
    }

    self.segments = try file_groups.collect(Entry, self.env.a, self.all_entries.items);
}

fn applyDefaultStatuses(query: *qry.Query) void {
    if (query.statusless or query.statuses.count() != 0) return;
    query.statuses = .init(.{
        .Todo = true,
        .Go = true,
        .Wip = true,
        .Question = true,
        .Blocked = true,
    });
}

test "plan defaults apply only without an explicit status filter" {
    for ([_][]const u8{ "", "[x]", "~", "." }) |filter| {
        var query: qry.Query = .init(std.testing.allocator, .fromEpochDays(0), null);
        defer query.deinit();
        try query.setup("pers");
        try query.setup(filter);
        const explicit = query.statuses;
        applyDefaultStatuses(&query);
        if (filter.len == 0) {
            try std.testing.expectEqual(5, query.statuses.count());
            for ([_]amp.Status.Kind{ .Todo, .Go, .Wip, .Question, .Blocked }) |kind|
                try std.testing.expect(query.statuses.contains(kind));
        } else {
            try std.testing.expect(query.statuses.eql(explicit));
            try std.testing.expectEqual(filter[0] == '~', query.statusless);
        }
    }
}

fn style(order: i32, active: bool) rubr.ansi.Style {
    const colors: []const rubr.ansi.Style.Ground.Color = &.{ .Red, .Yellow, .Green, .Magenta, .Blue, .Cyan, .White };

    const color = if (order < 0)
        colors[0]
    else block: {
        const uorder: usize = @intCast(order);

        var ix: usize = uorder / 10;
        if (ix >= colors.len)
            ix = colors.len - 1;
        break :block colors[ix];
    };

    return rubr.ansi.Style{ .fg = .{ .color = color }, .bold = active };
}

pub fn show(self: Self, out: *std.Io.Writer, color: bool, all: bool, details: bool, reverse: bool) !void {
    // &todo Use `all` to show all tasks
    _ = all;
    _ = details;

    const groups = self.segments.items;
    for (0..groups.len) |i| {
        const group = groups[if (reverse) groups.len - 1 - i else i];
        const filename_style = rubr.ansi.Style{ .fg = .{ .color = .White, .intense = true }, .underline = true };
        const reset_style = rubr.ansi.Style{ .reset = true };
        try out.writeByte('\n');
        if (color) try out.print("{f}", .{filename_style});
        try out.writeAll(group.filepath);
        if (color) try out.print("{f}", .{reset_style});
        try out.writeByte('\n');

        for (0..group.entries.len) |j| {
            const entry = group.entries[if (reverse) group.entries.len - 1 - j else j];
            try out.writeAll("  ");
            if (color) try out.print("{f}", .{style(entry.order, entry.active)});
            try out.writeAll(entry.content);
            if (color) try out.print("{f}", .{reset_style});
            try out.print(" (&#{}", .{entry.order});
            if (entry.date) |date|
                try out.print(" {f}", .{date});
            try out.print(")\n", .{});
        }
    }
}

pub fn writeReport(self: Self, filename: []const u8, format: ReportFormat, all: bool, details: bool, reverse: bool) !void {
    const file = try std.Io.Dir.cwd().createFile(self.env.io, filename, .{});
    defer file.close(self.env.io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(self.env.io, &buffer);
    switch (format) {
        .md => try self.show(&writer.interface, false, all, details, reverse),
        .naft => try file_groups.writeNaft(Entry, &writer.interface, self.segments.items, details, reverse),
        .html => return error.UnsupportedReportExtension,
    }
    try writer.interface.flush();
}
