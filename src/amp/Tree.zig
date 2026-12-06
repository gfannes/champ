const std = @import("std");

const Node = @import("Node.zig");
const Path = @import("Path.zig");
const Meta = @import("Meta.zig");
const mero = @import("../mero.zig");

const rubr = @import("../rubr.zig");
const filex = @import("../filex.zig");

const Self = @This();
const Tree = rubr.tree.Tree(Node);
pub const Id = Tree.Id;

a: std.mem.Allocator,
tree: Tree,
root: Tree.Entry = undefined,
phony: Tree.Entry = undefined,

names: std.ArrayList([]const u8) = .empty,

pub fn init(a: std.mem.Allocator) !Self {
    var rv: Self = .{
        .a = a,
        .tree = .init(a),
    };
    errdefer rv.tree.deinit();
    rv.root = try rv.tree.addChild(null);
    rv.root.data.init(a, "<ROOT>");

    rv.phony = try rv.tree.addChild(null);
    rv.phony.data.init(a, "<PHONY>");
    return rv;
}
pub fn deinit(self: *Self) void {
    for (self.names.items) |name|
        self.a.free(name);
    self.names.deinit(self.a);
    for (self.tree.nodes.items) |*node|
        node.data.deinit();
    self.tree.deinit();
}

pub fn ampPath(self: Self, a: std.mem.Allocator, id: Tree.Id) !Path {
    var rv = Path.init(a);
    errdefer rv.deinit();
    rv.is_worker = self.tree.cptr(id).is_worker;
    try self.ampPath_(&rv, id);
    return rv;
}
fn ampPath_(self: Self, ap: *Path, id: Tree.Id) !void {
    if (try self.tree.parent(id)) |parent| {
        if (parent.id != self.root.id and parent.id != self.phony.id)
            try self.ampPath_(ap, parent.id);
        if (self.tree.cptr(id).name) |name|
            try ap.parts.append(ap.a, .{ .content = name });
    }
}

pub fn addAbsolute(self: *Self, ap: Path, grove_id: usize, mero_id: mero.Tree.Id, filepath: []const u8, pos: ?filex.Pos) !Tree.Id {
    var did_add: bool = false;
    const leaf_id = try self.addAbsolute_(self.root.id, ap, &did_add);

    if (!did_add)
        std.log.debug("Absolute entry for {f} already exists for {s}", .{ ap, filepath });

    var location: Node.Location = .{ .kind = .Definition, .grove_id = grove_id, .path = filepath, .mero_id = mero_id, .pos = pos };

    try self.tree.ptr(leaf_id).appendLocation(location);

    location.kind = .Implicit;
    var id = leaf_id;
    while (try self.tree.parent(id)) |parent| {
        id = parent.id;
        const n = self.tree.ptr(id);
        if (n.locations.items.len == 0)
            try n.appendLocation(location);
    }

    return leaf_id;
}

pub fn addPhony(self: *Self, ap: Path) !Tree.Id {
    var did_add: bool = false;
    return try self.addAbsolute_(self.phony.id, ap, &did_add);
}

fn addAbsolute_(self: *Self, root_node_id: Tree.Id, ap: Path, did_add: *bool) !Tree.Id {
    var parent = root_node_id;
    for (ap.parts.items, 0..) |part, i| {
        const worker_leaf = ap.is_worker and i + 1 == ap.parts.items.len;
        var maybe_child_id: ?Tree.Id = null;
        for (self.tree.childIds(parent)) |child_id| {
            const n = self.tree.cptr(child_id);
            // Unresolved ordinary and worker references must keep separate locations.
            if (root_node_id == self.phony.id and n.is_worker != worker_leaf)
                continue;
            if (std.ascii.eqlIgnoreCase(part.content, n.name orelse "")) {
                maybe_child_id = child_id;
            }
        }

        if (maybe_child_id) |child_id| {
            // Found match: continue the search
            parent = child_id;
        } else {
            // No match found: insert new node
            const entry = try self.tree.addChild(parent);
            const name = try std.ascii.allocLowerString(self.a, part.content);
            try self.names.append(self.a, name);
            entry.data.init(self.a, name);
            did_add.* = true;

            parent = entry.id;
        }
    }

    if (ap.is_worker)
        self.tree.ptr(parent).is_worker = true;
    return parent;
}

pub fn addUnnamed(self: *Self, maybe_parent_id: ?Tree.Id, grove_id: usize, mero_id: mero.Tree.Id, filepath: []const u8, pos: ?filex.Pos) !Tree.Id {
    const parent_id = maybe_parent_id orelse self.root.id;

    const entry = try self.tree.addChild(parent_id);
    entry.data.init(self.a, null);

    try entry.data.appendLocation(.{ .kind = .Definition, .grove_id = grove_id, .path = filepath, .mero_id = mero_id, .pos = pos });

    return entry.id;
}

