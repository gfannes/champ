const std = @import("std");
const rubr = @import("../rubr.zig");

const Meta = @import("Meta.zig");
const Path = @import("Path.zig");

pub const Error = error{
    InvalidCost,
    InvalidPrio,
    InvalidWorker,
    InvalidWbs,
    RelativeOrderUnsupported,
};

pub fn parse(strange: *rubr.strng.Strange, meta: *Meta) !?Path {
    if (strange.popChar('&')) {
        var is_exclusive = strange.popChar('^');

        if (strange.popChar('$')) {
            meta.cost = Meta.Cost.parse(strange.str()) orelse return error.InvalidCost;
            _ = strange.popAll();
            return null;
        } else if (strange.popChar('#')) {
            if (strange.front()) |ch| {
                if (ch == '+' or ch == '-') return error.RelativeOrderUnsupported;
            }
            meta.order = .{ .value = strange.popInt(i32) orelse return error.InvalidOrder, .is_exclusive = is_exclusive };
            return null;
        } else if (strange.popChar('=')) {
            meta.wbs = Meta.Wbs.parse(strange, .{});
            return null;
        } else if (Meta.Date.parse(strange, .{})) |date| {
            meta.date = date;
            return null;
        } else if (Meta.Status.fromLower(strange.str())) |status| {
            meta.status = status;
            return null;
        } else {
            var path = Path.init(meta.a);
            errdefer path.deinit();
            path.is_definition = strange.popChar('&');
            path.is_worker = strange.popChar('@');
            path.is_absolute = strange.popChar(':');
            path.is_config = strange.popChar('.');
            const worker_is_exclusive = is_exclusive;

            while (strange.popCharBack(':')) {}
            path.is_dependency = strange.popCharBack('&');

            while (!strange.empty()) {
                var maybe_content: ?[]const u8 = null;

                const maybe_quote: ?u8 = if (strange.popChar('\'')) '\'' else if (strange.popChar('"')) '"' else null;
                if (maybe_quote) |quote| {
                    maybe_content = strange.popTo(quote) orelse return error.ExpectedClosingQuote;
                    _ = strange.popChar(':');
                } else {
                    maybe_content = strange.popTo(':') orelse strange.popAll();
                }

                if (maybe_content) |content|
                    try path.parts.append(path.a, .{ .content = content, .is_exclusive = is_exclusive });
                is_exclusive = strange.popChar('^');
            }

            if (path.is_worker) {
                const worker = rubr.slc.last(path.parts.items) orelse return error.InvalidWorker;
                if (worker.content.len == 0 or path.is_config)
                    return error.InvalidWorker;
                if (!path.is_definition)
                    try meta.appendWorker(.{ .name = worker.content, .is_exclusive = worker_is_exclusive });
            }
            return path;
        }
    } else if (strange.popStr("[[") and strange.popStrBack("]]")) {
        var path = Path.init(meta.a);
        errdefer path.deinit();

        path.is_absolute = strange.popChar('/');
        var parts = std.mem.splitScalar(u8, strange.str(), '/');
        while (parts.next()) |part| {
            if (part.len == 0) return error.ExpectedAmp;
            try path.parts.append(path.a, .{ .content = part });
        }

        return path;
    } else if (strange.popChar('[')) {
        if (strange.popOne()) |ch| {
            const content: []const u8 = switch (ch) {
                ' ' => "todo",
                '*' => "go",
                '/' => "wip",
                'x' => "done",
                '?' => "question",
                'i' => "info",
                '!' => "blocked",
                '>' => "forward",
                '<' => "planned",
                '-' => "canceled",
                '@' => "assigned",
                else => "unknown",
            };
            if (strange.popChar(']')) {
                if (Meta.Status.fromLower(content)) |status| {
                    meta.status = status;
                    return null;
                }
            }
        }
    } else if (Meta.Status.fromCapital(strange.str())) |status| {
        meta.status = status;
        return null;
    }

    return error.ExpectedAmp;
}

test "wikilink references use slash-separated path parts" {
    const a = std.testing.allocator;
    var meta = Meta.init(a);
    defer meta.deinit();

    var input: rubr.strng.Strange = .{ .content = "[[project/release:notes]]" };
    var relative = (try parse(&input, &meta)).?;
    defer relative.deinit();
    try std.testing.expect(!relative.is_absolute);
    try std.testing.expectEqual(2, relative.parts.items.len);
    try std.testing.expectEqualStrings("project", relative.parts.items[0].content);
    try std.testing.expectEqualStrings("release:notes", relative.parts.items[1].content);

    input.content = "[[/project/Release Notes]]";
    var absolute = (try parse(&input, &meta)).?;
    defer absolute.deinit();
    try std.testing.expect(absolute.is_absolute);
    try std.testing.expectEqual(2, absolute.parts.items.len);
    try std.testing.expectEqualStrings("Release Notes", absolute.parts.items[1].content);

    input.content = "[[project//report]]";
    try std.testing.expectError(error.ExpectedAmp, parse(&input, &meta));
}

