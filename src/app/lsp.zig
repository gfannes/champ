const std = @import("std");
const builtin = @import("builtin");

const rubr = @import("../rubr.zig");
const lsp = rubr.lsp;

const cfg = @import("../cfg.zig");
const mero = @import("../mero.zig");
const amp = @import("../amp.zig");
const filex = @import("../filex.zig");
const qry = @import("../qry.zig");
const Plan = @import("plan.zig");
const Diagnostics = @import("diagnostics.zig").Batch;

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
    reports: std.StringHashMapUnmanaged([]const u8) = .empty,

    pub fn init(self: *Self) !void {
        self.forest_pp = .{ .env = self.env, .cli_args = self.cli_args };
        try self.forest_pp.init();
    }
    pub fn deinit(self: *Self) void {
        self.forest_pp.deinit();
        var reports = self.reports.iterator();
        while (reports.next()) |report| {
            std.Io.Dir.deleteFileAbsolute(self.env.io, report.value_ptr.*) catch {};
            self.env.a.free(report.value_ptr.*);
            self.env.a.free(report.key_ptr.*);
        }
        self.reports.deinit(self.env.a);
    }

    pub fn call(self: *Self) !void {
        std.log.info("Lsp server started {}", .{(std.Io.Clock.now(.real, self.env.io))});

        var readbuf: [1024]u8 = undefined;
        var cin = std.Io.File.stdin().reader(self.env.io, &readbuf);

        var writebuf: [1024]u8 = undefined;
        var cout = std.Io.File.stdout().writer(self.env.io, &writebuf);

        var connection: Connection = .{
            .server = lsp.Server.init(&cin.interface, &cout.interface, self.env.log.writer(), self.env.a),
            .io = self.env.io,
        };
        defer connection.server.deinit();

        try self.forest_pp.startThread(&connection);
        defer self.forest_pp.stopThread();

        var count: usize = 0;
        var do_continue = true;
        while (do_continue) : (count += 1) {
            std.log.info("[Iteration](count:{})", .{count});

            const request = try connection.server.receive();

            if (request.id == null) {
                if (request.is("exit")) {
                    do_continue = false;
                } else if (request.is("textDocument/didSave")) {
                    if (request.params) |params| {
                        if (params.textDocument) |document| {
                            var buffer: [std.fs.max_path_bytes]u8 = undefined;
                            const path = uriToPath_(document.uri, &buffer, self.env.a, self.env.io) catch null;
                            self.forest_pp.requestReload(path);
                        }
                    }
                } else if (request.is("workspace/didChangeWatchedFiles")) {
                    self.forest_pp.requestReload(null);
                } else if (request.is("initialized")) {
                    connection.enableDiagnostics(true);
                    self.forest_pp.enableDiagnostics();
                } else if (!request.is("textDocument/didOpen") and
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
                try connection.send(result);
            } else if (request.is("shutdown")) {
                connection.enableDiagnostics(false);
                try connection.send(null);
            } else if (request.is("textDocument/codeAction")) {
                const commands = [_]rubr.lsp.dto.Command{.{ .title = "reload", .command = "reload" }};
                try connection.send(&commands);
            } else if (request.is("workspace/executeCommand")) {
                const params = request.params orelse return error.ExpectedParams;
                const command = params.command orelse return error.ExpectedCommand;
                if (std.mem.eql(u8, command, "reload"))
                    self.forest_pp.requestReload(null);
                try connection.send(null);
            } else {
                const snapshot = self.forest_pp.acquire() orelse {
                    try connection.send(null);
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
                    var definition: ?amp.Node.Location = null;
                    for (forest.amp_tree.tree.nodes.items, 0..) |entry, id| {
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
                                const target = forest.amp_tree.tree.cptr(forest.amp_tree.canonicalId(id));
                                if (rubr.slc.first(target.locations.items[0..target.def_count])) |def_loc|
                                    definition = def_loc;
                            }
                        }
                    }

                    if (definition) |location| {
                        std.log.info("Found definition in '{s}'", .{location.path});
                        if (folderMetadataId(forest, location.mero_id)) |id| {
                            const metadata = forest.mero_tree.cptr(id);
                            try connection.send(try Diagnostics.location(aaa, forest, metadata.filepath, id, .{}));
                        } else {
                            const uri = try pathToUri_(location.path, aaa);
                            const pos = location.pos orelse filex.Pos{};
                            const range = dto.Range{
                                .start = .{ .line = @intCast(pos.row), .character = @intCast(pos.cols.begin) },
                                .end = .{ .line = @intCast(pos.row), .character = @intCast(pos.cols.end) },
                            };
                            try connection.send(dto.Location{ .uri = uri, .range = range });
                        }
                    } else {
                        try connection.send(null);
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
                        .forest = forest,
                        .default_worker = config.default_worker,
                    };
                    defer plan.deinit();

                    var loader_env = self.env;
                    loader_env.aa = aaa;
                    var loader = cfg.file.Loader{ .env = loader_env, .cli_args = self.cli_args };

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

                    plan.call(std.math.maxInt(i32), query_input) catch |err| switch (err) {
                        error.InvalidQuery => {
                            std.log.warn("Invalid plan query", .{});
                            try connection.send(@as([]const dto.Location, &.{}));
                            continue;
                        },
                        else => return err,
                    };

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
                    try connection.send(locations.items);
                } else if (request.is("textDocument/references")) {
                    const params = request.params orelse return error.ExpectedParams;
                    const textdoc = params.textDocument orelse return error.ExpectedTextDocument;
                    const position = params.position orelse return error.ExpectedPosition;

                    var aa = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa.deinit();
                    const aaa = aa.allocator();

                    var src_filename_buf: [std.fs.max_path_bytes]u8 = undefined;
                    const src_filename = try uriToPath_(textdoc.uri, &src_filename_buf, aaa, self.env.io);

                    const include_declaration = if (params.context) |context| context.includeDeclaration orelse true else true;
                    const references = try findReferences(aaa, forest, src_filename, position, include_declaration);
                    if (references) |items| {
                        std.sort.block(RankedReference, items, {}, RankedReference.lessThan);
                        const locations = try aaa.alloc(dto.Location, items.len);
                        var folders: std.ArrayList(FolderReference) = .empty;
                        for (items, 0..) |item, index| {
                            locations[index] = item.target;
                            if (item.folder) |folder|
                                try folders.append(aaa, .{ .index = index, .location = folder });
                        }
                        try self.fillFolderReferences(aaa, locations, folders.items);
                        try connection.send(locations);
                    } else {
                        try connection.send(null);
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

                    try connection.send(document_symbols.items);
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

                    try connection.send(completions.items);
                } else if (request.is("workspace/symbol")) {
                    const params = request.params orelse return error.ExpectedParams;
                    const query = params.query orelse return error.ExpectedQuery;

                    var aa_ = std.heap.ArenaAllocator.init(self.env.a);
                    defer aa_.deinit();
                    const aa = aa_.allocator();

                    var q: qry.Query = .init(aa, try rubr.datex.Date.today(self.env.io), config.default_worker);
                    defer q.deinit();
                    q.setupText(query) catch |err| switch (err) {
                        error.InvalidQuery => {
                            std.log.warn("Invalid workspace symbol query", .{});
                            try connection.send(@as([]const dto.WorkspaceSymbol, &.{}));
                            continue;
                        },
                        else => return err,
                    };

                    var matches = try q.collect(&forest.amp_tree, std.math.maxInt(i32));
                    defer matches.deinit(aa);
                    var symbols: std.ArrayList(dto.WorkspaceSymbol) = .empty;
                    for (matches.items) |match| {
                        if (symbols.items.len == config.lsp.max_array_size)
                            break;
                        const node = forest.amp_tree.tree.cptr(match.id);
                        const location = node.locations.items[0];
                        const source = forest.mero_tree.cptr(location.mero_id);
                        if (source.type == .folder) {
                            const target = self.folderTarget(aa, forest, node, location) catch |err| {
                                std.log.warn("Could not create jump target for '{s}': {}", .{ location.path, err });
                                continue;
                            };
                            try symbols.append(aa, .{
                                .name = std.fs.path.basename(location.path),
                                .location = target,
                                .score = @floatCast(match.score),
                            });
                            continue;
                        }

                        const content = if (source.type == .file)
                            source.content[0 .. std.mem.indexOfScalar(u8, source.content, '\n') orelse source.content.len]
                        else
                            source.content;
                        const title = std.mem.trim(u8, content, &std.ascii.whitespace);
                        try symbols.append(aa, .{
                            .name = if (title.len == 0) std.fs.path.basename(location.path) else title,
                            .location = try Diagnostics.location(aa, forest, location.path, location.mero_id, location.pos orelse .{
                                .row = source.content_rows.begin,
                                .cols = source.content_cols,
                            }),
                            .score = @floatCast(match.score),
                        });
                    }
                    try connection.send(symbols.items);
                } else {
                    std.log.warn("Unhandled request '{s}'", .{request.method});
                }
            }
        }
    }

    fn folderTarget(
        self: *Self,
        a: std.mem.Allocator,
        forest: *const mero.Forest,
        node: *const amp.Node,
        folder: amp.Node.Location,
    ) !lsp.dto.Location {
        if (folderMetadataId(forest, folder.mero_id)) |id| {
            const metadata = forest.mero_tree.cptr(id);
            return Diagnostics.location(a, forest, metadata.filepath, id, .{});
        }
        for (node.locations.items[1..]) |loc| {
            const source = forest.mero_tree.cptr(loc.mero_id);
            if (source.type != .folder)
                return Diagnostics.location(a, forest, loc.path, loc.mero_id, loc.pos orelse .{
                    .row = source.content_rows.begin,
                    .cols = source.content_cols,
                });
        }

        const folder_uri: std.Uri.Component = .{ .raw = folder.path };
        const markdown = try std.fmt.allocPrint(
            a,
            "# Folder match\n\n{s}\n\n[Folder](<file://{f}>)\n\nThis folder has no indexed folder metadata file or linked source location.\n",
            .{ folder.path, std.fmt.alt(folder_uri, .formatPath) },
        );
        const report = try self.markdownReport(markdown);
        return Diagnostics.location(a, forest, report, null, .{});
    }

    fn folderMetadataId(forest: *const mero.Forest, id: mero.Tree.Id) ?mero.Tree.Id {
        if (forest.mero_tree.cptr(id).type != .folder)
            return null;
        for (forest.mero_tree.childIds(id)) |child_id| {
            const child = forest.mero_tree.cptr(child_id);
            if (child.type == .file and amp.is_folder_metadata_fp(child.filepath))
                return child_id;
        }
        return null;
    }

    fn markdownReport(self: *Self, markdown: []const u8) ![]const u8 {
        if (self.reports.get(markdown)) |path|
            return path;

        const a = self.env.a;
        const key = try a.dupe(u8, markdown);
        errdefer a.free(key);
        const io = self.env.io;
        var nonce: u64 = undefined;
        io.random(std.mem.asBytes(&nonce));
        const path = try std.fmt.allocPrint(a, "/tmp/champ-{}-{x}.md", .{ std.c.getpid(), nonce });
        errdefer a.free(path);

        const file = try std.Io.Dir.createFileAbsolute(io, path, .{
            .exclusive = true,
            .permissions = .fromMode(0o600),
        });
        errdefer std.Io.Dir.deleteFileAbsolute(io, path) catch {};
        defer file.close(io);
        var buf: [1024]u8 = undefined;
        var writer = file.writer(io, &buf);
        try writer.interface.writeAll(markdown);
        try writer.interface.flush();
        try self.reports.put(a, key, path);
        return path;
    }

    const RankedReference = struct {
        target: lsp.dto.Location = .{ .uri = "", .range = .{} },
        folder: ?amp.Node.Location = null,
        is_reference: bool,
        rank: qry.Query.Rank,

        fn lessThan(_: void, a: RankedReference, b: RankedReference) bool {
            if (a.is_reference != b.is_reference)
                return !a.is_reference;
            return a.rank.compare(b.rank) == .lt;
        }
    };

    const FolderReference = struct {
        index: usize,
        location: amp.Node.Location,
    };

    fn fillFolderReferences(self: *Self, a: std.mem.Allocator, locations: []lsp.dto.Location, folders: []const FolderReference) !void {
        if (folders.len == 0)
            return;

        var markdown: std.Io.Writer.Allocating = .init(a);
        const writer = &markdown.writer;
        try writer.writeAll("# Folder locations\n\n");
        for (folders) |folder| {
            const label = switch (folder.location.kind) {
                .Definition => "Definition",
                .Implicit => "Implicit definition",
                .Reference => "Reference",
            };
            const path: std.Uri.Component = .{ .raw = folder.location.path };
            try writer.print("## {s}\n\n<file://{f}>\n\n", .{ label, std.fmt.alt(path, .formatPath) });
        }

        const report: std.Uri.Component = .{ .raw = try self.markdownReport(markdown.written()) };
        const uri = try std.fmt.allocPrint(a, "file://{f}", .{std.fmt.alt(report, .formatPath)});
        for (folders, 0..) |folder, index| {
            const start: lsp.dto.Position = .{ .line = @intCast(2 + index * 4) };
            locations[folder.index] = .{ .uri = uri, .range = .{ .start = start, .end = start } };
        }
    }

    fn findReferences(
        a: std.mem.Allocator,
        forest: *const mero.Forest,
        filename: []const u8,
        position: lsp.dto.Position,
        include_declaration: bool,
    ) !?[]RankedReference {
        var locations: std.ArrayList(RankedReference) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (forest.issues.items) |issue| {
            if (issue.kind != .ambiguous or issue.pos.row != position.line or
                !std.mem.endsWith(u8, filename, issue.filepath))
                continue;
            const range = try Diagnostics.sourceRange(forest, issue.mero_id, issue.pos);
            if (!containsPosition(range, position))
                continue;

            const resolution = issue.kind.ambiguous;
            try appendReferences(a, forest, resolution.id, include_declaration, &seen, &locations);
            for (resolution.alternatives) |id|
                try appendReferences(a, forest, id, include_declaration, &seen, &locations);
            return locations.items;
        }

        // A reference token can sit inside the broader definition range of its enclosing node.
        var best: ?struct { id: amp.Tree.Id, reference: bool, width: u32 } = null;
        for (forest.amp_tree.tree.nodes.items, 0..) |entry, id| {
            for (entry.data.locations.items) |location| {
                const pos = location.pos orelse continue;
                if (pos.row != position.line or !std.mem.endsWith(u8, filename, location.path))
                    continue;
                const range = try Diagnostics.sourceRange(forest, location.mero_id, pos);
                if (!containsPosition(range, position))
                    continue;
                const reference = location.kind == .Reference;
                const width = range.end.character - range.start.character;
                if (best) |current| {
                    if (reference == current.reference) {
                        if (width >= current.width)
                            continue;
                    } else if (!reference) continue;
                }
                best = .{ .id = id, .reference = reference, .width = width };
            }
        }

        const indexed_node = if (best) |node| node.id else null;
        const on_path = if (best) |node| node.reference or forest.amp_tree.tree.cptr(node.id).name != null else false;
        const file_node = if (position.line == 0 and position.character == 0 and !on_path)
            try fileDefinitionAtStart(a, forest, filename)
        else
            null;
        const node_id = file_node orelse indexed_node orelse return null;
        try appendReferences(a, forest, forest.amp_tree.canonicalId(node_id), include_declaration, &seen, &locations);
        return locations.items;
    }

    fn fileDefinitionAtStart(a: std.mem.Allocator, forest: *const mero.Forest, filename: []const u8) !?amp.Tree.Id {
        const id = forest.findFileId(filename) orelse return null;
        const source = forest.mero_tree.cptr(id);
        const node_id = source.amp_node orelse return null;
        if (forest.amp_tree.tree.cptr(node_id).name == null)
            return null;

        // Some paths, such as configuration directives, have no indexed location.
        if (rubr.slc.first(source.type.file.terms.items)) |term| {
            if (term.word.ptr == source.content.ptr and (term.kind == .Amp or term.kind == .Wikilink)) {
                var input: rubr.strng.Strange = .{ .content = term.word };
                var meta = amp.Meta.init(a);
                defer meta.deinit();
                const parsed = amp.parse(&input, &meta) catch |err| switch (err) {
                    error.OutOfMemory => return err,
                    else => null,
                };
                if (parsed) |value| {
                    var path = value;
                    path.deinit();
                    return null;
                }
            }
        }
        return node_id;
    }

    fn containsPosition(range: lsp.dto.Range, position: lsp.dto.Position) bool {
        if (range.start.character == range.end.character)
            return position.character == range.start.character;
        return range.start.character <= position.character and
            position.character < range.end.character;
    }

    fn appendReferences(
        a: std.mem.Allocator,
        forest: *const mero.Forest,
        id: amp.Tree.Id,
        include_declaration: bool,
        seen: *std.StringHashMapUnmanaged(void),
        locations: *std.ArrayList(RankedReference),
    ) !void {
        for (forest.amp_tree.tree.cptr(id).locations.items) |location| {
            if (!include_declaration and location.kind != .Reference)
                continue;
            const metadata_id = folderMetadataId(forest, location.mero_id);
            const source_id = metadata_id orelse location.mero_id;
            const source = forest.mero_tree.cptr(source_id);
            if (source.type == .folder) {
                const key = try std.fmt.allocPrint(a, "{s}\x00{s}", .{ location.path, @tagName(location.kind) });
                if ((try seen.getOrPut(a, key)).found_existing)
                    continue;
                try locations.append(a, .{
                    .folder = location,
                    .is_reference = location.kind == .Reference,
                    .rank = try referenceRank(forest, id, location),
                });
                continue;
            }
            const path = if (metadata_id != null) source.filepath else location.path;
            const pos = if (metadata_id != null) filex.Pos{} else location.pos orelse blk: {
                if (source.type != .file)
                    continue;
                break :blk filex.Pos{};
            };
            const key = try std.fmt.allocPrint(a, "{s}\x00{}:{}:{}", .{
                path, pos.row, pos.cols.begin, pos.cols.end,
            });
            if ((try seen.getOrPut(a, key)).found_existing)
                continue;
            try locations.append(a, .{
                .target = try Diagnostics.location(a, forest, path, source_id, pos),
                .is_reference = location.kind == .Reference,
                .rank = try referenceRank(forest, id, location),
            });
        }
    }

    fn referenceRank(forest: *const mero.Forest, id: amp.Tree.Id, location: amp.Node.Location) !qry.Query.Rank {
        const tree = &forest.amp_tree;
        if (location.kind != .Reference)
            return .forNode(tree, tree.tree.cptr(id).*);

        var source_id: ?mero.Tree.Id = location.mero_id;
        while (source_id) |current| {
            const source = forest.mero_tree.cptr(current);
            if (source.amp_node) |node_id|
                return .forNode(tree, tree.tree.cptr(tree.canonicalId(node_id)).*);
            source_id = if (try forest.mero_tree.parent(current)) |parent| parent.id else null;
        }
        return .{};
    }

    // Converts a URI with format 'file:///home/geertf/a%20b.md' into '/home/geertf/a b.md'
    fn uriToPath_(uri: []const u8, buf: *[std.fs.max_path_bytes]u8, a: std.mem.Allocator, io: std.Io) ![]const u8 {
        const prefix = "file://";

        if (!std.mem.startsWith(u8, uri, prefix))
            return error.UnexpectedFilenameFormat;

        const encoded = uri[prefix.len..];
        const decoded = try a.alloc(u8, encoded.len);
        defer a.free(decoded);

        const path = std.Uri.percentDecodeBackwards(decoded, encoded);
        const len = try std.Io.Dir.realPathFileAbsolute(io, path, buf);
        return buf[0..len];
    }
    fn pathToUri_(filepath: []const u8, a: std.mem.Allocator) ![]const u8 {
        const prefix = "file://";
        return try std.mem.concat(a, u8, &[_][]const u8{ prefix, filepath });
    }
};

