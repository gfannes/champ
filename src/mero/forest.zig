const std = @import("std");

const dto = @import("dto.zig");
const cfg = @import("../cfg.zig");
const mero = @import("../mero.zig");
const amp = @import("../amp.zig");
const filex = @import("../filex.zig");
const Rank = @import("../qry.zig").Query.Rank;

const rubr = @import("../rubr.zig");
const Env = rubr.Env;
const walker = rubr.walker;
const strings = rubr.strings;

fn fileStemName(stem: []const u8) []const u8 {
    var digits: usize = 0;
    while (digits < stem.len and std.ascii.isDigit(stem[digits])) : (digits += 1) {}
    if (digits == 0 or digits + 1 >= stem.len or stem[digits] != '-') return stem;

    // Daily notes must keep their year so different years do not share metadata.
    if (digits == 4) {
        var input: rubr.strng.Strange = .{ .content = stem };
        if (amp.Date.parse(&input, .{ .allow_yyyy = false }) != null) return stem;
    }
    return stem[digits + 1 ..];
}

test "file autodef keeps dated notes distinct and strips numeric task prefixes" {
    try std.testing.expectEqualStrings("2025-04-01", fileStemName("2025-04-01"));
    try std.testing.expectEqualStrings("2027-04-01", fileStemName("2027-04-01"));
    try std.testing.expectEqualStrings("task", fileStemName("2027-task"));
}

pub const Error = error{
    ExpectedOffsets,
    OnlyOneDefAllowed,
    ExpectedAtLeastOneGrove,
    CouldNotParseAmp,
    ExpectedGroveId,
    ExpectedConfigDefault,
    TextMustHaveParent,
    ParagraphMustHaveParent,
    FileMustHaveParent,
    ExpectedAmpNode,
    UnknownConfigurationData,
    FoundConfigurationDataOutsideMetadataFile,
    NoData,
};

