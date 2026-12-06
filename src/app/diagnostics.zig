const std = @import("std");
const dto = @import("../rubr.zig").lsp.dto;
const mero = @import("../mero.zig");
const amp = @import("../amp.zig");
const Pos = @import("../filex.zig").Pos;

pub const Batch = struct {
    const Related = struct { location: dto.Location, message: []const u8 };
    pub const Diagnostic = struct {
        range: dto.Range,
        severity: u8,
        source: []const u8 = "champ",
        code: []const u8,
        message: []const u8,
        relatedInformation: []const Related = &.{},
    };

    arena: std.heap.ArenaAllocator,
    files: std.StringArrayHashMapUnmanaged(std.ArrayList(Diagnostic)) = .empty,

    pub fn collect(gpa: std.mem.Allocator, forest: *const mero.Forest) !Batch {
        var batch: Batch = .{ .arena = .init(gpa) };
        errdefer batch.deinit();
        const a = batch.arena.allocator();
        for (forest.issues.items) |issue| {
            const origin = try location(a, forest, issue.filepath, issue.mero_id, issue.pos);
            const message = try issue.message(forest, a);
            const code = @tagName(issue.kind);
            var candidates: std.ArrayList(Related) = .empty;
            if (issue.kind == .ambiguous) {
                const resolution = issue.kind.ambiguous;
                try appendCandidate(a, forest, &candidates, resolution.id);
                for (resolution.alternatives) |id|
                    try appendCandidate(a, forest, &candidates, id);
            }
            try batch.append(origin.uri, .{
                .range = origin.range,
                .severity = 2,
                .code = code,
                .message = message,
                .relatedInformation = candidates.items,
            });
            if (candidates.items.len == 0)
                continue;
            const source = try a.dupe(Related, &.{.{ .location = origin, .message = "Ambiguous reference" }});
            for (candidates.items) |candidate| {
                if (std.mem.eql(u8, origin.uri, candidate.location.uri))
                    continue;
                try batch.append(candidate.location.uri, .{
                    .range = candidate.location.range,
                    .severity = 3,
                    .code = code,
                    .message = message,
                    .relatedInformation = source,
                });
            }
        }
        return batch;
    }

    pub fn deinit(self: *Batch) void {
        self.arena.deinit();
    }

    fn append(self: *Batch, uri: []const u8, diagnostic: Diagnostic) !void {
        const a = self.arena.allocator();
        const entry = try self.files.getOrPut(a, uri);
        if (!entry.found_existing)
            entry.value_ptr.* = .empty;
        try entry.value_ptr.append(a, diagnostic);
    }

    fn appendCandidate(a: std.mem.Allocator, forest: *const mero.Forest, candidates: *std.ArrayList(Related), id: amp.Tree.Id) !void {
        const node = forest.amp_tree.tree.cptr(id);
        for (node.locations.items[0..node.def_count]) |loc| {
            try candidates.append(a, .{
                .location = try location(a, forest, loc.path, loc.mero_id, loc.pos orelse .{}),
                .message = "Candidate definition",
            });
        }
    }

    pub fn location(a: std.mem.Allocator, forest: *const mero.Forest, path: []const u8, mero_id: ?mero.Tree.Id, pos: Pos) !dto.Location {
        const uri_path: std.Uri.Component = .{ .raw = path };
        return .{
            .uri = try std.fmt.allocPrint(a, "file://{f}", .{std.fmt.alt(uri_path, .formatPath)}),
            .range = try sourceRange(forest, mero_id, pos),
        };
    }

    pub fn sourceRange(forest: *const mero.Forest, mero_id: ?mero.Tree.Id, pos: Pos) !dto.Range {
        const line = try forest.sourceLine(mero_id, pos.row);
        return .{
            .start = .{ .line = @intCast(pos.row), .character = utf16Column(line, pos.cols.begin) },
            .end = .{ .line = @intCast(pos.row), .character = utf16Column(line, pos.cols.end) },
        };
    }

    fn utf16Column(line: []const u8, byte_column: usize) u32 {
        const prefix = line[0..@min(byte_column, line.len)];
        const utf8 = std.unicode.Utf8View.init(prefix) catch return @intCast(prefix.len);
        var iter = utf8.iterator();
        var column: u32 = 0;
        while (iter.nextCodepoint()) |cp|
            column += if (cp > 0xffff) @as(u32, 2) else 1;
        return column;
    }
};
