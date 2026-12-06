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