pub const Forest = struct {
    const Self = @This();

    pub const Issue = struct {
        pub const Kind = union(enum) {
            unresolved,
            ambiguous: amp.Tree.Resolution,
            invalid_amp: anyerror,
            invalid_config: anyerror,
            missing_parent,
            unsupported_extension,
            alias_collision,
        };

        kind: Kind,
        filepath: []const u8,
        token: []const u8,
        pos: filex.Pos = .{},
        mero_id: ?mero.Tree.Id = null,
        rank: Rank = .{},

        pub fn message(self: Issue, forest: *const Forest, a: std.mem.Allocator) ![]const u8 {
            return switch (self.kind) {
                .unresolved => std.fmt.allocPrint(a, "Unresolved reference '{s}'", .{self.token}),
                .invalid_amp => |err| std.fmt.allocPrint(a, "Invalid AMP '{s}': {s}", .{ self.token, @errorName(err) }),
                .invalid_config => |err| std.fmt.allocPrint(a, "Invalid configuration '{s}': {s}", .{ self.token, @errorName(err) }),
                .missing_parent => std.fmt.allocPrint(a, "No parent definition for '{s}'; treated as absolute", .{self.token}),
                .alias_collision => std.fmt.allocPrint(a, "AMP alias '{s}' conflicts with another node", .{self.token}),
                .unsupported_extension => std.fmt.allocPrint(a, "Unsupported extension '{s}'", .{self.token}),
                .ambiguous => |resolution| blk: {
                    var out = std.Io.Writer.Allocating.init(a);
                    defer out.deinit();
                    try out.writer.print("Ambiguous reference '{s}': ", .{self.token});
                    try writeCandidate(forest, a, &out.writer, resolution.id);
                    for (resolution.alternatives) |id| {
                        try out.writer.writeAll(", ");
                        try writeCandidate(forest, a, &out.writer, id);
                    }
                    break :blk try out.toOwnedSlice();
                },
            };
        }

        fn writeCandidate(forest: *const Forest, a: std.mem.Allocator, out: *std.Io.Writer, id: amp.Tree.Id) !void {
            var path = try forest.amp_tree.ampPath(a, id);
            defer path.deinit();
            path.is_absolute = true;
            try out.print("{f}", .{path});
        }

        fn lessThan(_: void, a: Issue, b: Issue) bool {
            return a.rank.compare(b.rank) == .lt;
        }
    };

    const AliasDeclaration = struct {
        target: amp.Tree.Id,
        grove_id: usize,
        path: amp.Path,
        explicitly_absolute: bool,
        issue: Issue,

        fn isSimple(self: AliasDeclaration) bool {
            return !self.path.is_absolute and self.path.parts.items.len == 1;
        }
    };
    const AliasTerms = std.AutoHashMapUnmanaged([*]const u8, void);

    env: Env,
    issues: std.ArrayList(Issue) = .empty,
    aral: std.heap.ArenaAllocator = undefined,
    analysis_arena: std.heap.ArenaAllocator = undefined,
    load_issues: []const Issue = &.{},
    valid: bool = false,
    mero_tree: mero.Tree = undefined,
    amp_tree: amp.Tree = undefined,

    pub fn init(self: *Self) !void {
        // &perf: Using a FBA works a bit faster.
        // if (builtin.mode == .ReleaseFast) {
        //     if (self.config.max_memsize) |max_memsize| {
        //         try self.stdoutw.print("Running with max_memsize {}MB\n", .{max_memsize / 1024 / 1024});
        //         self.maybe_fba = FBA.init(try self.gpaa.alloc(u8, max_memsize));
        //         // Rewire self.a to this fba
        //         self.a = (self.maybe_fba orelse unreachable).allocator();
        //     }
        // }
        self.amp_tree = try amp.Tree.init(self.env.a);
        self.aral = std.heap.ArenaAllocator.init(self.env.a);
        self.mero_tree = mero.Tree.init(self.env.a);
        self.analysis_arena = std.heap.ArenaAllocator.init(self.env.a);
    }
    pub fn deinit(self: *Self) void {
        var cb = struct {
            pub fn call(_: *@This(), entry: mero.Tree.Entry) !void {
                entry.data.deinit();
            }
        }{};
        self.mero_tree.each(&cb) catch {};
        self.mero_tree.deinit();
        self.amp_tree.deinit();
        self.analysis_arena.deinit();
        self.aral.deinit();
    }
    pub fn reinit(self: *Self) !void {
        const env = self.env;

        self.deinit();

        self.* = Self{ .env = env };
        try self.init();
    }

    pub fn load(self: *Self, config: *const cfg.file.Config) !void {
        var s: rubr.profile.Scope = .{ .a = self.env.a, .io = self.env.io };
        try s.init(5);
        defer s.deinit();

        try s.start(.{ .ix = 0, .name = "loadGroves" });

        const selected_groves = config.selected_groves orelse return error.ExpectedConfigDefault;
        if (rubr.slc.isEmpty(selected_groves))
            return error.ExpectedAtLeastOneGrove;

        for (config.groves) |cfg_grove| {
            if (strings.contains(u8, selected_groves, cfg_grove.name))
                try self.loadGrove(&cfg_grove);
        }

        self.load_issues = self.issues.items;
        self.issues = .empty;
        try self.analyze(&s);
        self.valid = true;
    }

    const IssueMutes = struct {
        ambiguous: bool = false,
        unresolved: bool = false,
        other: bool = false,
    };

    fn analyze(self: *Self, s: *rubr.profile.Scope) !void {
        try self.issues.appendSlice(self.analysis_arena.allocator(), self.load_issues);
        try s.mark(.{ .ix = 1, .name = "createDefs" });
        var alias_arena = std.heap.ArenaAllocator.init(self.env.a);
        defer alias_arena.deinit();
        const alias_allocator = alias_arena.allocator();
        var declarations: std.ArrayList(AliasDeclaration) = .empty;
        const issue_mutes = try alias_allocator.alloc(IssueMutes, self.mero_tree.nodes.items.len);
        try self.createDefs(alias_allocator, &declarations, issue_mutes);
        var alias_terms: AliasTerms = .empty;
        // Register sibling names first so complete paths can use them when checking collisions.
        for ([_]bool{ true, false }) |simple| {
            for (declarations.items) |alias| {
                if (alias.isSimple() != simple) continue;
                try alias_terms.put(alias_allocator, alias.issue.token.ptr, {});
                const added = if (simple)
                    try self.amp_tree.addNameAlias(alias.target, alias.path.parts.items[0].content)
                else if (alias.explicitly_absolute)
                    try self.amp_tree.addAbsoluteAlias(alias.target, alias.path)
                else
                    try self.amp_tree.addPathAlias(alias.target, alias.path);
                if (!added) {
                    try self.issues.append(self.analysis_arena.allocator(), alias.issue);
                    continue;
                }
                const node = self.amp_tree.tree.ptr(alias.target);
                node.is_worker = node.is_worker or alias.path.is_worker;
                try node.appendLocation(.{
                    .kind = .Definition,
                    .grove_id = alias.grove_id,
                    .path = alias.issue.filepath,
                    .mero_id = alias.issue.mero_id.?,
                    .pos = alias.issue.pos,
                });
            }
        }

        try s.mark(.{ .ix = 2, .name = "resolveAmps" });
        try self.resolveAmps(&alias_terms, alias_allocator, issue_mutes);

        try s.mark(.{ .ix = 3, .name = "aggregateAmps" });
        try self.aggregateAmps();

        try s.mark(.{ .ix = 4, .name = "aggregateData" });
        try self.amp_tree.aggregateData();
        var issue_count: usize = 0;
        for (self.issues.items) |issue| {
            var kept = issue;
            if (issue.mero_id) |id| {
                switch (issue.kind) {
                    .ambiguous, .unresolved => {},
                    else => {
                        var folder_id = id;
                        while (self.mero_tree.cptr(folder_id).type != .folder)
                            folder_id = (try self.mero_tree.parent(folder_id)).?.id;
                        if (issue_mutes[folder_id].other)
                            continue;
                    },
                }
                if (issue.kind == .unsupported_extension) {
                    // The ID identifies the enclosing folder, since the file was skipped.
                    kept.mero_id = null;
                } else if (self.mero_tree.cptr(id).amp_node) |node_id| {
                    kept.rank = .forNode(&self.amp_tree, self.amp_tree.tree.cptr(node_id).*);
                }
            }
            self.issues.items[issue_count] = kept;
            issue_count += 1;
        }
        self.issues.items.len = issue_count;
        std.sort.block(Issue, self.issues.items, {}, Issue.lessThan);

        try s.stop();

        std.log.info("Duration measurements for loading and parsing the data:\n{f}", .{s});
    }

    // Detached nodes stay in the backing array with their original IDs until deinit.
    pub fn reloadFile(self: *Self, config: *const cfg.file.Config, filepath: []const u8) !bool {
        const tree = &self.mero_tree;
        var file_id: ?mero.Tree.Id = null;
        for (tree.nodes.items, 0..) |node, id| {
            if (node.parent_id == null or node.data.type != .file or
                !std.mem.eql(u8, node.data.filepath, filepath)) continue;

            // Multiple groves can index the same file. Refresh them together with a full reload.
            if (file_id != null) return false;
            file_id = id;
        }
        const old_id = file_id orelse return false;
        const parent_id = (try tree.parent(old_id)).?.id;

        var root_id = parent_id;
        while (try tree.parent(root_id)) |parent| root_id = parent.id;
        const grove_id = tree.cptr(root_id).type.folder.grove_id orelse return false;
        const file = try std.Io.Dir.openFileAbsolute(self.env.io, filepath, .{});
        defer file.close(self.env.io);
        const stat = try file.stat(self.env.io);
        for (config.groves) |grove| {
            if (grove.id == grove_id) {
                if (grove.max_size) |max_size| {
                    if (stat.size >= max_size) return false;
                }
                break;
            }
        }

        var s: rubr.profile.Scope = .{ .a = self.env.a, .io = self.env.io };
        try s.init(5);
        defer s.deinit();
        try s.start(.{ .ix = 0, .name = "reloadFile" });

        const old_count = tree.nodes.items.len;
        const child_count = tree.childIds(parent_id).len;
        const child_index = std.mem.indexOfScalar(mero.Tree.Id, tree.childIds(parent_id), old_id) orelse
            return error.ExpectedFileChild;
        const old_node = tree.cptr(old_id).*;
        var buffer: [1024]u8 = undefined;
        var reader = file.reader(self.env.io, &buffer);
        const content = try reader.interface.readAlloc(self.aral.allocator(), stat.size);

        errdefer {
            // Drop only the failed replacement from traversal, including on partial addChild failure.
            const parent = &tree.nodes.items[parent_id];
            parent.child_ids.items.len = child_count;
            parent.child_ids.items[child_index] = old_id;
            tree.nodes.items[old_id].parent_id = parent_id;
            if (tree.nodes.items.len > old_count)
                tree.nodes.items[old_count].parent_id = null;
        }
        const entry = try tree.addChild(parent_id);
        entry.data.* = .{
            .a = self.env.a,
            .type = .{ .file = .{ .language = old_node.type.file.language } },
            .filepath = old_node.filepath,
            .content = content,
        };
        var parser = try mero.Parser.init(self.env.a, entry.id, tree);
        try parser.parse();
        const children = &tree.nodes.items[parent_id].child_ids;
        children.items[child_index] = entry.id;
        children.items.len = child_count;
        tree.nodes.items[old_id].parent_id = null;

        const old_issues = self.issues;
        const old_arena = self.analysis_arena;
        var old_amp = self.amp_tree;
        const mappings = try self.env.a.alloc(?amp.Tree.Id, old_count);
        defer self.env.a.free(mappings);
        self.amp_tree = try amp.Tree.init(self.env.a);
        self.analysis_arena = std.heap.ArenaAllocator.init(self.env.a);
        self.issues = .empty;
        for (tree.nodes.items[0..old_count], mappings) |*node, *mapping| {
            mapping.* = node.data.amp_node;
            node.data.amp_node = null;
        }
        errdefer {
            self.amp_tree.deinit();
            self.analysis_arena.deinit();
            self.amp_tree = old_amp;
            self.analysis_arena = old_arena;
            self.issues = old_issues;
            for (tree.nodes.items[0..old_count], mappings) |*node, mapping|
                node.data.amp_node = mapping;
        }
        try self.analyze(&s);
        old_amp.deinit();
        var retired_arena = old_arena;
        retired_arena.deinit();
        return true;
    }

    pub fn findFile(self: *Self, name: []const u8) ?mero.Tree.Entry {
        const id = self.findFileId(name) orelse return null;
        return .{ .id = id, .data = self.mero_tree.ptr(id) };
    }

    pub fn findFileId(self: *const Self, name: []const u8) ?mero.Tree.Id {
        for (self.mero_tree.root_ids.items) |root_id| {
            if (self.findFileId_(name, root_id)) |id|
                return id;
        }
        return null;
    }

    pub fn sourceLine(self: *const Self, mero_id: ?mero.Tree.Id, row: usize) ![]const u8 {
        var id = mero_id;
        while (id) |current| {
            const node = self.mero_tree.cptr(current);
            if (node.type == .file) {
                var lines = std.mem.splitScalar(u8, node.content, '\n');
                for (0..row) |_| {
                    if (lines.next() == null)
                        return &.{};
                }
                return lines.next() orelse &.{};
            }
            id = if (try self.mero_tree.parent(current)) |parent| parent.id else null;
        }
        return &.{};
    }

    fn loadGrove(self: *Self, cfg_grove: *const cfg.file.Grove) !void {
        var cb = struct {
            const My = @This();
            const Stack = std.ArrayList(usize);

            env: Env,
            issues: *std.ArrayList(Issue),
            aa: std.mem.Allocator,
            cfg_grove: *const cfg.file.Grove,
            tree: *mero.Tree,

            node_stack: Stack = .empty,
            file_count: usize = 0,

            pub fn deinit(my: *My) void {
                my.node_stack.deinit(my.env.a);
            }

            pub fn call(my: *My, dir: std.Io.Dir, filepath: []const u8, maybe_offsets: ?walker.Offsets, kind: walker.Kind) !void {
                switch (kind) {
                    .Enter => {
                        var name: []const u8 = undefined;
                        var node_type: mero.Node.Type = undefined;
                        if (maybe_offsets) |offsets| {
                            name = filepath[offsets.name..];
                            node_type = .{ .folder = .{} };
                        } else {
                            name = "<ROOT>";
                            node_type = .{ .folder = .{ .grove_id = my.cfg_grove.id orelse return error.ExpectedGroveId } };
                        }

                        const entry = try my.tree.addChild(rubr.slc.last(my.node_stack.items));
                        const n = entry.data;
                        n.* = mero.Node{ .a = my.env.a };
                        n.type = node_type;
                        n.filepath = try my.aa.dupe(u8, filepath);

                        try my.node_stack.append(my.env.a, entry.id);
                    },
                    .Leave => {
                        if (my.node_stack.pop()) |folder_id| {
                            const sort_files = true;
                            if (sort_files) {
                                const file_ids = my.tree.childIdsMut(folder_id);
                                const Ftor = struct {
                                    pub fn lt(m: *const My, a: mero.Tree.Id, b: mero.Tree.Id) bool {
                                        // &perf: this uses the full filepath while we know that only the filename itself differs
                                        return std.mem.lessThan(u8, m.tree.cptr(a).filepath, m.tree.cptr(b).filepath);
                                    }
                                };
                                std.sort.block(
                                    mero.Tree.Id,
                                    file_ids,
                                    my,
                                    Ftor.lt,
                                );
                            }
                        }
                    },
                    .File => {
                        const offsets = maybe_offsets orelse return error.ExpectedOffsets;
                        const name = filepath[offsets.name..];

                        if (my.cfg_grove.include) |include| {
                            const ext = std.fs.path.extension(name);
                            if (!strings.contains(u8, include, ext))
                                // Skip this extension
                                return;
                        }

                        const my_ext = std.fs.path.extension(name);
                        if (mero.Language.from_extension(my_ext)) |language| {
                            if (my.cfg_grove.max_count) |max_count|
                                if (my.file_count >= max_count)
                                    return;
                            my.file_count += 1;

                            const file = try dir.openFile(my.env.io, name, .{});
                            defer file.close(my.env.io);

                            const stat = try file.stat(my.env.io);
                            const size_is_ok = if (my.cfg_grove.max_size) |max_size| stat.size < max_size else true;
                            if (!size_is_ok)
                                return;

                            var file_nid: usize = undefined;
                            {
                                const entry = try my.tree.addChild(rubr.slc.last(my.node_stack.items));
                                file_nid = entry.id;
                                const n = entry.data;
                                n.* = mero.Node{
                                    .a = my.env.a,
                                    .type = .{ .file = .{ .language = language } },
                                    .filepath = try my.aa.dupe(u8, filepath),
                                };
                                {
                                    var readbuf: [1024]u8 = undefined;
                                    var reader = file.reader(my.env.io, &readbuf);
                                    n.content = try reader.interface.readAlloc(my.aa, stat.size);
                                }
                            }

                            // &perf: parse in separate threads. Do take into account that this parser directly adds nodes to my.tree.
                            // To make this work, parse into a local Tree and merge that later under lock.
                            // Current performance: 1s for reading the data, 2.8s for parsing it: 3 threads should save 2.8s (out of a total of 3.9s).
                            var parser = try mero.Parser.init(my.env.a, file_nid, my.tree);
                            try parser.parse();
                        } else {
                            try my.issues.append(my.aa, .{
                                .kind = .unsupported_extension,
                                .filepath = try my.aa.dupe(u8, filepath),
                                .token = try my.aa.dupe(u8, my_ext),
                                .mero_id = rubr.slc.last(my.node_stack.items),
                            });
                        }
                    },
                }
            }
        }{ .env = self.env, .aa = self.aral.allocator(), .cfg_grove = cfg_grove, .tree = &self.mero_tree, .issues = &self.issues };
        defer cb.deinit();

        var dir = std.Io.Dir.openDirAbsolute(self.env.io, cfg_grove.filepath, .{}) catch |err| {
            std.log.err("Could not open grove folder '{s}'.", .{cfg_grove.filepath});
            return err;
        };
        defer dir.close(self.env.io);

        var w = walker.Walker{ .env = self.env };
        defer w.deinit();
        try w.walk(dir, &cb);
    }

    // Distribute the dependencies and aggregate the metadata
    fn aggregateAmps(self: *Self) !void {
        try self.amp_tree.addAncestralDependencies();
        try self.amp_tree.aggregateDependencies();
    }

    fn resolveAmps(self: *Self, alias_terms: *const AliasTerms, scratch: std.mem.Allocator, issue_mutes: []const IssueMutes) !void {
        const reference_index = try amp.Tree.ReferenceIndex.build(&self.amp_tree, scratch);
        var cb = struct {
            const My = @This();

            env: Env,
            issues: *std.ArrayList(Issue),
            aa: std.mem.Allocator,
            mero_tree: *const mero.Tree,
            amp_tree: *amp.Tree,
            alias_terms: *const AliasTerms,
            reference_index: *const amp.Tree.ReferenceIndex,
            issue_mutes: []const IssueMutes,
            file_mutes: IssueMutes = .{},

            filepath: []const u8 = &.{},
            grove_id: ?usize = null,
            is_new_file: bool = false,

            pub fn call(my: *My, entry: mero.Tree.Entry, before: bool) !void {
                if (!before)
                    return;

                const n = entry.data;
                switch (n.type) {
                    .folder => |folder| {
                        my.grove_id = folder.grove_id orelse my.grove_id;
                        my.filepath = n.filepath;
                    },
                    .file => {
                        my.filepath = n.filepath;
                        my.is_new_file = true;
                        const parent = (try my.mero_tree.parent(entry.id)).?;
                        my.file_mutes = my.issue_mutes[parent.id];
                    },
                    .text => |text| {
                        defer my.is_new_file = false;

                        var line: usize = n.content_rows.begin;
                        var cols: rubr.idx.Range = .{};

                        var meta = amp.Meta{ .a = my.env.a };
                        defer meta.deinit();

                        var is_first_definition: bool = true;

                        for (text.terms.slice) |term| {
                            const last_newline = switch (term.kind) {
                                .Newline, .Code, .Formula => std.mem.lastIndexOfScalar(u8, term.word, '\n'),
                                else => null,
                            };
                            defer if (last_newline) |offset| {
                                line += std.mem.count(u8, term.word, "\n");
                                cols.end = term.word.len - offset - 1;
                            };
                            cols.begin = cols.end;
                            cols.end += term.word.len;

                            if (term.kind == .Amp or term.kind == .Wikilink or term.kind == .Checkbox or term.kind == .Capital) {
                                var strange = rubr.strng.Strange{ .content = term.word };
                                // &meta Parse term for amp.Path and amp.Meta
                                if (amp.parse(&strange, &meta)) |maybe_ap_| {
                                    var maybe_ap = maybe_ap_;
                                    if (maybe_ap) |*ap| {
                                        defer ap.deinit();

                                        if (ap.is_definition and (is_first_definition or my.alias_terms.contains(term.word.ptr))) {
                                            // All non-first definitions will be treated as regular dependencies
                                            is_first_definition = false;
                                        } else if (ap.is_config) {
                                            // Nothing todo for configuration data here
                                        } else {
                                            const grove_id = my.grove_id orelse return error.ExpectedGroveId;

                                            const resolution = try my.reference_index.resolve(my.amp_tree, ap.*, my.grove_id, my.aa);
                                            const amp_node = if (resolution) |r| r.id else try my.amp_tree.addPhony(ap.*);
                                            const report_issue = if (resolution) |r|
                                                r.alternatives.len != 0 and !my.file_mutes.ambiguous
                                            else
                                                !my.file_mutes.unresolved;
                                            if (report_issue and !(term.kind == .Wikilink and my.file_mutes.other)) {
                                                try my.issues.append(my.aa, .{
                                                    .kind = if (resolution) |r| .{ .ambiguous = r } else .unresolved,
                                                    .filepath = my.filepath,
                                                    .token = term.word,
                                                    .pos = .{ .row = line, .cols = cols },
                                                    .mero_id = entry.id,
                                                });
                                            }
                                            if (n.amp_node) |n_amp_node| {
                                                if (ap.is_dependency) {
                                                    _ = try my.amp_tree.addAncestralDependency(amp_node, n_amp_node);
                                                } else {
                                                    _ = try my.amp_tree.addAncestralDependency(n_amp_node, amp_node);
                                                }
                                            }

                                            try my.amp_tree.addReference(amp_node, grove_id, entry.id, my.filepath, .{ .row = line, .cols = cols });
                                        }
                                    }
                                } else |err| {
                                    if (err == error.OutOfMemory)
                                        return err;
                                    try my.issues.append(my.aa, .{
                                        .kind = .{ .invalid_amp = err },
                                        .filepath = my.filepath,
                                        .token = term.word,
                                        .pos = .{ .row = line, .cols = cols },
                                        .mero_id = entry.id,
                                    });
                                    continue;
                                }
                            }
                        }
                    },
                }
            }
        }{
            .env = self.env,
            .aa = self.analysis_arena.allocator(),
            .mero_tree = &self.mero_tree,
            .amp_tree = &self.amp_tree,
            .alias_terms = alias_terms,
            .reference_index = &reference_index,
            .issue_mutes = issue_mutes,
            .issues = &self.issues,
        };
        try self.mero_tree.dfsAll(&cb);
    }

    fn createDefs(self: *Self, alias_allocator: std.mem.Allocator, aliases: *std.ArrayList(AliasDeclaration), issue_mutes: []IssueMutes) !void {
        var cb = struct {
            const My = @This();
            const Info = struct {
                const Kind = union(enum) {
                    folder: void,
                    file: []const u8, // filepath
                    text: void,
                };
                // Folder autodefs wait for the folder metadata file.
                const AutodefStage = struct {
                    parent_id: ?amp.Tree.Id = null,
                    mero_id: mero.Tree.Id,
                    filepath: []const u8,
                    name: []const u8,
                };

                kind: Kind,

                autodef_stage: ?AutodefStage = null,

                is_metadata_file: bool = false,
                file_autodef: ?amp.Tree.Id = null,
                amp_node: ?amp.Tree.Id = null,
                autodef_from_folder: bool = false,
                autodef_from_file: bool = false,
                autodef_from_acronym: bool = false,
                issue_mutes: IssueMutes = .{},
            };

            env: Env,
            issues: *std.ArrayList(Issue),
            mero_tree: *mero.Tree,
            amp_tree: *amp.Tree,
            arena: std.mem.Allocator,
            alias_allocator: std.mem.Allocator,
            aliases: *std.ArrayList(AliasDeclaration),
            issue_mutes: []IssueMutes,

            filepath: []const u8 = &.{},
            is_file_metadata: bool = false,
            next_opening_paragraph_row: ?usize = null,
            grove_id: ?usize = null,
            do_process_amp_md: bool = false,

            info_path: std.ArrayList(Info) = .empty,

            fn deinit(my: *My) void {
                my.info_path.deinit(my.env.a);
            }

            pub fn call(my: *My, entry: mero.Tree.Entry, before: bool) !bool {
                const n = entry.data;

                if (!before) {
                    my.is_file_metadata = false;
                    var info = my.info_path.pop().?;
                    try my.commitAutodef(&info);
                    return false;
                }

                // Only a pending folder definition moves to the opening paragraph.
                if (rubr.slc.lastPtr(my.info_path.items)) |last| {
                    if (last.kind == .folder and last.autodef_stage != null and
                        n.type == .file and amp.is_folder_metadata_fp(n.filepath))
                    {
                        const opening = rubr.slc.first(my.mero_tree.childIds(entry.id));
                        // Only an opening paragraph can replace the pending folder definition.
                        // Headings and bullets need the folder as their enclosing AMP path.
                        if (opening == null or !my.mero_tree.cptr(opening.?).type.isText(.Paragraph))
                            try my.commitAutodef(last);
                    }
                    var info: Info = last.*;
                    info.amp_node = null;
                    last.autodef_stage = null;
                    try my.info_path.append(my.env.a, info);
                } else {
                    try my.info_path.append(my.env.a, .{ .kind = .text });
                }
                const info: *Info = rubr.slc.lastPtrUnsafe(my.info_path.items);

                var meta = amp.Meta.init(my.env.a);
                defer meta.deinit();
                var push_to_parents: bool = false;
                switch (n.type) {
                    .folder => |folder| {
                        my.grove_id = folder.grove_id orelse my.grove_id;
                        info.kind = .folder;

                        if (info.autodef_from_folder) {
                            info.autodef_stage = .{
                                .parent_id = my.parentAmpNode(0),
                                .mero_id = entry.id,
                                .filepath = n.filepath,
                                .name = std.fs.path.basename(n.filepath),
                            };
                        }

                        my.filepath = n.filepath;

                        // Process `&.md` before other Files and Folders.
                        // The metadata in such a file will be copied to the Folder and must be present before any resolving occurs.
                        // Both making defs absolute or aggregation of AMPs require this.
                        for (my.mero_tree.childIds(entry.id)) |child_id| {
                            const child = my.mero_tree.ptr(child_id);
                            if (amp.is_folder_metadata_fp(child.filepath)) {
                                // Allow processing `&.md`
                                my.do_process_amp_md = true;
                                try my.mero_tree.dfs(child_id, my);
                                my.do_process_amp_md = false;
                            }
                        }

                        // Reacquire the folder info after the recursive metadata traversal.
                        const folder_info = rubr.slc.lastPtrUnsafe(my.info_path.items);
                        my.issue_mutes[entry.id] = folder_info.issue_mutes;
                        try my.commitAutodef(folder_info);
                    },
                    .file => {
                        const is_metadata_file = amp.is_folder_metadata_fp(n.filepath);
                        if (is_metadata_file and !my.do_process_amp_md)
                            // `&.md` is already processed directly from .folder
                            return false;

                        info.kind = .{ .file = n.filepath };
                        info.is_metadata_file = is_metadata_file;

                        defer my.filepath = n.filepath;

                        // Set is_file_metadata to true when we start processing the text
                        my.next_opening_paragraph_row = 0;
                        defer my.is_file_metadata = true;
                        my.is_file_metadata = false;

                        var create_amp_node: bool = false;

                        // &wikilink: Add filepaths
                        if (false) {
                            if (std.mem.endsWith(u8, n.filepath, ".md")) {
                                var wiki_ap = amp.Path{ .a = my.env.a };
                                try wiki_ap.parts.append(wiki_ap.a, amp.Path.Part{ .content = n.filepath });
                            }
                        }

                        if (true) {
                            if (amp.Date.findDate(n.filepath, .{ .strict_end = false, .allow_yyyy = false })) |date| {
                                meta.date = date;
                                std.log.debug("Found date {f}, setting into {f}", .{ date, meta });
                            }
                        }

                        // &meta: check n.filepath for amp info
                        // - when it starts with a lowercase, it is a task that is still todo
                        // - use folder path as amp path

                        if (meta.hasData())
                            create_amp_node = true;

                        if (!info.is_metadata_file) {
                            if (fileAutodefName(n.filepath, info.*)) |name| {
                                try my.addAutodef(info, .{
                                    .parent_id = my.parentAmpNode(0),
                                    .mero_id = entry.id,
                                    .filepath = n.filepath,
                                    .name = name,
                                });
                                info.file_autodef = info.amp_node;
                            }
                        }

                        if (info.amp_node == null and create_amp_node) {
                            const grove_id = my.grove_id orelse return error.ExpectedGroveId;
                            info.amp_node = try my.amp_tree.addUnnamed(my.parentAmpNode(0), grove_id, entry.id, n.filepath, null);
                            std.log.debug("addUnnamed() {?d}", .{info.amp_node});
                        }
                    },
                    .text => |text| {
                        // The Markdown parser emits one Paragraph node per source line.
                        const opening_paragraph = n.type.isText(.Paragraph) and
                            my.next_opening_paragraph_row == n.content_rows.begin;
                        my.next_opening_paragraph_row = if (opening_paragraph) n.content_rows.end + 1 else null;
                        const opening_line = my.is_file_metadata and n.content_rows.begin == 0;
                        if (my.is_file_metadata)
                            // Metadata in the first paragraph of a file is for that file
                            my.is_file_metadata = n.type.isText(.Paragraph);
                        defer my.is_file_metadata = false;
                        push_to_parents = my.is_file_metadata;

                        // Search n.line for a def AMP
                        var line: usize = n.content_rows.begin;
                        var cols: rubr.idx.Range = .{};

                        var create_amp_node: bool = false;
                        for (text.terms.slice) |term| {
                            const breaks = if (term.kind == .Newline or term.kind == .Code or term.kind == .Formula)
                                std.mem.count(u8, term.word, "\n")
                            else
                                0;
                            defer line += breaks;
                            cols.begin = cols.end;
                            cols.end += term.word.len;

                            if (term.kind == .Amp or term.kind == .Checkbox or term.kind == .Capital) {
                                const had_amp_node = create_amp_node;
                                create_amp_node = true;

                                var strange = rubr.strng.Strange{ .content = term.word };

                                // &meta Parse both amp.Path and amp.Meta
                                // Also check other terms: captials, checkbox, ...
                                if (amp.parse(&strange, &meta)) |maybe_ap_| {
                                    var maybe_ap = maybe_ap_;
                                    if (maybe_ap) |*ap| {
                                        defer ap.deinit();
                                        if (ap.is_config) {
                                            // &. contains configuration data
                                            std.log.info("Found configuration data {f} from '{s}'", .{ ap.*, n.filepath });
                                            my.setConfigurationData(ap.*) catch |err| {
                                                create_amp_node = had_amp_node;
                                                try my.issues.append(my.arena, .{
                                                    .kind = .{ .invalid_config = err },
                                                    .filepath = my.filepath,
                                                    .token = term.word,
                                                    .pos = .{ .row = line, .cols = cols },
                                                    .mero_id = entry.id,
                                                });
                                            };
                                        } else if (ap.is_definition) {
                                            if ((opening_line and line == 0) or (opening_paragraph and ap.is_absolute)) {
                                                if (info.file_autodef) |id| {
                                                    const grove_id = my.grove_id orelse return error.ExpectedGroveId;
                                                    try my.recordAlias(id, ap.*, grove_id, entry.id, term.word, .{ .row = line, .cols = cols });
                                                    info.amp_node = id;
                                                    continue;
                                                }
                                            }
                                            // Make the amp.Path absolute if necessary.
                                            if (!ap.is_absolute) {
                                                if (rubr.slc.getBackPtr(my.info_path.items, 1)) |parent_info|
                                                    try my.commitAutodef(parent_info);
                                                if (rubr.slc.getBackPtr(my.info_path.items, 2)) |parent_info|
                                                    try my.commitAutodef(parent_info);
                                                if (my.parentAmpNode(0)) |parent_id| {
                                                    var parent_ap = try my.amp_tree.ampPath(my.env.a, parent_id);
                                                    defer parent_ap.deinit();
                                                    try ap.prepend(parent_ap);
                                                    ap.is_definition = true;
                                                } else {
                                                    try my.issues.append(my.arena, .{
                                                        .kind = .missing_parent,
                                                        .filepath = my.filepath,
                                                        .token = term.word,
                                                        .pos = .{ .row = line, .cols = cols },
                                                        .mero_id = entry.id,
                                                    });
                                                    ap.is_absolute = true;
                                                }
                                            }

                                            // Create an amp.Node in the amp.Tree for this mero.Node
                                            const grove_id = my.grove_id orelse return error.ExpectedGroveId;
                                            const pos = filex.Pos{ .row = line, .cols = cols };
                                            const an = try my.amp_tree.addAbsolute(ap.*, grove_id, entry.id, my.filepath, pos);
                                            std.log.debug("addAbsolute() {f} {}", .{ ap.*, an });
                                            if (info.amp_node == null)
                                                // The first definition is added to info_path, see hereunder via setAmpNode()
                                                info.amp_node = an;
                                        }
                                    }
                                } else |err| {
                                    // The reference pass records parse failures once.
                                    if (err == error.OutOfMemory)
                                        return err;
                                    continue;
                                }
                            } else if (term.kind == .Newline) {
                                cols = .{};
                            }
                        }

                        if (push_to_parents and info.amp_node == null)
                            info.amp_node = info.file_autodef;

                        if (info.autodef_stage != null) {
                            std.log.debug("C", .{});
                            try my.commitAutodef(info);
                        } else if (info.amp_node == null and create_amp_node) {
                            const grove_id = my.grove_id orelse return error.ExpectedGroveId;
                            const pos = filex.Pos{ .row = n.content_rows.begin, .cols = n.content_cols };
                            info.amp_node = try my.amp_tree.addUnnamed(my.parentAmpNode(0), grove_id, entry.id, my.filepath, pos);
                        }
                    },
                }

                // Recursive folder traversal can reallocate info_path.
                const current = rubr.slc.lastPtrUnsafe(my.info_path.items);
                if (current.amp_node) |an| {
                    if (n.amp_node == null) n.amp_node = an;
                    if (push_to_parents and current.file_autodef == null)
                        try my.setParentAmpNodes(an, entry.id);
                    try my.amp_tree.updateMeta(an, meta);
                    if (my.parentAmpNode(1)) |parent_an|
                        _ = try my.amp_tree.addAncestralDependency(an, parent_an);
                }
                return true;
            }

            fn recordAlias(my: *My, id: amp.Tree.Id, parsed: amp.Path, grove_id: usize, mero_id: mero.Tree.Id, token: []const u8, pos: filex.Pos) !void {
                var path = try parsed.copy(my.alias_allocator);
                if (!path.is_absolute and path.parts.items.len > 1) {
                    if (try my.amp_tree.tree.parent(id)) |parent| {
                        var prefix = try my.amp_tree.ampPath(my.env.a, parent.id);
                        defer prefix.deinit();
                        try path.prepend(prefix);
                    }
                    path.is_absolute = true;
                }
                try my.aliases.append(my.alias_allocator, .{
                    .target = id,
                    .grove_id = grove_id,
                    .path = path,
                    .explicitly_absolute = parsed.is_absolute,
                    .issue = .{
                        .kind = .alias_collision,
                        .filepath = my.filepath,
                        .token = token,
                        .pos = pos,
                        .mero_id = mero_id,
                    },
                });
            }

            fn commitAutodef(my: *My, info: *Info) !void {
                const stage = info.autodef_stage orelse return;
                if (info.amp_node == null) try my.addAutodef(info, stage);
                info.autodef_stage = null;
            }

            fn addAutodef(my: *My, info: *Info, stage: Info.AutodefStage) !void {
                var ap: amp.Path = if (stage.parent_id) |parent_id|
                    try my.amp_tree.ampPath(my.env.a, parent_id)
                else
                    amp.Path.init(my.env.a);
                defer ap.deinit();
                try ap.parts.append(ap.a, .{ .content = stage.name });
                ap.is_definition = true;
                ap.is_absolute = true;

                const grove_id = my.grove_id orelse return error.ExpectedGroveId;
                const amp_node = try my.amp_tree.addAbsolute(ap, grove_id, stage.mero_id, stage.filepath, null);
                const n = my.mero_tree.ptr(stage.mero_id);
                if (n.amp_node == null)
                    n.amp_node = amp_node;
                info.amp_node = amp_node;
            }

            fn setParentAmpNodes(my: *My, amp_node: amp.Tree.Id, mero_id: mero.Tree.Id) !void {
                const file = rubr.slc.getBackPtr(my.info_path.items, 1) orelse return error.NoData;
                if (file.kind != .file)
                    return;

                if (file.amp_node) |file_id|
                    // There is a direct (File) parent: add a dependency on it before we overwrite this entry in my.path
                    _ = try my.amp_tree.addAncestralDependency(amp_node, file_id);
                // We use amp_node instead of the any pre-existing File amp.Node
                file.amp_node = amp_node;
                if (try my.mero_tree.parent(mero_id)) |parent|
                    parent.data.amp_node = amp_node;

                if (amp.is_folder_metadata_fp(file.kind.file)) {
                    const folder = rubr.slc.getBackPtr(my.info_path.items, 2) orelse return error.NoData;
                    if (folder.amp_node) |folder_id|
                        // There is a 2nd-order (Folder) parent: add a dependency on it before we overwrite this entry in my.path
                        _ = try my.amp_tree.addAncestralDependency(amp_node, folder_id);
                    // We use amp_node instead of the any pre-existing Folder amp.Node
                    folder.amp_node = amp_node;
                }
            }

            fn parentAmpNode(my: My, skip: usize) ?amp.Tree.Id {
                var count = skip;
                var rit = std.mem.reverseIterator(my.info_path.items);
                while (rit.next()) |info| {
                    if (info.amp_node) |amp_node|
                        if (count == 0) {
                            return amp_node;
                        } else {
                            count -= 1;
                        };
                }
                return null;
            }

            fn partIs(str: []const u8, ap: amp.Path, ix: usize) bool {
                if (ix >= ap.parts.items.len)
                    return false;
                return std.mem.eql(u8, ap.parts.items[ix].content, str);
            }

            fn setConfigurationData(my: *My, ap: amp.Path) error{ FoundConfigurationDataOutsideMetadataFile, UnknownConfigurationData }!void {
                // We will directly store the configuration data into the Folder Info
                var maybe_folder_info: ?*Info = null;
                var rit = std.mem.reverseIterator(my.info_path.items);
                while (rit.nextPtr()) |info| {
                    if (info.kind == .file and !info.is_metadata_file)
                        // We only consider configuration data from a metadata file
                        break;
                    if (info.kind == .folder) {
                        maybe_folder_info = info;
                        break;
                    }
                }

                const folder_info = maybe_folder_info orelse return error.FoundConfigurationDataOutsideMetadataFile;

                if (partIs("autodef", ap, 0)) {
                    if (partIs("from_folder", ap, 1)) {
                        folder_info.autodef_from_folder = true;
                    } else if (partIs("from_file", ap, 1)) {
                        folder_info.autodef_from_file = true;
                    } else if (partIs("from_acronym", ap, 1)) {
                        folder_info.autodef_from_acronym = true;
                    } else {
                        return error.UnknownConfigurationData;
                    }
                } else if (ap.parts.items.len == 3 and partIs("error", ap, 0) and partIs("mute", ap, 2)) {
                    if (partIs("ambiguous", ap, 1)) {
                        folder_info.issue_mutes.ambiguous = true;
                    } else if (partIs("unresolved", ap, 1)) {
                        folder_info.issue_mutes.unresolved = true;
                    } else if (partIs("other", ap, 1)) {
                        folder_info.issue_mutes.other = true;
                    } else {
                        return error.UnknownConfigurationData;
                    }
                } else {
                    return error.UnknownConfigurationData;
                }
            }

            fn fileAutodefName(filepath: []const u8, info: Info) ?[]const u8 {
                const basename = std.fs.path.basename(filepath);
                const stem = basename[0 .. basename.len - std.fs.path.extension(basename).len];
                if (info.autodef_from_acronym) {
                    if (trailingParenthesizedName(stem)) |name| return name;
                }
                if (!info.autodef_from_file) return null;

                return fileStemName(stem);
            }

            fn trailingParenthesizedName(stem: []const u8) ?[]const u8 {
                if (!std.mem.endsWith(u8, stem, ")")) return null;
                const start = std.mem.lastIndexOfScalar(u8, stem, '(') orelse return null;
                const name = stem[start + 1 .. stem.len - 1];
                if (name.len == 0 or std.mem.indexOfScalar(u8, name, ')') != null) return null;
                return name;
            }
        }{
            .env = self.env,
            .mero_tree = &self.mero_tree,
            .amp_tree = &self.amp_tree,
            .issues = &self.issues,
            .arena = self.analysis_arena.allocator(),
            .alias_allocator = alias_allocator,
            .aliases = aliases,
            .issue_mutes = issue_mutes,
        };
        defer cb.deinit();
        try self.mero_tree.dfsAll(&cb);
    }

    fn findFileId_(self: *const Self, name: []const u8, id: mero.Tree.Id) ?mero.Tree.Id {
        const n = self.mero_tree.cptr(id);
        switch (n.type) {
            .file => {
                if (std.mem.endsWith(u8, n.filepath, name))
                    return id;
            },
            .folder => {
                for (self.mero_tree.childIds(id)) |child_id| {
                    if (self.findFileId_(name, child_id)) |file|
                        return file;
                }
            },
            else => {},
        }
        return null;
    }
};

