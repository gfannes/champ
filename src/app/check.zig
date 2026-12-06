const std = @import("std");

const rubr = @import("../rubr.zig");
const lsp = rubr.lsp;
const strings = rubr.strings;

const cfg = @import("../cfg.zig");
const mero = @import("../mero.zig");
const amp = @import("../amp.zig");
const qry = @import("../qry.zig");

const Self = @This();

const Entry = struct {
    filepath: []const u8,
    content: []const u8,
    rows: rubr.idx.Range,
    cols: rubr.idx.Range,
};
const Segment = struct {
    filepath: []const u8,
    entries: []const Entry,
};
const Details = struct {
    mem: bool = false,
    mero_tree: bool = false,
    amp_tree: bool = false,
    defs: bool = false,
    fn setAll(self: *@This(), b: bool) void {
        self.mero_tree = b;
        self.defs = b;
        self.amp_tree = b;
    }
};

env: rubr.Env,
config: *const cfg.file.Config,
forest: *mero.Forest,

segments: std.ArrayList(Segment) = .empty,
all_entries: std.ArrayList(Entry) = .empty,
details: Details = .{},

pub fn deinit(self: *Self) void {
    self.segments.deinit(self.env.a);
    self.all_entries.deinit(self.env.a);
}

pub fn call(self: *Self, what: [][]const u8, details: u8) !void {
    if (details > 0)
        self.details.setAll(true);
    for (what) |str| {
        if (std.mem.eql(u8, str, "mem"))
            self.details.mem = true;
        if (std.mem.eql(u8, str, "mero"))
            self.details.mero_tree = true;
        if (std.mem.eql(u8, str, "amp"))
            self.details.amp_tree = true;
        if (std.mem.eql(u8, str, "defs"))
            self.details.defs = true;
    }
}

pub fn writeReport(self: *Self, filename: []const u8, format: cfg.cli.ReportFormat) !void {
    const file = try std.Io.Dir.cwd().createFile(self.env.io, filename, .{});
    defer file.close(self.env.io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(self.env.io, &buffer);
    const out = &writer.interface;
    switch (format) {
        .naft => try self.show(out),
        .md, .html => try @import("../amp/report.zig").write(&self.forest.amp_tree, out, format),
    }
    try out.flush();
}

pub fn show(self: *Self, out: *std.Io.Writer) !void {
    var root = rubr.naft.Node.root(out);
    defer root.deinit();
    const mero_nodes = self.forest.mero_tree.nodes.items;
    const amp_nodes = self.forest.amp_tree.tree.nodes.items;

    {
        self.config.write(&root);
    }

    if (self.details.mem) {
        var n = root.node("Memory");
        defer n.deinit();

        {
            var nn = n.node("Mero");
            defer nn.deinit();

            var count: usize = 0;
            var fs_read: usize = 0;
            var terms: usize = 0;
            var filepath: usize = 0;
            var other: usize = 0;

            for (self.forest.mero_tree.nodes.items) |entry| {
                const node = entry.data;
                count += 1;
                other += @sizeOf(mero.Node);
                switch (node.type) {
                    .file => |file| {
                        fs_read += entry.data.content.len;
                        terms += file.terms.items.len * @sizeOf(mero.Term);
                        filepath += entry.data.filepath.len;
                    },
                    else => {},
                }
            }
            nn.attr("count", rubr.fmt.iso(count, false));
            nn.attr("fs_read", rubr.fmt.iso(fs_read, false));
            nn.attr("terms", rubr.fmt.iso(terms, false));
            nn.attr("filepath", rubr.fmt.iso(filepath, false));
            nn.attr("other", rubr.fmt.iso(other, false));
            nn.attr("Node", @sizeOf(mero.Node));
        }

        {
            var nn = n.node("Amp");
            defer nn.deinit();

            var count: usize = 0;
            var other: usize = 0;

            for (self.forest.amp_tree.tree.nodes.items) |entry| {
                const node = entry.data;
                count += 1;
                other += @sizeOf(amp.Node);
                other += node.locations.items.len * @sizeOf(amp.Node.Location);
                other += node.ancestors.items.len * @sizeOf(usize);
            }
            nn.attr("count", rubr.fmt.iso(count, false));
            nn.attr("other", rubr.fmt.iso(other, false));
            nn.attr("Node", @sizeOf(amp.Node));
        }
    }

    {
        var n = root.node("mero.Tree");
        defer n.deinit();

        var term_count: usize = 0;
        for (mero_nodes) |entry| {
            switch (entry.data.type) {
                .file => |file| term_count += file.terms.items.len,
                else => {},
            }
        }
        n.attr("node_count", mero_nodes.len);
        n.attr("node_bytes", mero_nodes.len * @sizeOf(@TypeOf(mero_nodes[0])));
        n.attr("term_count", term_count);
        n.attr("term_bytes", term_count * @sizeOf(mero.Term));

        if (self.details.mero_tree) {
            const Cb = struct {
                env: rubr.Env,
                n: *rubr.naft.Node,

                pub fn call(my: @This(), entry: mero.Tree.Entry, before: bool) !void {
                    if (!before)
                        return;
                    entry.data.write(my.n, entry.id);
                }
            };
            const cb = Cb{ .env = self.env, .n = &n };
            try self.forest.mero_tree.dfsAll(&cb);
        }
    }

    if (self.details.amp_tree) {
        self.forest.amp_tree.write(&root);
    } else {
        var n = root.node("amp.Tree");
        defer n.deinit();
        n.attr("node_count", amp_nodes.len);
        n.attr("node_bytes", amp_nodes.len * @sizeOf(@TypeOf(amp_nodes[0])));
    }

    {
        var n = root.node("Issues");
        defer n.deinit();
        n.attr("count", self.forest.issues.items.len);
        for (self.forest.issues.items) |issue| {
            const message = try issue.message(self.forest, self.env.a);
            defer self.env.a.free(message);
            var item = n.node("Issue");
            defer item.deinit();
            item.attr("kind", @tagName(issue.kind));
            item.attr("file", issue.filepath);
            item.attr("line", issue.pos.row + 1);
            item.attr("column", issue.pos.cols.begin + 1);
            item.attr("message", message);
        }
    }
}
