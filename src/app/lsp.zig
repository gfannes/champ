const std = @import("std");
const builtin = @import("builtin");

const rubr = @import("../rubr.zig");
const lsp = rubr.lsp;
const strings = rubr.strings;
const fuzz = rubr.fuzz;

const cfg = @import("../cfg.zig");
const mero = @import("../mero.zig");
const amp = @import("../amp.zig");
const qry = @import("../qry.zig");
const Plan = @import("plan.zig");

pub const Error = error{
    ExpectedParams,
    ExpectedQuery,
    ExpectedTextDocument,
    ExpectedContext,
    ExpectedCommand,
    UnexpectedFilenameFormat,
    ExpectedPosition,
    CouldNotLoadConfig,
};

pub const Lsp = struct {
    const Self = @This();

    env: rubr.Env,
    cli_args: *const cfg.cli.Args,

    forest_pp: ForestPP = undefined,

    pub fn init(self: *Self) !void {
        self.forest_pp = .{ .env = self.env, .cli_args = self.cli_args };
        try self.forest_pp.init();
    }
    pub fn deinit(self: *Self) void {
        self.forest_pp.deinit();
    }

    pub fn call(self: *Self) !void {
        std.log.info("Lsp server started {}", .{(std.Io.Clock.now(.real, self.env.io))});

        var readbuf: [1024]u8 = undefined;
        var cin = std.Io.File.stdin().reader(self.env.io, &readbuf);

        var writebuf: [1024]u8 = undefined;
        var cout = std.Io.File.stdout().writer(self.env.io, &writebuf);

        var server = lsp.Server.init(&cin.interface, &cout.interface, self.env.log.writer(), self.env.a);
        defer server.deinit();

        try self.forest_pp.startThread();

        var count: usize = 0;
        var do_continue = true;
        while (do_continue) : (count += 1) {
            std.log.info("[Iteration](count:{})", .{count});

            const request = try server.receive();

            if (request.id == null) {
                if (request.is("exit")) {
                    do_continue = false;
                } else if (request.is("textDocument/didSave") or request.is("workspace/didChangeWatchedFiles")) {
                    self.forest_pp.requestReload();
                } else if (!request.is("initialized") and !request.is("textDocument/didOpen") and
                    !request.is("textDocument/didClose") and !request.is("textDocument/didChange"))
                {
                    std.log.warn("Unhandled notification '{s}'", .{request.method});
                }
                continue;
            }

            const dto = lsp.dto;
            if (request.is("initialize")) {
                const triggerCharacters = [_][]const u8{"&"};
                const result = dto.InitializeResult{
                    .capabilities = dto.ServerCapabilities{
                        .textDocumentSync = .{ .change = 0, .save = .{} },
                        .completionProvider = dto.ServerCapabilities.CompletionOptions{ .triggerCharacters = &triggerCharacters },
                        .documentSymbolProvider = true,
                        .workspaceSymbolProvider = true,
                        .definitionProvider = true,
                        .declarationProvider = true,
                        .implementationProvider = true,
                        .typeDefinitionProvider = true,
                        .referencesProvider = true,
                        .codeActionProvider = true,
                        .executeCommandProvider = .{ .commands = &.{ "reload", "extract" } },
                        .workspace = dto.ServerCapabilities.Workspace{
                            .workspaceFolders = dto.ServerCapabilities.Workspace.WorkspaceFolders{
                                .supported = true,
                            },
                        },
                    },
                    .serverInfo = dto.ServerInfo{
                        // &:zig:build:info Couple this with info from build.zig.zon
                        .name = "champ",
                        .version = "0.0.1",
                    },
                };
                try server.send(result);
            } else if (request.is("shutdown")) {
                try server.send(null);
            } else if (request.is("textDocument/codeAction")) {
                const commands = [_]rubr.lsp.dto.Command{.{ .title = "reload", .command = "reload" }};
                try server.send(&commands);
            } else if (request.is("workspace/executeCommand")) {
                const params = request.params orelse return error.ExpectedParams;
                const command = params.command orelse return error.ExpectedCommand;
                if (std.mem.eql(u8, command, "reload"))
                    self.forest_pp.requestReload();
                try server.send(null);
            } else {
                const snapshot = try self.forest_pp.acquire() orelse {
                    try server.send(null);
                    continue;
                };
                defer self.forest_pp.mutex.unlock(self.env.io);
                const forest = &snapshot.forest;
                const config = &snapshot.config;

                if (request.is("textDocument/definition")) {
                    // &cleanup common func between textDocument/definition and textDocument/references
                    // &cleanup by moving some func to Chores

                    const params = request.params orelse return error.ExpectedParams;
                    const textdoc = params.textDocument orelse return error.ExpectedTextDocument;
                    const position = params.position orelse return error.ExpectedPosition;

                    var aa = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa.deinit();
                    const aaa = aa.allocator();

                    var src_filename_buf: [std.fs.max_path_bytes]u8 = undefined;
                    const src_filename = try uriToPath_(textdoc.uri, &src_filename_buf, aaa, self.env.io);

                    // Find definition filename/range corresponding to this src_filename and position
                    var def_filename: ?[]const u8 = null;
                    var range = dto.Range{};
                    for (forest.amp_tree.tree.nodes.items) |entry| {
                        const node = entry.data;
                        if (node.name == null)
                            continue;
                        if (node.def_count == 0)
                            continue;

                        for (node.locations.items) |location| {
                            if (!std.mem.endsWith(u8, src_filename, location.path))
                                continue;

                            const pos = location.pos orelse continue;
                            if (pos.row == position.line and (pos.cols.begin <= position.character and position.character <= pos.cols.end)) {
                                if (rubr.slc.first(node.locations.items[0..node.def_count])) |def_loc| {
                                    def_filename = def_loc.path;
                                    const def_pos = def_loc.pos orelse continue;
                                    range.start = dto.Position{ .line = @intCast(def_pos.row), .character = @intCast(def_pos.cols.begin) };
                                    range.end = dto.Position{ .line = @intCast(def_pos.row), .character = @intCast(def_pos.cols.end) };
                                }
                            }
                        }
                    }

                    if (def_filename) |filename| {
                        std.log.info("Found definition in '{s}'", .{filename});
                        const uri = try pathToUri_(filename, aaa);
                        const location = dto.Location{ .uri = uri, .range = range };
                        try server.send(location);
                    } else {
                        try server.send(null);
                    }
                } else if (request.is("textDocument/declaration") or request.is("textDocument/implementation") or request.is("textDocument/typeDefinition")) {
                    // Declaration: Show each task in this file
                    const show_local_tasks = request.is("textDocument/declaration");

                    // Implementation: Show each task in all files
                    const show_all_tasks = request.is("textDocument/implementation");

                    // TypeDefinition: Show only the first task per segment in all files
                    const show_first_task = request.is("textDocument/typeDefinition");

                    const params = request.params orelse return error.ExpectedParams;
                    const textdoc = params.textDocument orelse return error.ExpectedTextDocument;

                    var aa = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa.deinit();
                    const aaa = aa.allocator();

                    var src_filename_buf: [std.fs.max_path_bytes]u8 = undefined;
                    const src_filename = try uriToPath_(textdoc.uri, &src_filename_buf, aaa, self.env.io);

                    var plan = Plan{
                        .env = self.env,
                        .config = config,
                        .forest = forest,
                    };
                    defer plan.deinit();

                    var loader = cfg.file.Loader{ .env = self.env, .cli_args = self.cli_args };

                    var fui_config_path = try rubr.fs.Path.home(self.env.envmap);
                    try fui_config_path.add(".config");
                    try fui_config_path.add("champ");
                    try fui_config_path.add("fui.zon");
                    if (loader.loadFromFile(fui_config_path.path(), .Fui)) |_| {
                        std.debug.print("Found new fui\n", .{});
                    } else |err| {
                        std.debug.print("Failed to load fui: {}", .{err});
                    }
                    const query_input = if (loader.fui != null and loader.fui.?.extra != null)
                        loader.fui.?.extra.?
                    else
                        &.{};

                    try plan.call(std.math.maxInt(i32), query_input, false);

                    var locations = std.ArrayList(dto.Location).empty;
                    for (plan.segments.items) |segment| {
                        const entries_count: usize = if (show_local_tasks)
                            if (std.mem.endsWith(u8, src_filename, segment.filepath)) segment.entries.len else 0
                        else if (show_all_tasks)
                            segment.entries.len
                        else if (show_first_task)
                            1
                        else
                            0;

                        for (segment.entries[0..entries_count]) |entry| {
                            const uri = try pathToUri_(entry.filepath, aaa);
                            const range = dto.Range{
                                .start = dto.Position{ .line = @intCast(entry.rows.begin), .character = @intCast(entry.cols.begin) },
                                .end = dto.Position{ .line = @intCast(entry.rows.end), .character = @intCast(entry.cols.end) },
                            };
                            const location = dto.Location{ .uri = uri, .range = range };
                            try locations.append(aaa, location);
                        }
                    }
                    try server.send(locations.items);
                } else if (request.is("textDocument/references")) {
                    const params = request.params orelse return error.ExpectedParams;
                    const textdoc = params.textDocument orelse return error.ExpectedTextDocument;
                    const position = params.position orelse return error.ExpectedPosition;

                    var aa = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa.deinit();
                    const aaa = aa.allocator();

                    var src_filename_buf: [std.fs.max_path_bytes]u8 = undefined;
                    const src_filename = try uriToPath_(textdoc.uri, &src_filename_buf, aaa, self.env.io);

                    // Find matching amp.Node
                    var maybe_node_id: ?usize = null;
                    for (forest.amp_tree.tree.nodes.items, 0..) |entry, id| {
                        const node = entry.data;

                        for (node.locations.items) |location| {
                            if (!std.mem.endsWith(u8, src_filename, location.path))
                                continue;

                            const pos = location.pos orelse continue;
                            if (pos.row == position.line and (pos.cols.begin <= position.character and position.character <= pos.cols.end)) {
                                maybe_node_id = id;
                                break;
                            }
                        }

                        if (maybe_node_id != null)
                            break;
                    }

                    // Emit all reference locations
                    if (maybe_node_id) |node_id| {
                        var locations: std.ArrayList(dto.Location) = .empty;
                        for (forest.amp_tree.tree.cptr(node_id).locations.items) |location| {
                            const uri = try pathToUri_(location.path, aaa);
                            const pos = location.pos orelse continue;
                            const range = dto.Range{
                                .start = dto.Position{ .line = @intCast(pos.row), .character = @intCast(pos.cols.begin) },
                                .end = dto.Position{ .line = @intCast(pos.row), .character = @intCast(pos.cols.end) },
                            };
                            const dto_location = dto.Location{ .uri = uri, .range = range };
                            try locations.append(aaa, dto_location);
                        }

                        try server.send(locations.items);
                    } else {
                        try server.send(null);
                    }
                } else if (request.is("textDocument/documentSymbol")) {
                    const params = request.params orelse return error.ExpectedParams;
                    const textdoc = params.textDocument orelse return error.ExpectedTextDocument;

                    var aa = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa.deinit();
                    const aaa = aa.allocator();

                    var filename_buf: [std.fs.max_path_bytes]u8 = undefined;
                    const filename = try uriToPath_(textdoc.uri, &filename_buf, aaa, self.env.io);

                    var document_symbols: std.ArrayList(dto.DocumentSymbol) = .empty;

                    for (forest.amp_tree.tree.nodes.items) |entry| {
                        const node = entry.data;

                        if (node.isDone())
                            continue;

                        for (node.locations.items) |location| {
                            if (!std.mem.endsWith(u8, filename, location.path))
                                continue;

                            const pos = location.pos orelse continue;
                            const range = dto.Range{
                                .start = dto.Position{ .line = @intCast(pos.row), .character = @intCast(pos.cols.begin) },
                                .end = dto.Position{ .line = @intCast(pos.row), .character = @intCast(pos.cols.end) },
                            };
                            try document_symbols.append(aaa, dto.DocumentSymbol{
                                .name = forest.mero_tree.cptr(location.mero_id).content,
                                .range = range,
                                .selectionRange = range,
                            });
                        }
                    }

                    try server.send(document_symbols.items);
                } else if (request.is("textDocument/completion")) {
                    const params = request.params orelse return error.ExpectedParams;
                    const context = params.context orelse return error.ExpectedContext;

                    var aa = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa.deinit();
                    const aaa = aa.allocator();

                    var completions: std.ArrayList(dto.CompletionItem) = .empty;

                    for (forest.amp_tree.tree.nodes.items) |entry| {
                        if (entry.child_ids.items.len > 0)
                            continue;

                        const node = entry.data;
                        const name = node.name orelse continue;

                        if (context.triggerCharacter) |_| {
                            try completions.append(aaa, dto.CompletionItem{
                                .label = name,
                                .kind = 14,
                            });
                        }
                    }

                    try server.send(completions.items);
                } else if (request.is("workspace/symbol")) {
                    const params = request.params orelse return error.ExpectedParams;
                    const query = params.query orelse return error.ExpectedQuery;

                    var aa_ = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa_.deinit();
                    const aa = aa_.allocator();

                    var parts = std.mem.tokenizeScalar(u8, query, ' ');
                    if (parts.next()) |first| {
                        if (std.mem.startsWith(u8, first, "#")) {
                            try server.send(try self.orderedSymbols(aa, forest, config, first[1..], parts));
                            continue;
                        }
                    }

                    var workspace_symbols = std.ArrayList(dto.WorkspaceSymbol).empty;

                    var q: qry.Query = .init(aa, try rubr.datex.Date.today(self.env.io));
                    defer q.deinit();

                    try q.setup(query);

                    var aa_loop_ = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa_loop_.deinit();
                    const aa_loop = aa_loop_.allocator();

                    var aps: std.ArrayList(amp.Path) = .empty;

                    for (forest.amp_tree.tree.nodes.items, 0..) |entry, id| {
                        const node = entry.data;
                        if (!node.isKind(.Definition))
                            // We only search in actual definitions
                            continue;

                        // _ = aa_loop_.reset(.retain_capacity);

                        aps.clearRetainingCapacity();
                        try aps.append(aa_loop, try forest.amp_tree.ampPath(aa_loop, id));
                        for (node.ancestors.items[0..node.direct_ancestor_count]) |ancestor| {
                            try aps.append(aa_loop, try forest.amp_tree.ampPath(aa_loop, ancestor));
                        }

                        try q.prepare(node.meta, config.default_worker, if (node.date_min) |date_min| date_min.date else null);
                        for (aps.items) |*ap|
                            try q.add(ap);

                        if (q.distance()) |distance| {
                            if (rubr.slc.first(node.locations.items)) |location| {
                                const pos = location.pos orelse continue;
                                const range = dto.Range{
                                    .start = dto.Position{ .line = @intCast(pos.row), .character = @intCast(pos.cols.begin) },
                                    .end = dto.Position{ .line = @intCast(pos.row), .character = @intCast(pos.cols.end) },
                                };
                                try workspace_symbols.append(aa, dto.WorkspaceSymbol{
                                    .name = forest.mero_tree.cptr(location.mero_id).content,
                                    .location = dto.Location{
                                        .uri = try std.mem.concat(aa, u8, &[_][]const u8{ "file://", "/", location.path }),
                                        .range = range,
                                    },
                                    .score = @floatCast(distance),
                                });
                            }
                        }
                    }

                    const ByScore = struct {
                        fn call(_: void, x: dto.WorkspaceSymbol, y: dto.WorkspaceSymbol) bool {
                            const xx = x.score orelse unreachable;
                            const yy = y.score orelse unreachable;
                            return xx < yy;
                        }
                    };
                    std.sort.block(dto.WorkspaceSymbol, workspace_symbols.items, {}, ByScore.call);

                    const size = @min(workspace_symbols.items.len, config.lsp.max_array_size);

                    try server.send(workspace_symbols.items[0..size]);
                } else {
                    std.log.warn("Unhandled request '{s}'", .{request.method});
                }
            }
        }
    }

    fn orderedSymbols(
        self: *const Self,
        a: std.mem.Allocator,
        forest: *const mero.Forest,
        config: *const cfg.file.Config,
        minimum_text: []const u8,
        query_parts: std.mem.TokenIterator(u8, .scalar),
    ) ![]const lsp.dto.WorkspaceSymbol {
        const minimum = if (minimum_text.len == 0)
            std.math.minInt(i32)
        else
            std.fmt.parseInt(i32, minimum_text, 10) catch return &.{};

        var q: qry.Query = .init(a, null);
        defer q.deinit();
        var parts = query_parts;
        const has_filters = parts.peek() != null;
        while (parts.next()) |part|
            try q.setup(part);

        var scratch = std.heap.ArenaAllocator.init(self.env.a);
        defer scratch.deinit();

        var matches: std.ArrayList(mero.Forest.DirectOrder) = .empty;
        for (forest.direct_orders.items) |order| {
            if (order.value < minimum)
                continue;
            const source = forest.mero_tree.cptr(order.mero_id);
            const id = source.amp_node orelse continue;
            const node = forest.amp_tree.tree.cptr(id);
            if (has_filters) {
                _ = scratch.reset(.retain_capacity);
                const temporary = scratch.allocator();
                try q.prepare(node.meta, config.default_worker, if (node.date_min) |date| date.date else null);
                const path = try forest.amp_tree.ampPath(temporary, id);
                try q.add(&path);
                for (node.ancestors.items[0..node.direct_ancestor_count]) |ancestor| {
                    const ancestor_path = try temporary.create(amp.Path);
                    ancestor_path.* = try forest.amp_tree.ampPath(temporary, ancestor);
                    try q.add(ancestor_path);
                }
                if (q.distance() == null)
                    continue;
            }
            try matches.append(a, order);
        }
        std.sort.block(mero.Forest.DirectOrder, matches.items, forest, mero.Forest.directOrderLessThan);

        const count = @min(matches.items.len, config.lsp.max_array_size);
        const symbols = try a.alloc(lsp.dto.WorkspaceSymbol, count);
        for (matches.items[0..count], symbols) |order, *symbol| {
            const source = forest.mero_tree.cptr(order.mero_id);
            const first_line = source.content[0 .. std.mem.findScalar(u8, source.content, '\n') orelse source.content.len];
            const uri_path: std.Uri.Component = .{ .raw = order.filepath };
            const uri = try std.fmt.allocPrint(a, "file://{f}", .{std.fmt.alt(uri_path, .formatPath)});
            const position: lsp.dto.Position = .{ .line = @intCast(order.row), .character = 0 };
            symbol.* = .{
                .name = try std.fmt.allocPrint(a, "{s} {s}", .{ order.tag, first_line }),
                .location = .{ .uri = uri, .range = .{ .start = position, .end = position } },
            };
        }
        return symbols;
    }

    // Converts a URI with format 'file:///home/geertf/a%20b.md' into '/home/geertf/a b.md'
    fn uriToPath_(uri: []const u8, buf: *[std.fs.max_path_bytes]u8, a: std.mem.Allocator, io: std.Io) ![]const u8 {
        const prefix = "file://";

        if (!std.mem.startsWith(u8, uri, prefix))
            return error.UnexpectedFilenameFormat;

        const size = std.mem.replacementSize(u8, uri[prefix.len..], "%20", " ");

        const b = try a.alloc(u8, size);
        defer a.free(b);

        _ = std.mem.replace(u8, uri[prefix.len..], "%20", " ", b);

        const len = try std.Io.Dir.realPathFileAbsolute(io, b, buf);
        return buf[0..len];
    }
    fn pathToUri_(filepath: []const u8, a: std.mem.Allocator) ![]const u8 {
        const prefix = "file://";
        return try std.mem.concat(a, u8, &[_][]const u8{ prefix, filepath });
    }
};