test "first child keeps its own metadata under a heading" {
    const a = std.testing.allocator;
    for ([_][]const u8{ "", "\n" }) |gap| {
        for ([_]bool{ false, true }) |reverse| {
            for ([_]bool{ false, true }) |explicit| {
                const first = if (explicit) "- [ ] First &=task &$3" else "- [ ] First";
                const second = "- [ ] Second";
                const content = try std.fmt.allocPrint(a, "&&:project\n\n# WIP Prepare &&release &=story &$2\n{s}{s}\n{s}\n", .{
                    gap, if (reverse) second else first, if (reverse) first else second,
                });
                defer a.free(content);

                var forest = Forest{ .env = .{ .a = a } };
                try forest.init();
                defer forest.deinit();
                const tree = &forest.mero_tree;
                const root = try tree.addChild(null);
                root.data.* = .{ .a = a, .type = .{ .folder = .{ .grove_id = 0 } }, .filepath = "project" };
                const file = try tree.addChild(root.id);
                file.data.* = .{ .a = a, .type = .{ .file = .{ .language = .Markdown } }, .filepath = "project/test.md", .content = content };
                var parser = try mero.Parser.init(a, file.id, tree);
                try parser.parse();
                var scope: rubr.profile.Scope = .{ .a = a, .io = std.testing.io };
                try scope.init(5);
                defer scope.deinit();
                try scope.start(.{ .ix = 0, .name = "fixture" });
                try forest.analyze(&scope);

                const nodes = &forest.amp_tree.tree;
                const project = tree.childIds(file.id)[0];
                const section = tree.childIds(file.id)[1];
                const release = nodes.cptr(tree.cptr(section).amp_node.?);
                try std.testing.expectEqual(.Wip, release.meta.?.status.?.kind);
                try std.testing.expectEqual(.Story, release.meta.?.wbs.?.kind);
                try std.testing.expectEqual(2, release.my_cost);
                const bullets = tree.childIds(section);
                try std.testing.expectEqual(2, bullets.len);
                for (bullets, 0..) |id, i| {
                    const child = nodes.cptr(tree.cptr(id).amp_node.?);
                    const meta = child.meta.?;
                    try std.testing.expectEqual(.Todo, meta.status.?.kind);
                    if (explicit and i == @intFromBool(reverse)) {
                        try std.testing.expectEqual(.Task, meta.wbs.?.kind);
                        try std.testing.expectEqual(3, child.my_cost);
                    } else {
                        try std.testing.expect(meta.wbs == null and meta.cost == null);
                        try std.testing.expectEqual(0, child.my_cost);
                    }
                }
                const extra: u32 = if (explicit) 3 else 0;
                try std.testing.expectEqual(extra, release.child_costs);
                try std.testing.expectEqual(2 + extra, nodes.cptr(tree.cptr(project).amp_node.?).child_costs);
            }
        }
    }
}