// Responses and diagnostic notifications can be sent from different threads.
const Connection = struct {
    io: std.Io,
    server: lsp.Server,
    output_mutex: std.Io.Mutex = .init,
    diagnostics_enabled: bool = false,

    fn send(self: *Connection, result: anytype) !void {
        self.output_mutex.lockUncancelable(self.io);
        defer self.output_mutex.unlock(self.io);
        try self.server.send(result);
    }

    fn enableDiagnostics(self: *Connection, enabled: bool) void {
        self.output_mutex.lockUncancelable(self.io);
        defer self.output_mutex.unlock(self.io);
        self.diagnostics_enabled = enabled;
    }

    fn publish(self: *Connection, uri: []const u8, diagnostics: []const Diagnostics.Diagnostic) !void {
        var payload: std.Io.Writer.Allocating = .init(self.server.a);
        defer payload.deinit();
        try std.json.Stringify.value(.{
            .jsonrpc = "2.0",
            .method = "textDocument/publishDiagnostics",
            .params = .{ .uri = uri, .diagnostics = diagnostics },
        }, .{}, &payload.writer);

        self.output_mutex.lockUncancelable(self.io);
        defer self.output_mutex.unlock(self.io);
        if (!self.diagnostics_enabled)
            return;
        try self.server.out.print("Content-Length: {}\r\n\r\n{s}", .{ payload.written().len, payload.written() });
        try self.server.out.flush();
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
    diagnostics_enabled: bool = false,
    diagnostics_pending: bool = false,
    requested: u64 = 1,
    completed: u64 = 0,
    pending_file: ?[]const u8 = null,
    pending_full_reload: bool = false,
    current: ?*Snapshot = null,

    fn init(self: *Self) !void {
        self.config_path = try self.cli_args.configPath();
        self.config_loader = .{ .env = self.env, .cli_args = self.cli_args };
    }

    fn deinit(self: *Self) void {
        if (self.pending_file) |path| self.env.a.free(path);
        if (self.current) |snapshot|
            self.destroySnapshot(snapshot);
    }

    fn startThread(self: *Self, connection: *Connection) !void {
        self.thread = try std.Thread.spawn(.{}, run, .{ self, connection });
    }

    fn stopThread(self: *Self) void {
        const io = self.env.io;
        if (self.thread) |thread| {
            self.mutex.lockUncancelable(io);
            self.quit = true;
            self.changed.broadcast(io);
            self.mutex.unlock(io);
            thread.join();
            self.thread = null;
        }
    }

    fn enableDiagnostics(self: *Self) void {
        const io = self.env.io;
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.diagnostics_enabled = true;
        self.changed.broadcast(io);
    }

    fn requestReload(self: *Self, path: ?[]const u8) void {
        const io = self.env.io;
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        if (path) |filename| {
            if (!self.pending_full_reload) {
                if (self.pending_file) |pending| {
                    if (!std.mem.eql(u8, pending, filename))
                        self.pending_full_reload = true;
                } else {
                    self.pending_file = self.env.a.dupe(u8, filename) catch null;
                    self.pending_full_reload = self.pending_file == null;
                }
            }
        } else {
            self.pending_full_reload = true;
        }
        self.requested += 1;
        self.changed.broadcast(io);
    }

    // Use the last published snapshot while the worker builds its replacement.
    // A non-null result holds the mutex until the request finishes using the snapshot.
    fn acquire(self: *Self) ?*const Snapshot {
        const io = self.env.io;
        self.mutex.lockUncancelable(io);
        if (self.current) |snapshot|
            return snapshot;

        self.mutex.unlock(io);
        return null;
    }

    fn destroySnapshot(self: *Self, snapshot: *Snapshot) void {
        snapshot.forest.deinit();
        self.env.a.destroy(snapshot);
    }

    fn reload(self: *Self, force: bool, path: ?[]const u8) !?*Snapshot {
        const config_changed = try self.config_loader.loadFromFile(self.config_path.path(), .Config);
        if (!force and !config_changed)
            return null;

        if (!config_changed) {
            if (path) |filename| {
                const io = self.env.io;
                self.mutex.lockUncancelable(io);
                defer self.mutex.unlock(io);
                if (self.current) |snapshot| {
                    const start = std.Io.Clock.awake.now(io);
                    const updated = snapshot.forest.reloadFile(&snapshot.config, filename) catch |err| update: {
                        std.log.warn("Could not refresh '{s}' in place: {}", .{ filename, err });
                        break :update false;
                    };
                    if (updated) {
                        const elapsed = start.durationTo(std.Io.Clock.awake.now(io));
                        std.log.info("Refreshed '{s}' in place in {d} ms", .{ filename, elapsed.toMilliseconds() });
                        self.diagnostics_pending = true;
                        return null;
                    }
                }
            }
        }

        const start = std.Io.Clock.awake.now(self.env.io);
        const config = self.config_loader.config orelse return error.CouldNotLoadConfig;
        const snapshot = try self.env.a.create(Snapshot);
        errdefer self.env.a.destroy(snapshot);
        snapshot.* = .{ .forest = .{ .env = self.env }, .config = config };
        try snapshot.forest.init();
        errdefer snapshot.forest.deinit();
        try snapshot.forest.load(&snapshot.config);
        const elapsed = start.durationTo(std.Io.Clock.awake.now(self.env.io));
        std.log.info("Reloaded LSP forest in {d} ms", .{elapsed.toMilliseconds()});
        return snapshot;
    }

    fn run(self: *Self, connection: *Connection) void {
        const io = self.env.io;
        const poll_interval: std.Io.Duration = .fromSeconds(1);
        const refresh_interval: std.Io.Duration = .fromSeconds(5 * 60);
        var next_check = std.Io.Clock.awake.now(io);
        var next_refresh = next_check;
        var last_error: ?anyerror = null;
        var published: ?Diagnostics = null;
        defer if (published) |*batch| batch.deinit();

        while (true) {
            self.mutex.lockUncancelable(io);
            while (!self.quit and self.completed == self.requested and
                !(self.diagnostics_enabled and self.diagnostics_pending) and
                std.Io.Clock.awake.now(io).nanoseconds < next_check.nanoseconds)
            {
                self.changed.waitTimeout(io, &self.mutex, .{ .deadline = next_check.withClock(.awake) }) catch {};
            }
            if (self.quit) {
                self.mutex.unlock(io);
                return;
            }
            if (self.diagnostics_enabled and self.diagnostics_pending) {
                const snapshot = self.current.?;
                self.diagnostics_pending = false;
                self.mutex.unlock(io);
                self.publishDiagnostics(connection, snapshot, &published) catch |err|
                    std.log.err("Could not publish Champ diagnostics: {}", .{err});
                continue;
            }
            const generation = self.requested;
            const requested = generation != self.completed;
            const pending_file = self.pending_file;
            const full_reload = self.pending_full_reload;
            self.pending_file = null;
            self.pending_full_reload = false;
            self.mutex.unlock(io);
            defer if (pending_file) |path| self.env.a.free(path);

            const now = std.Io.Clock.awake.now(io);
            next_check = now.addDuration(poll_interval);
            const periodic = now.nanoseconds >= next_refresh.nanoseconds;
            const path = if (full_reload or periodic or last_error != null) null else pending_file;
            const candidate = self.reload(requested or periodic or last_error != null, path) catch |err| update: {
                if (last_error == null or last_error.? != @as(anyerror, err))
                    std.log.err("Could not reload LSP forest: {}", .{err});
                last_error = err;
                break :update null;
            };
            var retired: ?*Snapshot = null;

            self.mutex.lockUncancelable(io);
            if (candidate) |fresh| {
                last_error = null;
                retired = self.current;
                self.current = fresh;
                self.diagnostics_pending = true;
                next_refresh = std.Io.Clock.awake.now(io).addDuration(refresh_interval);
            }
            // A save received during this build still needs a subsequent build.
            self.completed = generation;
            self.mutex.unlock(io);

            if (retired) |snapshot|
                self.destroySnapshot(snapshot);
        }
    }

    fn publishDiagnostics(self: *Self, connection: *Connection, snapshot: *const Snapshot, published: *?Diagnostics) !void {
        var batch = try Diagnostics.collect(self.env.a, &snapshot.forest);
        errdefer batch.deinit();
        for (batch.files.keys(), batch.files.values()) |uri, diagnostics|
            try connection.publish(uri, diagnostics.items);
        if (published.*) |*previous| {
            for (previous.files.keys()) |uri| {
                if (!batch.files.contains(uri))
                    try connection.publish(uri, &.{});
            }
            previous.deinit();
        }
        published.* = batch;
    }
};
