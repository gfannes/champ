const std = @import("std");
const Tree = @import("Tree.zig");
const Format = @import("../cfg/cli.zig").ReportFormat;
const Writer = std.Io.Writer;

pub fn write(tree: *const Tree, out: *Writer, format: Format) !void {
    switch (format) {
        .md => {
            try out.writeAll("# AMP tree\n\n");
            for (tree.tree.root_ids.items) |id| try markdownTree(tree, out, id, 0);
            try out.writeAll("\n");
            for (tree.tree.root_ids.items) |id| try markdownNodes(tree, out, id);
        },
        .html => {
            try out.writeAll(
                \\<!doctype html>
                \\<html lang="en">
                \\<meta charset="utf-8">
                \\<meta name="viewport" content="width=device-width, initial-scale=1">
                \\<title>AMP tree</title>
                \\<style>
                \\body { font: 1rem/1.5 system-ui, sans-serif; margin: 2rem; }
                \\summary { cursor: pointer; }
                \\:target { outline: 2px solid currentColor; outline-offset: 3px; }
                \\</style>
                \\<h1>AMP tree</h1>
                \\<ul>
                \\
            );
            for (tree.tree.root_ids.items) |id| try htmlNode(tree, out, id);
            try out.writeAll("</ul>\n</html>\n");
        },
        .naft => unreachable,
    }
}

fn name(tree: *const Tree, id: Tree.Id) []const u8 {
    return tree.tree.cptr(id).name orelse "Unnamed node";
}

fn escaped(out: *Writer, value: []const u8, format: Format) !void {
    for (value) |byte| {
        switch (byte) {
            '&' => try out.writeAll("&amp;"),
            '<' => try out.writeAll("&lt;"),
            '>' => try out.writeAll("&gt;"),
            '\r', '\n' => try out.writeByte(' '),
            '\\', '[', ']', '*', '_', '`', '~', '!' => {
                if (format == .md) try out.writeByte('\\');
                try out.writeByte(byte);
            },
            else => try out.writeByte(byte),
        }
    }
}

fn link(tree: *const Tree, out: *Writer, id: Tree.Id, format: Format) !void {
    switch (format) {
        .md => try out.writeByte('['),
        .html => try out.print("<a href=\"#node-{d}\">", .{id}),
        .naft => unreachable,
    }
    try escaped(out, name(tree, id), format);
    switch (format) {
        .md => try out.print("](#node-{d})", .{id}),
        .html => try out.writeAll("</a>"),
        .naft => unreachable,
    }
}

fn markdownTree(tree: *const Tree, out: *Writer, id: Tree.Id, depth: usize) Writer.Error!void {
    try out.splatByteAll(' ', depth * 2);
    try out.writeAll("- ");
    try link(tree, out, id, .md);
    try out.writeByte('\n');
    for (tree.tree.childIds(id)) |child| try markdownTree(tree, out, child, depth + 1);
}

fn markdownNodes(tree: *const Tree, out: *Writer, id: Tree.Id) Writer.Error!void {
    try out.print("## Node {d}\n\n**Name:** ", .{id});
    try escaped(out, name(tree, id), .md);
    try out.writeAll("\n\n");
    try dependencies(tree, out, id, .md);
    for (tree.tree.childIds(id)) |child| try markdownNodes(tree, out, child);
}

fn htmlNode(tree: *const Tree, out: *Writer, id: Tree.Id) Writer.Error!void {
    const children = tree.tree.childIds(id);
    if (children.len != 0) {
        try out.print("<li><details open><summary id=\"node-{d}\">", .{id});
        try escaped(out, name(tree, id), .html);
        try out.print(" ({d})</summary>\n", .{id});
        try dependencies(tree, out, id, .html);
        try out.writeAll("<ul>\n");
        for (children) |child| try htmlNode(tree, out, child);
        try out.writeAll("</ul></details></li>\n");
    } else {
        try out.print("<li id=\"node-{d}\">", .{id});
        try escaped(out, name(tree, id), .html);
        try out.print(" ({d})\n", .{id});
        try dependencies(tree, out, id, .html);
        try out.writeAll("</li>\n");
    }
}

fn dependencies(tree: *const Tree, out: *Writer, id: Tree.Id, format: Format) !void {
    const ancestors = tree.tree.cptr(id).ancestors.items;
    if (ancestors.len == 0) return;
    try out.writeAll(if (format == .html) "<p>Depends on " else "Depends on ");
    for (ancestors, 0..) |ancestor, index| {
        if (index != 0) try out.writeAll(", ");
        try link(tree, out, ancestor, format);
    }
    try out.writeAll(if (format == .html) "</p>\n" else "\n\n");
}
