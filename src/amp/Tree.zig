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

pub const PathAlias = struct {
    target: Id,
    parts: []Path.Part,
};

a: std.mem.Allocator,
tree: Tree,
root: Tree.Entry = undefined,
phony: Tree.Entry = undefined,

names: std.ArrayList([]const u8) = .empty,
path_aliases: std.ArrayList(PathAlias) = .empty,
autodef_synonyms: std.AutoHashMapUnmanaged(Id, Id) = .empty,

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
    for (self.path_aliases.items) |alias| self.a.free(alias.parts);
    self.path_aliases.deinit(self.a);
    self.autodef_synonyms.deinit(self.a);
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
        const node = self.tree.cptr(id);
        if (node.name) |name|
            try ap.parts.append(ap.a, .{ .content = name, .aliases = node.aliases.items });
    }
}

// Called after canonical definitions are built, so an alias cannot merge two sibling nodes.
pub fn addNameAlias(self: *Self, id: Id, name: []const u8) !bool {
    const parent = (try self.tree.parent(id)) orelse return false;
    for (self.tree.childIds(parent.id)) |sibling| {
        if (self.tree.cptr(sibling).matchesName(name)) return sibling == id;
    }
    const node = self.tree.ptr(id);
    try node.aliases.append(self.a, try self.storeName(name));
    return true;
}

// An explicit absolute alias can claim a generated definition for references.
pub fn addAbsoluteAlias(self: *Self, id: Id, path: Path) !bool {
    const source = self.findChildPath(self.root.id, path.parts.items, false) orelse
        return self.addPathAlias(id, path);
    if (source == id) return true;
    if (self.autodef_synonyms.get(source)) |target| return target == id;

    const node = self.tree.cptr(source);
    if (!node.isKind(.Definition) or node.has_explicit_definition) return false;

    // Each synonym must name its final canonical node. Reject chains and cycles.
    if (self.autodef_synonyms.contains(id)) return false;
    var targets = self.autodef_synonyms.valueIterator();
    while (targets.next()) |target| {
        if (target.* == source) return false;
    }

    try self.autodef_synonyms.put(self.a, source, id);
    return true;
}

pub fn canonicalId(self: Self, id: Id) Id {
    return self.autodef_synonyms.get(id) orelse id;
}

pub fn addPathAlias(self: *Self, id: Id, path: Path) !bool {
    var arena = std.heap.ArenaAllocator.init(self.a);
    defer arena.deinit();
    var spelling = path;
    spelling.is_worker = false;
    if (try self.resolve(spelling, null, arena.allocator())) |match|
        return match.id == id and match.alternatives.len == 0;
    for (self.path_aliases.items) |alias| {
        if (alias.parts.len <= path.parts.items.len) continue;
        for (alias.parts[0..path.parts.items.len], path.parts.items) |existing, proposed| {
            if (!existing.matchesName(proposed.content)) break;
        } else {
            if (self.findChildPath(id, alias.parts[path.parts.items.len..], true)) |target| {
                if (target != alias.target) return false;
            }
        }
    }
    const parts = try self.a.alloc(Path.Part, path.parts.items.len);
    errdefer self.a.free(parts);
    for (parts, path.parts.items) |*part, source|
        part.* = .{ .content = try self.storeName(source.content) };
    try self.path_aliases.append(self.a, .{ .target = id, .parts = parts });
    return true;
}

fn findChildPath(self: Self, root: Id, parts: []const Path.Part, use_aliases: bool) ?Id {
    var parent = root;
    for (parts) |part| {
        for (self.tree.childIds(parent)) |child| {
            const node = self.tree.cptr(child);
            const name = node.name orelse continue;
            const matches = if (use_aliases) node.matchesName(part.content) else std.ascii.eqlIgnoreCase(name, part.content);
            if (matches) {
                parent = child;
                break;
            }
        } else return null;
    }
    return parent;
}

fn storeName(self: *Self, name: []const u8) ![]const u8 {
    const stored = try std.ascii.allocLowerString(self.a, name);
    errdefer self.a.free(stored);
    try self.names.append(self.a, stored);
    return stored;
}

pub fn pathViaAlias(self: Self, a: std.mem.Allocator, id: Id, alias: PathAlias) !?Path {
    var cursor = id;
    var descendants: usize = 0;
    while (cursor != alias.target) : (descendants += 1) {
        const parent = (try self.tree.parent(cursor)) orelse return null;
        if (self.tree.cptr(cursor).name == null) return null;
        cursor = parent.id;
    }

    var path = Path.init(a);
    errdefer path.deinit();
    path.is_worker = self.tree.cptr(id).is_worker;
    try path.parts.resize(a, alias.parts.len + descendants);
    @memcpy(path.parts.items[0..alias.parts.len], alias.parts);
    cursor = id;
    var index = path.parts.items.len;
    while (index > alias.parts.len) {
        index -= 1;
        const node = self.tree.cptr(cursor);
        path.parts.items[index] = .{ .content = node.name.?, .aliases = node.aliases.items };
        cursor = (try self.tree.parent(cursor)).?.id;
    }
    return path;
}