test "worker paths distinguish definitions from assignments" {
    const a = std.testing.allocator;
    var meta = Meta.init(a);
    defer meta.deinit();

    var input: rubr.strng.Strange = .{ .content = "&&@lander" };
    var definition = (try parse(&input, &meta)).?;
    defer definition.deinit();
    try std.testing.expect(definition.is_worker and definition.is_definition);
    try std.testing.expectEqualStrings("lander", definition.parts.items[0].content);
    try std.testing.expectEqual(0, meta.workers.items.len);

    input.content = "&@:person:lander";
    var reference = (try parse(&input, &meta)).?;
    defer reference.deinit();
    try std.testing.expect(reference.is_worker and reference.is_absolute and !reference.is_definition);
    try std.testing.expectEqual(2, reference.parts.items.len);
    try std.testing.expectEqualStrings("person", reference.parts.items[0].content);
    try std.testing.expectEqualStrings("lander", meta.workers.items[0].name);
}

test "AMP order rejects signed values without replacing absolute order" {
    var meta = Meta.init(std.testing.allocator);
    defer meta.deinit();

    var absolute = rubr.strng.Strange{ .content = "&#10" };
    try std.testing.expect(try parse(&absolute, &meta) == null);
    try std.testing.expectEqual(Meta.Order{ .value = 10 }, meta.order.?);

    for ([_][]const u8{ "&#+5", "&#-5", "&#+0", "&#-0", "&^#+5", "&^#-5" }) |token| {
        var input = rubr.strng.Strange{ .content = token };
        try std.testing.expectError(error.RelativeOrderUnsupported, parse(&input, &meta));
        try std.testing.expectEqual(Meta.Order{ .value = 10 }, meta.order.?);
    }

    var exclusive = rubr.strng.Strange{ .content = "&^#30" };
    try std.testing.expect(try parse(&exclusive, &meta) == null);
    try std.testing.expectEqual(Meta.Order{ .value = 30, .is_exclusive = true }, meta.order.?);
}

test "amp.parse" {
    const ut = std.testing;

    const Scn = struct {
        repr: []const u8,
        exp: []const u8,
    };

    const scns = [_]Scn{
        .{ .repr = "&abc", .exp = "&abc" },
        .{ .repr = "&&abc", .exp = "&&abc" },
        .{ .repr = "&:abc", .exp = "&:abc" },
        .{ .repr = "&&:abc", .exp = "&&:abc" },
        .{ .repr = "&&:!abc", .exp = "&&:!abc" },
        .{ .repr = "&&:!abc:", .exp = "&&:!abc" },
        .{ .repr = "&&:a:b&:c", .exp = "&&:a:b&:c" },
        .{ .repr = "&&:a:b&:c:", .exp = "&&:a:b&:c" },
        .{ .repr = "&&:status:~status", .exp = "&&:status:~status" },
        .{ .repr = "&abc&", .exp = "&abc&" },

        .{ .repr = "&$123", .exp = "&_cost:123" },
        .{ .repr = "&#123", .exp = "&_order:123" },
        .{ .repr = "&@geert", .exp = "&@geert" },
        .{ .repr = "&^@geert", .exp = "&^@geert" },
        .{ .repr = "&?proj", .exp = "&_wbs:project" },
        .{ .repr = "&todo", .exp = "&_status:todo" },
        .{ .repr = "&go", .exp = "&_status:go" },
        .{ .repr = "&wip", .exp = "&_status:wip" },
        .{ .repr = "&done", .exp = "&_status:done" },
        .{ .repr = "TODO", .exp = "&_status:todo" },
        .{ .repr = "GO", .exp = "&_status:go" },
        .{ .repr = "WIP", .exp = "&_status:wip" },
        .{ .repr = "DONE", .exp = "&_status:done" },
        .{ .repr = "[ ]", .exp = "&_status:todo" },
        .{ .repr = "[*]", .exp = "&_status:go" },
        .{ .repr = "[/]", .exp = "&_status:wip" },
        .{ .repr = "[x]", .exp = "&_status:done" },
        .{ .repr = "[@]", .exp = "&_status:assigned" },
        .{ .repr = "&2027", .exp = "&_date:20819" },
    };

    for (scns) |scn| {
        std.debug.print("{s}\n", .{scn.repr});
        var strange = rubr.strng.Strange{ .content = scn.repr };

        var meta = Meta{ .a = ut.allocator };
        defer meta.deinit();

        var maybe_path = try parse(&strange, &meta);
        if (maybe_path) |*path| {
            defer path.deinit();

            const act = try std.fmt.allocPrint(ut.allocator, "{f}", .{path});
            try ut.expectEqualSlices(u8, scn.exp, act);
            defer ut.allocator.free(act);
        }
    }
}