pub fn addReference(self: *Self, id: Tree.Id, grove_id: usize, mero_id: mero.Tree.Id, filepath: []const u8, pos: ?filex.Pos) !void {
    try self.tree.ptr(id).appendLocation(.{ .kind = .Reference, .grove_id = grove_id, .path = filepath, .mero_id = mero_id, .pos = pos });
}

pub const Resolution = struct {
    id: Id,
    alternatives: []const Id,
};

pub fn resolve(self: *Self, ap: Path, grove_id: ?usize, arena: std.mem.Allocator) !?Resolution {
    if (ap.parts.items.len == 0)
        return null;

    var cb = struct {
        const My = @This();
        const Candidate = struct {
            id: Tree.Id,
            same_grove: bool,
            implicit: bool,
            cost: usize,

            fn compare(a: Candidate, b: Candidate) std.math.Order {
                if (a.same_grove != b.same_grove)
                    return if (a.same_grove) .lt else .gt;
                if (a.implicit != b.implicit)
                    return if (a.implicit) .gt else .lt;
                return std.math.order(a.cost, b.cost);
            }
        };

        ap: Path,
        grove_id: ?usize,
        outer: *Self,
        best: ?Candidate = null,
        tied: std.ArrayList(Id) = .empty,
        arena: std.mem.Allocator,

        pub fn call(my: *My, entry: Tree.Entry, before: bool) !void {
            if (!before or entry.id == my.outer.root.id)
                return;
            if (my.ap.is_worker and !entry.data.is_worker)
                return;
            const cost = my.fitCost(entry) orelse return;
            const candidate: Candidate = .{
                .id = entry.id,
                .same_grove = if (my.grove_id) |id| entry.data.definedInGrove(id) else false,
                .implicit = entry.data.isKind(.Implicit),
                .cost = cost,
            };
            if (my.best) |best| {
                switch (candidate.compare(best)) {
                    .lt => {},
                    .eq => {
                        try my.tied.append(my.arena, candidate.id);
                        return;
                    },
                    .gt => return,
                }
            }
            my.best = candidate;
            my.tied.clearRetainingCapacity();
        }

        fn fitCost(my: My, leaf: Tree.Entry) ?usize {
            var cost: usize = 0;
            var entry = leaf;
            for (0..my.ap.parts.items.len) |i| {
                const part = my.ap.parts.items[my.ap.parts.items.len - 1 - i];
                while (entry.id != my.outer.root.id) {
                    const name = entry.data.name orelse return null;
                    entry = (my.outer.tree.parent(entry.id) catch return null) orelse return null;
                    if (std.ascii.eqlIgnoreCase(part.content, name))
                        break;
                    if (my.ap.is_absolute or i == 0)
                        return null;
                    cost += 1;
                } else return null;
            }
            if (my.ap.is_absolute and entry.id != my.outer.root.id)
                return null;
            return cost;
        }
    }{ .ap = ap, .grove_id = grove_id, .outer = self, .arena = arena };

    // Definitions below an implicit parent can belong to a different grove than that parent.
    try self.tree.dfs(self.root.id, &cb);
    const best = cb.best orelse return null;
    return .{ .id = best.id, .alternatives = cb.tied.items };
}

pub fn addAncestralDependency(self: *Self, node: Tree.Id, parent: Tree.Id) !bool {
    if (node == parent)
        // No self-ancestors
        return false;

    var ancestors = &self.tree.ptr(node).ancestors;
    for (ancestors.items) |ancestor|
        if (ancestor == parent)
            return false;
    try ancestors.append(self.a, parent);
    return true;
}

pub fn addAncestralDependencies(self: *Self) !void {
    var cb = struct {
        const My = @This();
        outer: *Self,
        pub fn call(my: *My, entry: Tree.Entry, before: bool) !void {
            if (!before)
                return;
            if (try my.outer.tree.parent(entry.id)) |parent|
                _ = try my.outer.addAncestralDependency(entry.id, parent.id);
            entry.data.direct_ancestor_count = entry.data.ancestors
                .items.len;
        }
    }{ .outer = self };
    try self.tree.dfsAll(&cb);
}

pub fn aggregateDependencies(self: *Self) !void {
    var cb = struct {
        const My = @This();
        new_dep_count: u64 = 0,
        outer: *Self,
        pub fn call(my: *My, entry: Tree.Entry, before: bool) !void {
            if (!before)
                return;

            // Do not directly iterate on items since addAncestralDependency() might reallocate that
            for (0..entry.data.ancestors
                .items.len) |ix0|
            {
                const ancestor = entry.data.ancestors
                    .items[ix0];
                for (my.outer.tree.cptr(ancestor).ancestors
                    .items) |ancestor2|
                {
                    if (try my.outer.addAncestralDependency(entry.id, ancestor2))
                        my.new_dep_count += 1;
                }
            }
        }
    }{ .outer = self };

    while (true) {
        cb.new_dep_count = 0;
        try self.tree.dfsAll(&cb);
        if (cb.new_dep_count == 0)
            break;
        std.log.info("Found {} new ancestors, aggregating again", .{cb.new_dep_count});
    }
}