pub fn addAbsolute(self: *Self, ap: Path, grove_id: usize, mero_id: mero.Tree.Id, filepath: []const u8, pos: ?filex.Pos) !Tree.Id {
    var did_add: bool = false;
    const leaf_id = try self.addAbsolute_(self.root.id, ap, &did_add);

    if (!did_add)
        std.log.debug("Absolute entry for {f} already exists for {s}", .{ ap, filepath });

    var location: Node.Location = .{ .kind = .Definition, .grove_id = grove_id, .path = filepath, .mero_id = mero_id, .pos = pos };

    const node = self.tree.ptr(leaf_id);
    try node.appendLocation(location);
    node.has_explicit_definition = node.has_explicit_definition or pos != null;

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
            const name = try self.storeName(part.content);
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

// Index ordinary matches in DFS order and keep partial alias paths as fallbacks.
pub const ReferenceIndex = struct {
    const NameContext = struct {
        pub fn hash(_: NameContext, name: []const u8) u64 {
            var value = std.hash.Fnv1a_64.init();
            for (name) |byte|
                value.update(&.{std.ascii.toLower(byte)});
            return value.final();
        }

        pub fn eql(_: NameContext, a: []const u8, b: []const u8) bool {
            return std.ascii.eqlIgnoreCase(a, b);
        }
    };

    names: std.HashMapUnmanaged([]const u8, std.ArrayList(Id), NameContext, 80) = .empty,

    alias_prefixes: std.HashMapUnmanaged([]const u8, std.ArrayList(PathAlias), NameContext, 80) = .empty,

    pub fn build(tree: *Self, arena: std.mem.Allocator) !ReferenceIndex {
        var index: ReferenceIndex = .{};
        var alias_names: std.AutoHashMapUnmanaged(Id, std.ArrayList([]const u8)) = .empty;
        for (tree.path_aliases.items) |alias| {
            const last = rubr.slc.last(alias.parts) orelse continue;
            const entry = try alias_names.getOrPut(arena, alias.target);
            if (!entry.found_existing)
                entry.value_ptr.* = .empty;
            try entry.value_ptr.append(arena, last.content);
            for (alias.parts[0 .. alias.parts.len - 1], 1..) |part, len| {
                const prefixes = try index.alias_prefixes.getOrPut(arena, part.content);
                if (!prefixes.found_existing) prefixes.value_ptr.* = .empty;
                try prefixes.value_ptr.append(arena, .{ .target = alias.target, .parts = alias.parts[0..len] });
            }
        }

        var cb = struct {
            index: *ReferenceIndex,
            alias_names: *const @TypeOf(alias_names),
            arena: std.mem.Allocator,
            root: Id,

            pub fn call(my: @This(), entry: Tree.Entry, before: bool) !void {
                if (!before or entry.id == my.root)
                    return;
                if (entry.data.name) |name|
                    try my.index.add(my.arena, name, entry.id);
                for (entry.data.aliases.items) |alias|
                    try my.index.add(my.arena, alias, entry.id);
                if (my.alias_names.get(entry.id)) |names| {
                    for (names.items) |name|
                        try my.index.add(my.arena, name, entry.id);
                }
            }
        }{ .index = &index, .alias_names = &alias_names, .arena = arena, .root = tree.root.id };
        try tree.tree.dfs(tree.root.id, &cb);
        return index;
    }

    fn add(self: *ReferenceIndex, arena: std.mem.Allocator, name: []const u8, id: Id) !void {
        const entry = try self.names.getOrPut(arena, name);
        if (!entry.found_existing)
            entry.value_ptr.* = .empty;
        if (rubr.slc.last(entry.value_ptr.items) != id)
            try entry.value_ptr.append(arena, id);
    }

    pub fn resolve(self: *const ReferenceIndex, tree: *Self, ap: Path, grove_id: ?usize, arena: std.mem.Allocator) !?Resolution {
        const last = rubr.slc.last(ap.parts.items) orelse return null;
        const candidates = if (self.names.get(last.content)) |names| names.items else &.{};
        const prefixes = if (self.alias_prefixes.get(last.content)) |aliases| aliases.items else &.{};
        return tree.resolveCandidates(ap, grove_id, arena, candidates, prefixes);
    }
};

pub fn resolve(self: *Self, ap: Path, grove_id: ?usize, arena: std.mem.Allocator) !?Resolution {
    return self.resolveCandidates(ap, grove_id, arena, null, &.{});
}

fn resolveCandidates(self: *Self, ap: Path, grove_id: ?usize, arena: std.mem.Allocator, candidates: ?[]const Id, prefixes: []const PathAlias) !?Resolution {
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
            const cost = my.bestFitCost(entry) orelse return;
            try my.consider(entry.id, cost);
        }

        fn consider(my: *My, target: Id, cost: usize) !void {
            const canonical_id = my.outer.canonicalId(target);
            const node = my.outer.tree.cptr(canonical_id);
            if (my.ap.is_worker and !node.is_worker)
                return;
            const candidate: Candidate = .{
                .id = canonical_id,
                .same_grove = if (my.grove_id) |id| node.definedInGrove(id) else false,
                .implicit = node.isKind(.Implicit),
                .cost = cost,
            };
            if (my.best) |best| {
                switch (candidate.compare(best)) {
                    .lt => {},
                    .eq => {
                        if (candidate.id != best.id and std.mem.indexOfScalar(Id, my.tied.items, candidate.id) == null)
                            try my.tied.append(my.arena, candidate.id);
                        return;
                    },
                    .gt => return,
                }
            }
            my.best = candidate;
            my.tied.clearRetainingCapacity();
        }

        const Components = struct {
            tree: *const Self,
            next_id: ?Id,
            alias: ?PathAlias,
            prefix: []const Path.Part = &.{},

            fn next(it: *Components) ?Path.Part {
                if (it.next_id) |id| {
                    if (it.alias) |alias| {
                        if (id == alias.target) {
                            it.prefix = alias.parts;
                            it.next_id = null;
                            return it.next();
                        }
                    }
                    if (id == it.tree.root.id) return null;
                    const node = it.tree.tree.cptr(id);
                    const name = node.name orelse return null;
                    const parent = it.tree.tree.parent(id) catch unreachable;
                    it.next_id = if (parent) |entry| entry.id else null;
                    return .{ .content = name, .aliases = node.aliases.items };
                }
                if (it.prefix.len == 0) return null;
                const last = it.prefix[it.prefix.len - 1];
                it.prefix.len -= 1;
                return last;
            }

            fn atRoot(it: Components) bool {
                if (it.next_id) |id| return id == it.tree.root.id;
                return it.prefix.len == 0;
            }
        };

        fn bestFitCost(my: My, entry: Tree.Entry) ?usize {
            var best = my.fitCost(.{ .tree = my.outer, .next_id = entry.id, .alias = null });
            if (best == 0) return best;
            for (my.outer.path_aliases.items) |alias| {
                if (my.fitCost(.{ .tree = my.outer, .next_id = entry.id, .alias = alias })) |cost| {
                    if (best == null or cost < best.?) best = cost;
                    if (cost == 0) break;
                }
            }
            return best;
        }

        fn fitCost(my: My, components: Components) ?usize {
            var iterator = components;
            var cost: usize = 0;
            for (0..my.ap.parts.items.len) |i| {
                const part = my.ap.parts.items[my.ap.parts.items.len - 1 - i];
                while (iterator.next()) |component| {
                    if (component.matchesName(part.content)) break;
                    if (my.ap.is_absolute or i == 0) return null;
                    cost += 1;
                } else return null;
            }
            if (my.ap.is_absolute and !iterator.atRoot()) return null;
            return cost;
        }
    }{ .ap = ap, .grove_id = grove_id, .outer = self, .arena = arena };

    if (candidates) |ids| {
        for (ids) |id|
            try cb.call(.{ .id = id, .data = self.tree.ptr(id) }, true);
    } else {
        try self.tree.dfs(self.root.id, &cb);
    }
    if (cb.best == null) {
        for (prefixes) |prefix| {
            const cost = cb.fitCost(.{ .tree = self, .next_id = null, .alias = null, .prefix = prefix.parts }) orelse continue;
            try cb.consider(prefix.target, cost);
        }
    }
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
    for (node.aliases.items) |alias|
        n.attr("alias", alias);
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