const ForestPP = struct {
    const Self = @This();
    const Snapshot = struct {
        forest: mero.Forest,
        config: cfg.file.Config,
    };

    env: rubr.Env,
    cli_args: *const cfg.cli.Args,
    config_path: rubr.fs.Path = undefined,
    config_loader: cfg.file.Loader = undefined,

    mutex: std.Io.Mutex = .init,
    changed: std.Io.Condition = .init,
    thread: ?std.Thread = null,
    quit: bool = false,
    requested: u64 = 1,
    completed: u64 = 0,
    current: ?*Snapshot = null,

    fn init(self: *Self) !void {
        self.config_path = try self.cli_args.configPath();
        self.config_loader = .{ .env = self.env, .cli_args = self.cli_args };
    }

    fn deinit(self: *Self) void {
        const io = self.env.io;
        if (self.thread) |thread| {
            self.mutex.lockUncancelable(io);
            self.quit = true;
            self.changed.broadcast(io);
            self.mutex.unlock(io);
            thread.join();
        }
        if (self.current) |snapshot|
            self.destroySnapshot(snapshot);
    }

    fn startThread(self: *Self) !void {
        self.thread = try std.Thread.spawn(.{}, run, .{self});
    }

    fn requestReload(self: *Self) void {
        const io = self.env.io;
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.requested += 1;
        self.changed.broadcast(io);
    }

    // A non-null result holds the mutex until the request finishes using the snapshot.
    fn acquire(self: *Self) !?*const Snapshot {
        const io = self.env.io;
        try self.mutex.lock(io);
        errdefer self.mutex.unlock(io);

        const requested = self.requested;
        while (self.completed < requested)
            try self.changed.wait(io, &self.mutex);
        if (self.current) |snapshot|
            return snapshot;

        self.mutex.unlock(io);
        return null;
    }

    fn destroySnapshot(self: *Self, snapshot: *Snapshot) void {
        snapshot.forest.deinit();
        self.env.a.destroy(snapshot);
    }

    fn reload(self: *Self, force: bool) !?*Snapshot {
        const config_changed = try self.config_loader.loadFromFile(self.config_path.path(), .Config);
        if (!force and !config_changed)
            return null;

        const config = self.config_loader.config orelse return error.CouldNotLoadConfig;
        const snapshot = try self.env.a.create(Snapshot);
        errdefer self.env.a.destroy(snapshot);
        snapshot.* = .{ .forest = .{ .env = self.env }, .config = config };
        try snapshot.forest.init();
        errdefer snapshot.forest.deinit();
        try snapshot.forest.load(&snapshot.config);
        return snapshot;
    }

    fn run(self: *Self) void {
        const io = self.env.io;
        const poll_interval: std.Io.Duration = .fromSeconds(1);
        const refresh_interval: std.Io.Duration = .fromSeconds(5 * 60);
        var next_check = std.Io.Clock.awake.now(io);
        var next_refresh = next_check;
        var last_error: ?anyerror = null;

        while (true) {
            self.mutex.lockUncancelable(io);
            while (!self.quit and self.completed == self.requested and
                std.Io.Clock.awake.now(io).nanoseconds < next_check.nanoseconds)
            {
                self.changed.waitTimeout(io, &self.mutex, .{ .deadline = next_check.withClock(.awake) }) catch {};
            }
            if (self.quit) {
                self.mutex.unlock(io);
                return;
            }
            const generation = self.requested;
            const requested = generation != self.completed;
            self.mutex.unlock(io);

            const now = std.Io.Clock.awake.now(io);
            next_check = now.addDuration(poll_interval);
            const periodic = now.nanoseconds >= next_refresh.nanoseconds;
            const candidate = self.reload(requested or periodic or last_error != null);
            var retired: ?*Snapshot = null;

            self.mutex.lockUncancelable(io);
            if (candidate) |snapshot| {
                last_error = null;
                if (snapshot) |fresh| {
                    retired = self.current;
                    self.current = fresh;
                    next_refresh = std.Io.Clock.awake.now(io).addDuration(refresh_interval);
                }
            } else |err| {
                if (last_error == null or last_error.? != @as(anyerror, err))
                    std.log.err("Could not reload LSP forest: {}", .{err});
                last_error = err;
            }
            // A save received during this build still needs a subsequent build.
            self.completed = generation;
            self.changed.broadcast(io);
            self.mutex.unlock(io);

            if (retired) |snapshot|
                self.destroySnapshot(snapshot);
        }
    }
};
