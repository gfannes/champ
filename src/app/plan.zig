const std = @import("std");

const rubr = @import("../rubr.zig");
const Env = rubr.Env;

const mero = @import("../mero.zig");
const qry = @import("../qry.zig");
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

pub fn show(self: Self, all: bool, details: bool, reverse: bool) !void {
    // &todo Use `all` to show all tasks
    _ = all;
    _ = details;

    const groups = self.segments.items;
    for (0..groups.len) |i| {
        const group = groups[if (reverse) groups.len - 1 - i else i];
        const filename_style = rubr.ansi.Style{ .fg = .{ .color = .White, .intense = true }, .underline = true };
        const reset_style = rubr.ansi.Style{ .reset = true };
        try self.env.stdout.print("\n{f}{s}{f}\n", .{ filename_style, group.filepath, reset_style });

        for (0..group.entries.len) |j| {
            const entry = group.entries[if (reverse) group.entries.len - 1 - j else j];
            try self.env.stdout.print("  {f}{s}{f} (&#{}", .{ style(entry.order, entry.active), entry.content, reset_style, entry.order });
            if (entry.date) |date|
                try self.env.stdout.print(" {f}", .{date});
            try self.env.stdout.print(")\n", .{});
        }
    }
}