test "AMP aliases resolve descendants without creating nodes" {
    const a = std.testing.allocator;
    var tree = try Self.init(a);
    defer tree.deinit();

    var path = Path.init(a);
    defer path.deinit();
    path.is_absolute = true;
    try path.parts.appendSlice(a, &.{ .{ .content = "project" }, .{ .content = "report" } });
    const report = try tree.addAbsolute(path, 0, 0, "report.md", null);
    try path.parts.append(a, .{ .content = "review" });
    const review = try tree.addAbsolute(path, 0, 0, "report.md", null);
    path.parts.items.len = 2;
    path.parts.items[1].content = "other";
    const other = try tree.addAbsolute(path, 0, 0, "other.md", null);
    const count = tree.tree.nodes.items.len;

    try std.testing.expect(try tree.addNameAlias(report, "Summary"));
    try std.testing.expect(!try tree.addNameAlias(other, "summary"));
    try std.testing.expect(!try tree.addPathAlias(report, path));

    path.parts.items[0].content = "archive";
    path.parts.items[1].content = "old";
    try std.testing.expect(try tree.addPathAlias(report, path));
    try std.testing.expect(!try tree.addPathAlias(other, path));

    var scratch = std.heap.ArenaAllocator.init(a);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const index = try ReferenceIndex.build(&tree, arena);
    try std.testing.expectEqual(report, (try index.resolve(&tree, path, 0, arena)).?.id);

    try path.parts.append(a, .{ .content = "review" });
    try std.testing.expectEqual(review, (try tree.resolve(path, 0, a)).?.id);
    try std.testing.expectEqual(review, (try index.resolve(&tree, path, 0, arena)).?.id);
    path.parts.items[0].content = "project";
    path.parts.items[1].content = "SUMMARY";
    try std.testing.expectEqual(review, (try tree.resolve(path, 0, a)).?.id);
    try std.testing.expectEqual(review, (try index.resolve(&tree, path, 0, arena)).?.id);
    path.parts.items.len = 1;
    path.parts.items[0].content = "SUMMARY";
    path.is_absolute = false;
    try std.testing.expectEqual(report, (try index.resolve(&tree, path, 0, arena)).?.id);
    path.parts.items[0].content = "ARCHIVE";
    try std.testing.expectEqual(report, (try index.resolve(&tree, path, 0, arena)).?.id);
    path.is_absolute = true;
    try std.testing.expectEqual(report, (try index.resolve(&tree, path, 0, arena)).?.id);
    path.parts.items[0].content = "project";
    try std.testing.expectEqual((try tree.resolve(path, 0, arena)).?.id, (try index.resolve(&tree, path, 0, arena)).?.id);
    try std.testing.expectEqual(count, tree.tree.nodes.items.len);
}

