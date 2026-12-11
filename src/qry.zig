const std = @import("std");

const rubr = @import("rubr.zig");
const amp = @import("amp.zig");

pub const Query = struct {
    const Self = @This();
    const Statuses = std.EnumSet(amp.Status.Kind);
    const default_statuses: Statuses = .init(.{
        .Todo = true,
        .Wip = true,
        .Go = true,
        .Question = true,
        .Blocked = true,
    });
    const Filter = union(enum) {
        path: Mask,
        order: ?i32,
        wbs: ?amp.Wbs,
        cost: ?u32,
    };
    const WorkerFilter = struct {
        name: []const u8,
        direct: bool,
    };
    const Mask = struct {
        components: []const u8,
        absolute: bool,
        fuzzy: bool,
        direct_ancestors_only: bool,

        fn distance(self: Mask, path: amp.Path) ?f64 {
            var score: f64 = 0;
            var index: usize = 0;
            var parts = std.mem.splitScalar(u8, self.components, ':');
            while (parts.next()) |part| {
                while (index < path.parts.items.len) {
                    const component = path.parts.items[index];
                    index += 1;
                    if (self.componentDistance(part, component)) |dist| {
                        score += dist;
                        break;
                    }
                    if (self.absolute)
                        return null;
                } else return null;
            }
            return score;
        }

        fn nodeDistance(self: Mask, a: std.mem.Allocator, tree: *const amp.Tree, id: amp.Tree.Id) !?f64 {
            var path = try tree.ampPath(a, id);
            defer path.deinit();
            var best = self.distance(path);
            if (best == 0)
                return best;
            for (tree.path_aliases.items) |alias| {
                var alternate = (try tree.pathViaAlias(a, id, alias)) orelse continue;
                defer alternate.deinit();
                if (self.distance(alternate)) |dist| {
                    if (best == null or dist < best.?) best = dist;
                    if (best == 0) break;
                }
            }
            return best;
        }

        fn componentDistance(self: Mask, pattern: []const u8, component: amp.Path.Part) ?f64 {
            if (!self.fuzzy) return if (component.matchesName(pattern)) 0 else null;
            var best = fuzzyDistance(pattern, component.content);
            for (component.aliases) |alias| {
                if (fuzzyDistance(pattern, alias)) |score| {
                    if (best == null or score < best.?) best = score;
                }
            }
            return best;
        }

        fn fuzzyDistance(pattern: []const u8, name: []const u8) ?f64 {
            var skipped: usize = 0;
            const score = rubr.fuzz.distance(pattern, name, &skipped);
            return if (skipped == 0) score else null;
        }
    };

    pub const Rank = struct {
        tier: u2 = 2,
        active: bool = false,
        order: i32 = std.math.maxInt(i32),
        date: ?amp.Date = null,

        pub fn forNode(tree: *const amp.Tree, node: amp.Node) Rank {
            const status = if (node.meta) |meta| meta.status else null;
            const active = isActive(tree, node, status);
            return .{
                .tier = priorityTier(status, active),
                .active = active,
                .order = node.order(),
                .date = node.date_min,
            };
        }

        pub fn compare(a: Rank, b: Rank) std.math.Order {
            if (a.tier != b.tier)
                return std.math.order(a.tier, b.tier);
            if (a.order != b.order)
                return std.math.order(a.order, b.order);
            return amp.Date.order(a.date, b.date);
        }
    };

    pub const Match = struct {
        id: usize,
        rank: Rank,
        score: f64,

        fn lessThan(_: void, a: Match, b: Match) bool {
            const order = a.rank.compare(b.rank);
            if (order != .eq)
                return order == .lt;
            return a.score < b.score;
        }
    };

    a: std.mem.Allocator,
    today: rubr.datex.Date,
    default_worker: ?[]const u8,
    cutoff: ?rubr.datex.Date = null,
    filters: std.ArrayList(Filter) = .empty,
    worker_filters: std.ArrayList(WorkerFilter) = .empty,
    statuses: Statuses = .{},
    statusless: bool = false,

    pub fn init(a: std.mem.Allocator, today: rubr.datex.Date, default_worker: ?[]const u8) Self {
        return .{ .a = a, .today = today, .default_worker = default_worker };
    }

    pub fn deinit(self: *Self) void {
        self.filters.deinit(self.a);
        self.worker_filters.deinit(self.a);
    }

    pub fn setup(self: *Self, part: []const u8) !void {
        if (part.len == 0)
            return;
        if (std.mem.eql(u8, part, "~")) {
            self.statusless = true;
            return;
        }
        if (part[0] == '[' or std.mem.indexOfScalar(u8, ".*/?!><-", part[0]) != null) {
            if (part[0] == '[') {
                if (part.len != 3 or part[2] != ']')
                    return error.InvalidQuery;
                self.statuses.insert(statusSymbol(part[1]) orelse return error.InvalidQuery);
            } else {
                for (part) |symbol| {
                    if (std.mem.indexOfScalar(u8, ".*/?!><-", symbol) == null)
                        return error.InvalidQuery;
                    self.statuses.insert(statusSymbol(symbol) orelse unreachable);
                }
            }
            return;
        }

        const value = part[1..];
        if (part[0] == '@') {
            const direct = std.mem.startsWith(u8, value, "@");
            try self.worker_filters.append(self.a, .{ .name = if (direct) value[1..] else value, .direct = direct });
            return;
        }

        const filter: Filter = switch (part[0]) {
            '#' => .{ .order = if (value.len == 0) null else std.fmt.parseInt(i32, value, 10) catch return error.InvalidQuery },
            '$' => .{ .cost = if (value.len == 0) null else (amp.Cost.parse(value) orelse return error.InvalidQuery).value },
            '=' => .{ .wbs = if (value.len == 0) null else try parseWbs(value) },
            else => blk: {
                var input: rubr.strng.Strange = .{ .content = part };
                if (amp.Date.parse(&input, .{})) |date| {
                    if (self.cutoff == null or date.date.epoch_day.day < self.cutoff.?.epoch_day.day)
                        self.cutoff = date.date;
                    return;
                }
                const direct_ancestors_only = input.popChar('^');
                const fuzzy = input.popChar('~');
                const absolute = input.popChar(':');
                const components = input.str();
                var parts = std.mem.splitScalar(u8, components, ':');
                while (parts.next()) |component| {
                    if (component.len == 0)
                        return error.InvalidQuery;
                }
                break :blk .{ .path = .{
                    .components = components,
                    .absolute = absolute,
                    .fuzzy = fuzzy,
                    .direct_ancestors_only = direct_ancestors_only,
                } };
            },
        };
        try self.filters.append(self.a, filter);
    }

    // LSP supplies a single query string, while the CLI supplies individual arguments.
    pub fn setupText(self: *Self, text: []const u8) !void {
        var rest = std.mem.trimStart(u8, text, &std.ascii.whitespace);
        while (rest.len > 0) {
            const end = if (std.mem.startsWith(u8, rest, "[ ]") and
                (rest.len == 3 or std.ascii.isWhitespace(rest[3])))
                @as(usize, 3)
            else
                std.mem.indexOfAny(u8, rest, &std.ascii.whitespace) orelse rest.len;
            try self.setup(rest[0..end]);
            rest = std.mem.trimStart(u8, rest[end..], &std.ascii.whitespace);
        }
    }

    fn statusSymbol(symbol: u8) ?amp.Status.Kind {
        return switch (symbol) {
            '.', ' ' => .Todo,
            '*' => .Go,
            '/' => .Wip,
            'x' => .Done,
            '?' => .Question,
            'i' => .Info,
            '!' => .Blocked,
            '>' => .Forward,
            '<' => .Planned,
            '-' => .Canceled,
            '@' => .Assigned,
            else => null,
        };
    }

    fn parseWbs(value: []const u8) !amp.Wbs {
        var input: rubr.strng.Strange = .{ .content = value };
        const wbs = amp.Wbs.parse(&input, .{}) orelse return error.InvalidQuery;
        if (!input.empty())
            return error.InvalidQuery;
        return wbs;
    }

    pub fn collect(self: Self, tree: *const amp.Tree, max_order: i32) !std.ArrayList(Match) {
        var matches: std.ArrayList(Match) = .empty;
        errdefer matches.deinit(self.a);
        const statuses = if (self.statuses.count() == 0) default_statuses else self.statuses;

        for (tree.tree.nodes.items, 0..) |entry, id| {
            const node = entry.data;
            if (node.locations.items.len == 0 or node.order() > max_order)
                continue;
            const status = if (node.meta) |meta| meta.status else null;
            if (self.statusless) {
                if (status != null or self.statuses.count() != 0)
                    continue;
            } else if (status) |present| {
                if (!statuses.contains(present.kind))
                    continue;
            } else continue;

            const cutoff = self.cutoff orelse self.today;
            if (node.date_min) |date| {
                if (date.date.epoch_day.day > cutoff.epoch_day.day)
                    continue;
            }

            if (!self.matchesWorkers(node))
                continue;
            const score = (try self.distance(tree, id, node)) orelse continue;
            try matches.append(self.a, .{
                .id = id,
                .rank = .forNode(tree, node),
                .score = score,
            });
        }
        std.sort.block(Match, matches.items, {}, Match.lessThan);
        return matches;
    }

    fn matchesWorkers(self: Self, node: amp.Node) bool {
        const meta = node.meta orelse return self.worker_filters.items.len == 0;
        const workers = meta.workers.items;
        if (self.worker_filters.items.len == 0) {
            if (workers.len == 0)
                return true;
            const default_worker = self.default_worker orelse return false;
            return meta.hasWorker(.{ .name = default_worker });
        }

        for (self.worker_filters.items) |filter| {
            const assignments = if (filter.direct) workers[0..node.self_worker_count] else workers;
            if (filter.name.len == 0 and assignments.len > 0)
                return true;
            for (assignments) |assignment| {
                if (std.mem.eql(u8, assignment.name, filter.name))
                    return true;
            }
        }
        return false;
    }

    fn distance(self: Self, tree: *const amp.Tree, id: usize, node: amp.Node) !?f64 {
        const meta = node.meta orelse amp.Meta.init(self.a);

        var score: f64 = 0;
        for (self.filters.items) |filter| {
            switch (filter) {
                .path => |mask| {
                    var best = if (mask.direct_ancestors_only) null else try mask.nodeDistance(self.a, tree, id);
                    const ancestors = if (mask.direct_ancestors_only)
                        node.ancestors.items[0..node.direct_ancestor_count]
                    else
                        node.ancestors.items;
                    for (ancestors) |ancestor| {
                        if (best == 0) break;
                        if (try mask.nodeDistance(self.a, tree, ancestor)) |dist| {
                            if (best == null or dist < best.?) best = dist;
                        }
                    }
                    score += best orelse return null;
                },
                .order => |minimum| {
                    const order = meta.order orelse return null;
                    if (minimum) |value| {
                        if (order.value < value)
                            return null;
                    }
                },
                .wbs => |minimum| {
                    const wbs = meta.wbs orelse return null;
                    if (minimum) |value| {
                        if (wbs.compare(value) == .lt)
                            return null;
                    }
                },
                .cost => |minimum| {
                    _ = meta.cost orelse return null;
                    if (minimum) |value| {
                        if (node.my_cost < value)
                            return null;
                    }
                },
            }
        }
        return score;
    }

    fn isActive(tree: *const amp.Tree, node: amp.Node, status: ?amp.Status) bool {
        if (status != null and status.?.kind == .Wip)
            return true;
        for (node.ancestors.items) |ancestor| {
            const parent_meta = tree.tree.cptr(ancestor).meta orelse continue;
            const parent_status = parent_meta.status orelse continue;
            if (parent_status.kind == .Wip)
                return true;
        }
        return false;
    }

    fn priorityTier(status: ?amp.Status, active: bool) u2 {
        return switch ((status orelse return 2).kind) {
            .Wip => 0,
            .Question, .Blocked => if (active) 0 else 1,
            .Todo, .Go => 1,
            else => 2,
        };
    }
};
