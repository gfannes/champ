const std = @import("std");

const rubr = @import("../rubr.zig");
const Env = rubr.Env;

const mero = @import("../mero.zig");
const amp = @import("../amp.zig");
const qry = @import("../qry.zig");
const ReportFormat = @import("../cfg/cli.zig").ReportFormat;
const file_groups = @import("file_groups.zig");

const Self = @This();
const Entry = struct {
    filepath: []const u8,
    content: []const u8,
    score: f64,
    date: ?amp.Date,
    rows: rubr.idx.Range,
    cols: rubr.idx.Range,

    pub fn writeNaftMetadata(self: Entry, out: *std.Io.Writer, details: bool) !void {
        if (details) try out.print("(score:{})", .{self.score});
    }
};
env: Env,
forest: *const mero.Forest,
default_worker: ?[]const u8,

all_entries: std.ArrayList(Entry) = .empty,

pub fn deinit(self: *Self) void {
    self.all_entries.deinit(self.env.a);
}

pub fn call(self: *Self, query_inputs: [][]const u8) !void {
    var query: qry.Query = .init(self.env.a, try rubr.datex.Date.today(self.env.io), self.default_worker);
    defer query.deinit();

    for (query_inputs) |query_input|
        try query.setup(query_input);

    var matches = try query.collect(&self.forest.amp_tree, std.math.maxInt(i32));
    defer matches.deinit(self.env.a);

    for (matches.items) |match| {
        const node = self.forest.amp_tree.tree.cptr(match.id);
        const location = node.locations.items[0];
        const source = self.forest.mero_tree.cptr(location.mero_id);
        try self.all_entries.append(self.env.a, .{
            .filepath = location.path,
            .content = source.content,
            .score = match.score,
            .date = match.rank.date,
            .rows = source.content_rows,
            .cols = source.content_cols,
        });
    }
}

pub fn show(self: Self, out: *std.Io.Writer, details: bool, reverse: bool) !void {
    var groups = try file_groups.collect(Entry, self.env.a, self.all_entries.items);
    defer groups.deinit(self.env.a);

    for (0..groups.items.len) |i| {
        const group = groups.items[if (reverse) groups.items.len - 1 - i else i];
        try out.print("\n{s}\n", .{group.filepath});
        for (0..group.entries.len) |j| {
            const entry = group.entries[if (reverse) group.entries.len - 1 - j else j];
            try out.print("  {s}", .{entry.content});
            if (details)
                try out.print(" ({}, {s})", .{ entry.score, entry.content });
            try out.print("\n", .{});
        }
    }
}

pub fn writeReport(self: Self, filename: []const u8, format: ReportFormat, details: bool, reverse: bool) !void {
    const file = try std.Io.Dir.cwd().createFile(self.env.io, filename, .{});
    defer file.close(self.env.io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(self.env.io, &buffer);
    switch (format) {
        .md => try self.show(&writer.interface, details, reverse),
        .naft => {
            var groups = try file_groups.collect(Entry, self.env.a, self.all_entries.items);
            defer groups.deinit(self.env.a);
            try file_groups.writeNaft(Entry, &writer.interface, groups.items, details, reverse);
        },
        .html => return error.UnsupportedReportExtension,
    }
    try writer.interface.flush();
}