test "absolute autodef synonyms consolidate reference candidates only" {
    const a = std.testing.allocator;
    var tree = try Self.init(a);
    defer tree.deinit();
    var scratch = std.heap.ArenaAllocator.init(a);
    defer scratch.deinit();
    const arena = scratch.allocator();

    var path = Path.init(a);
    defer path.deinit();
    path.is_absolute = true;
    try path.parts.appendSlice(a, &.{ .{ .content = "auro" }, .{ .content = "korg" } });
    const source = try tree.addAbsolute(path, 0, 0, "source", null);
    try path.parts.append(a, .{ .content = "liveextreme" });
    const child = try tree.addAbsolute(path, 0, 1, "child", null);
    path.parts.items.len = 2;
    path.parts.items[0].content = "company";
    const canonical = try tree.addAbsolute(path, 0, 2, "canonical", null);
    path.parts.items[0].content = "auro";

    try std.testing.expect(try tree.addAbsoluteAlias(canonical, path));
    try std.testing.expectEqual(canonical, (try tree.resolve(path, 0, arena)).?.id);
    try std.testing.expectEqual(source, (try tree.tree.parent(child)).?.id);

    path.is_absolute = false;
    _ = path.parts.orderedRemove(0);
    const index = try ReferenceIndex.build(&tree, arena);
    const result = (try index.resolve(&tree, path, 0, arena)).?;
    try std.testing.expectEqual(canonical, result.id);
    try std.testing.expectEqual(@as(usize, 0), result.alternatives.len);

    path.is_absolute = true;
    try path.parts.insert(a, 0, .{ .content = "auro" });
    try path.parts.append(a, .{ .content = "liveextreme" });
    try std.testing.expectEqual(child, (try index.resolve(&tree, path, 0, arena)).?.id);
    path.parts.items[0].content = "company";
    try std.testing.expectEqual(null, try index.resolve(&tree, path, 0, arena));

    path.parts.items.len = 2;
    path.parts.items[0].content = "independent";
    const independent = try tree.addAbsolute(path, 0, 3, "independent", .{});
    try std.testing.expect(!try tree.addAbsoluteAlias(canonical, path));
    path.is_absolute = false;
    _ = path.parts.orderedRemove(0);
    const ambiguous = (try tree.resolve(path, 0, arena)).?;
    try std.testing.expectEqual(canonical, ambiguous.id);
    try std.testing.expectEqualSlices(Id, &.{independent}, ambiguous.alternatives);
}