pub fn aggregateData(self: *Self) !void {
    for (self.tree.nodes.items) |*entry| {
        for (entry.data.ancestors.items) |ancestor| {
            try entry.data.aggregate(self.tree.ptr(ancestor));
        }
    }
}

pub fn updateMeta(self: *Self, node: Tree.Id, meta: Meta) !void {
    try self.tree.ptr(node).updateMeta(meta);
}

pub fn write(self: Self, parent: *rubr.naft.Node) void {
    var n = parent.node("amp.Tree");
    defer n.deinit();

    for (self.tree.root_ids.items) |root_id| {
        try self.write_(&n, root_id);
    }
}
fn write_(self: Self, parent: *rubr.naft.Node, id: Tree.Id) !void {
    // &todo: use amp.Node.write for this
    var n = parent.node("Node");
    defer n.deinit();

    n.attr("id", id);

    const node = self.tree.cptr(id).*;
    if (node.name) |name|
        n.attr("name", name);
    if (node.is_worker)
        n.attr("is_worker", true);
    if (node.date_min) |date_min|
        n.attr("date_min", date_min);
    for (node.ancestors.items) |ancestor|
        n.attr("ancestor", ancestor);
    if (node.meta) |meta|
        meta.write(&n);
    for (node.locations.items) |location|
        location.write(&n);

    for (self.tree.childIds(id)) |child_id| {
        try self.write_(&n, child_id);
    }
}

pub fn format(self: Self, w: *std.Io.Writer) !void {
    rubr.naft.Node.write(self, w);
}

test "amp.Tree" {
    const ut = std.testing;

    var tree = try Self.init(ut.allocator);
    defer tree.deinit();

    (try tree.tree.addChild(tree.root.id)).data.init(ut.allocator, "a");
    (try tree.tree.addChild(tree.root.id)).data.init(ut.allocator, "b");
    (try tree.tree.addChild(tree.root.id)).data.init(ut.allocator, "c");

    std.debug.print("{f}", .{tree});

    try ut.expect(true);
}

test "amp.Tree resolves local definitions and respects absolute paths" {
    const a = std.testing.allocator;
    var tree = try Self.init(a);
    defer tree.deinit();

    var path = Path.init(a);
    defer path.deinit();
    try path.parts.appendSlice(a, &.{ .{ .content = "branch" }, .{ .content = "foreign" } });
    _ = try tree.addAbsolute(path, 0, 0, "foreign.md", null);
    path.parts.items[0].content = "other";
    path.parts.items[1].content = "local";
    const foreign = try tree.addAbsolute(path, 0, 0, "foreign.md", null);
    path.parts.items[0].content = "branch";
    const local = try tree.addAbsolute(path, 1, 0, "local.md", null);

    path.parts.items = path.parts.items[0..1];
    path.parts.items[0].content = "local";
    try std.testing.expectEqual(local, (try tree.resolve(path, 1, a)).?.id);
    path.is_absolute = true;
    try std.testing.expectEqual(null, try tree.resolve(path, 1, a));

    try path.parts.append(a, .{ .content = "local" });
    path.parts.items[0].content = "other";
    try std.testing.expectEqual(foreign, (try tree.resolve(path, 1, a)).?.id);
}

test "worker references select only marked definitions" {
    const a = std.testing.allocator;
    var tree = try Self.init(a);
    defer tree.deinit();
    var path = Path.init(a);
    defer path.deinit();

    try path.parts.appendSlice(a, &.{ .{ .content = "person" }, .{ .content = "lander" } });
    const ordinary = try tree.addAbsolute(path, 0, 0, "person.md", null);
    path.is_worker = true;
    try std.testing.expectEqual(null, try tree.resolve(path, 0, a));
    path.parts.items[0].content = "team";
    const worker = try tree.addAbsolute(path, 0, 0, "team.md", null);
    try std.testing.expect(tree.tree.cptr(worker).is_worker);
    try std.testing.expect(!tree.tree.cptr(ordinary).is_worker);

    path.parts.clearRetainingCapacity();
    try path.parts.append(a, .{ .content = "lander" });
    try std.testing.expectEqual(worker, (try tree.resolve(path, 0, a)).?.id);

    const worker_phony = try tree.addPhony(path);
    path.is_worker = false;
    const ordinary_phony = try tree.addPhony(path);
    try std.testing.expect(worker_phony != ordinary_phony);
}
