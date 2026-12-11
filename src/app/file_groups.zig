const std = @import("std");

pub fn Group(comptime Entry: type) type {
    return struct {
        filepath: []const u8,
        entries: []const Entry,
    };
}

// Split entries at each change of file.
pub fn collect(comptime Entry: type, a: std.mem.Allocator, entries: []const Entry) !std.ArrayList(Group(Entry)) {
    var groups: std.ArrayList(Group(Entry)) = .empty;
    errdefer groups.deinit(a);
    for (entries, 0..) |entry, ix| {
        if (ix == 0 or !std.mem.eql(u8, entries[ix - 1].filepath, entry.filepath)) {
            try groups.append(a, .{
                .filepath = entry.filepath,
                .entries = entries[ix .. ix + 1],
            });
        } else {
            groups.items[groups.items.len - 1].entries.len += 1;
        }
    }
    return groups;
}

pub fn writeNaft(comptime Entry: type, out: *std.Io.Writer, groups: []const Group(Entry), details: bool, reverse: bool) !void {
    for (0..groups.len) |i| {
        const group = groups[if (reverse) groups.len - 1 - i else i];
        try out.writeAll("[File](name:");
        try writeNaftValue(out, group.filepath);
        try out.writeAll("){\n");
        for (0..group.entries.len) |j| {
            const entry = group.entries[if (reverse) group.entries.len - 1 - j else j];
            try out.writeAll("  [Entry](content:");
            try writeNaftValue(out, entry.content);
            try out.print(")(line:{})", .{entry.rows.begin + 1});
            if (entry.date) |date|
                try out.print("(date:{f})", .{date});
            try entry.writeNaftMetadata(out, details);
            try out.writeByte('\n');
        }
        try out.writeAll("}\n");
    }
}

fn writeNaftValue(out: *std.Io.Writer, value: []const u8) !void {
    // Match the bracket escapes used by gubg's NAFT reader.
    for (value) |byte| {
        switch (byte) {
            '(' => try out.writeAll("(<)"),
            ')' => try out.writeAll("(>)"),
            '{' => try out.writeAll("{<}"),
            '}' => try out.writeAll("{>}"),
            else => try out.writeByte(byte),
        }
    }
}
