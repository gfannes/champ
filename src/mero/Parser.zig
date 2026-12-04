const std = @import("std");

const rubr = @import("../rubr.zig");
const naft = rubr.naft;

const tkn = @import("../tkn.zig");
const Status = @import("../amp.zig").Status;

const dto = @import("dto.zig");
const Language = dto.Language;
const Node = dto.Node;
const Tree = dto.Tree;
const Term = dto.Term;
const Terms = dto.Terms;

pub const Error = error{
    UnexpectedState,
    CouldNotParse,
    ExpectedLanguage,
    ExpectedTextNode,
};

// &rework: Split pop_txt_X(), pop_md_X() and pop_nonmd_X() into different structs and maybe files
// &todo: Add UTs for all different conditions
const Self = @This();
const Strings = std.ArrayList([]const u8);

a: std.mem.Allocator,

root_id: Tree.Id,
tree: *Tree,
language: Language,
content: []const u8,
filepath: []const u8,
tokenizer: tkn.Tokenizer,

pub fn init(a: std.mem.Allocator, root_id: Tree.Id, tree: *Tree) !Self {
    const r = tree.ptr(root_id);
    const language = switch (r.type) {
        .file => |file| file.language,
        else => return error.ExpectedLanguage,
    };
    return Self{
        .a = a,
        .root_id = root_id,
        .tree = tree,
        .language = language,
        .content = r.content,
        .filepath = r.filepath,
        .tokenizer = tkn.Tokenizer.init(r.content),
    };
}

pub fn parse(self: *Self) !void {
    // Parse into terms
    switch (self.language) {
        .Markdown => while (true) {
            if (try self.pop_section_node(self.root_id))
                continue;
            if (try self.pop_paragraph_node(self.root_id))
                continue;
            if (try self.pop_bullets_node(self.root_id))
                continue;

            break;
        },
        else => while (true) {
            if (try self.pop_line()) |line| {
                const entry = try self.tree.addChild(self.root_id);
                entry.data.* = line;
                continue;
            }

            break;
        },
    }

    // Collect row/col metadata and convert the text.ixr to text.slice
    var cb = struct {
        const My = @This();

        terms: []const Term,
        row: usize = 0,
        col: usize = 0,

        pub fn call(my: *My, entry: Tree.Entry, before: bool) !void {
            if (!before)
                return;
            const n = entry.data;
            n.content_rows.begin = my.row;
            n.content_cols.begin = my.col;
            switch (n.type) {
                .text => |*text| {
                    // my.terms is stable: we can convert from ixr to slice
                    const ixr = text.terms.ixr;
                    text.terms = .{ .slice = my.terms[ixr.begin..ixr.end] };

                    for (text.terms.slice) |term| {
                        switch (term.kind) {
                            .Newline => {
                                my.updateRow(term.word);
                                my.col = 0;
                            },
                            else => {
                                if ((term.kind == .Code or term.kind == .Formula) and term.word.len > 1)
                                    my.updateRow(term.word);
                                my.col += term.word.len;

                                // We update content_rows/content_cols here and not after this for loop
                                // to not include the last Newline
                                n.content_rows.end = my.row;
                                n.content_cols.end = my.col;
                            },
                        }
                    }
                },
                else => {},
            }
        }

        fn updateRow(my: *My, word: []const u8) void {
            for (word) |ch| {
                if (ch == '\n')
                    my.row += 1;
            }
        }
    }{ .terms = self.terms().items };
    try self.tree.dfs(self.root_id, &cb);
}

fn pop_line(self: *Self) !?Node {
    const first_token = self.tokenizer.peek() orelse return null;
    var content = first_token.word;

    var n = Node{
        .a = self.a,
        .type = .{ .text = .{ .kind = .Line, .terms = .{ .ixr = .{} } } },
    };
    errdefer n.deinit();

    switch (self.language) {
        .Markdown => try self.pop_md_text(&n),
        .Text => try self.pop_txt_text(&n),
        .Cish, .Ruby, .Python, .Lua => try self.pop_nonmd_code_comment_text(&n),
    }

    if (self.tokenizer.peek()) |last_token| {
        content.len = last_token.word.ptr - content.ptr;
    } else {
        const start_offset: usize = content.ptr - self.content.ptr;
        content.len = self.content.len - start_offset;
    }

    // Strip leading/trailing whitespace and newlines
    while (content.len > 0) {
        switch (content[0]) {
            '\n', '\r', ' ', '\t' => {
                content.ptr += 1;
                content.len -= 1;
            },
            else => break,
        }
    }
    while (content.len > 0) {
        switch (content[content.len - 1]) {
            '\n', '\r', ' ', '\t' => content.len -= 1,
            else => break,
        }
    }

    n.content = content;
    n.filepath = self.filepath;

    return n;
}

fn appendToText(self: *Self, n: *Node, term: Term) !void {
    switch (n.type) {
        .text => |*text| try text.append(term, self.terms(), self.a),
        else => return error.ExpectedTextNode,
    }
}

fn pop_md_text(self: *Self, n: *Node) !void {
    var text = struct {
        const My = @This();

        outer: *Self,
        n: *Node,
        maybe_text: ?Term = null,

        fn commit(my: *My) !void {
            if (my.maybe_text) |text| {
                try my.outer.appendToText(my.n, text);
                my.maybe_text = null;
            }
        }
        fn push(my: *My, token: tkn.Token) void {
            if (my.maybe_text) |*text|
                text.word.len += token.word.len
            else
                my.maybe_text = Term{ .word = token.word, .kind = .Text };
        }
    }{ .outer = self, .n = n };

    var check_for_bullet_or_section: bool = true;

    while (self.tokenizer.peek()) |token| {
        if (is_newline(token)) {
            try text.commit();
            try self.appendToText(n, self.pop_newline_term() orelse unreachable);
            return;
        }

        if (is_amp_start(self.tokenizer.current(), token)) {
            if (self.pop_amp_term()) |amp| {
                try text.commit();
                try self.appendToText(n, amp);
                continue;
            }
        }
        if (check_for_bullet_or_section) {
            check_for_bullet_or_section = false;
            if (self.pop_md_section_term()) |section| {
                try text.commit();
                try self.appendToText(n, section);
                continue;
            }
            if (self.pop_md_bullet_term()) |bullet| {
                try text.commit();
                try self.appendToText(n, bullet);
                if (self.pop_md_checkbox_term()) |checkbox| {
                    try text.commit();
                    try self.appendToText(n, checkbox);
                }
                continue;
            }
        }
        if (self.pop_md_code_term()) |code| {
            try text.commit();
            try self.appendToText(n, code);
            continue;
        }
        if (self.pop_md_formula_term()) |formula| {
            try text.commit();
            try self.appendToText(n, formula);
            continue;
        }
        if (self.pop_md_link_term()) |wikilink| {
            try text.commit();
            try self.appendToText(n, wikilink);
            continue;
        }
        if (self.pop_md_wikilink_term()) |wikilink| {
            try text.commit();
            try self.appendToText(n, wikilink);
            continue;
        }
        if (self.pop_md_comment_start()) |comment_start| {
            std.debug.assert(self.language == .Markdown);

            var comment = comment_start;

            var maybe_past: ?tkn.Token = null;
            while (self.tokenizer.next()) |current| {
                comment.word.len += current.word.len;
                if (maybe_past) |past| {
                    if (past.symbol == .Minus and past.word.len >= 2 and current.symbol == .CloseAngle)
                        break;
                }
                maybe_past = current;
            }

            try text.commit();
            try self.appendToText(n, comment);
            continue;
        }
        if (self.pop_capital_term()) |capital| {
            try text.commit();
            try self.appendToText(n, capital);
            continue;
        }

        text.push(token);
        self.tokenizer.commit_peek();
    }

    try text.commit();
}

fn pop_txt_text(self: *Self, n: *Node) !void {
    while (self.tokenizer.peek()) |token| {
        if (is_amp_start(self.tokenizer.current(), token)) {
            if (self.pop_amp_term()) |amp| {
                try self.appendToText(n, amp);
                continue;
            }
        }

        if (self.pop_capital_term()) |capital| {
            try self.appendToText(n, capital);
            continue;
        }

        // If token is '&' but above could not pop a real Amp, make sure we will pop a Text
        const accept_inital_amp = true;
        if (self.pop_txt_text_term(accept_inital_amp)) |text| {
            try self.appendToText(n, text);
            continue;
        }

        if (self.pop_newline_term()) |newline| {
            try self.appendToText(n, newline);
            break;
        }

        std.debug.print("Unexpected token for txt '{s}'\n", .{token.word});
        return Error.CouldNotParse;
    }
}

// &todo: handle multiline comments
fn pop_nonmd_code_comment_text(self: *Self, n: *Node) !void {
    var found_comment = false;
    while (true) {
        if (!found_comment) {
            if (self.pop_nonmd_comment_term()) |comment| {
                try self.appendToText(n, comment);
                found_comment = true;

                while (self.pop_amp_term()) |amp| {
                    try self.appendToText(n, amp);

                    if (self.pop_nonmd_whitespace_term()) |whitespace|
                        try self.appendToText(n, whitespace);
                }

                continue;
            }
            if (self.pop_nonmd_code_term()) |code| {
                try self.appendToText(n, code);
                continue;
            }
        } else if (self.pop_capital_term()) |capital| {
            try self.appendToText(n, capital);
            continue;
        } else if (self.pop_nonmd_text_term()) |text| {
            try self.appendToText(n, text);
            continue;
        }

        if (self.pop_newline_term()) |newline| {
            try self.appendToText(n, newline);
            break;
        }

        // This point should only be reached when everything is parsed
        if (self.tokenizer.peek()) |token| {
            std.debug.print("Unexpected token for nonmd '{s}'\n", .{token.word});
            return Error.CouldNotParse;
        } else break;
    }
}

fn pop_newline_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |token| {
        if (is_newline(token)) {
            self.tokenizer.commit_peek();
            return Term{ .word = token.word, .kind = .Newline };
        }
    }
    return null;
}

fn pop_amp_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (is_amp_start(null, first_token)) {
            // Savepoint to rollback to original state
            const sp_1 = self.tokenizer;

            var amp = Term{ .word = first_token.word, .kind = .Amp };
            self.tokenizer.commit_peek();

            // Savepoint to rollback to state before adding a '[:.]'. This is used to avoid a trailing '[:.]' in Amp.
            var sp_2: ?tkn.Tokenizer = null;

            var saw_nonhat: bool = false;
            var maybe_quote: ?tkn.Symbol = null;
            while (self.tokenizer.peek()) |token| {
                if (maybe_quote) |quote| {
                    // Quoted
                    if (token.symbol == quote) {
                        // Quoted part stops
                        maybe_quote = null;
                    } else if (is_newline(token)) {
                        // Do not allow a newline in a quoted Amp
                        // Restore the tokenizer: this is not an Amp
                        self.tokenizer = sp_1;
                        return null;
                    } else {
                        // All other symbols are accepted when quoted
                    }
                } else if (is_quote(token)) {
                    // Start quoted part
                    maybe_quote = token.symbol;
                } else {
                    // Non-quoted
                    if (is_whitespace(token) or is_newline(token) or (saw_nonhat and (is_questionmark(token) or is_exclamation(token) or is_comma(token))))
                        // We accept this Amp
                        break;

                    if (!is_amp_body(token)) {
                        // Restore the tokenizer: this is not an Amp
                        self.tokenizer = sp_1;
                        return null;
                    }
                }

                if (token.symbol != .Hat)
                    saw_nonhat = true;

                if (token.symbol == .Colon or token.symbol == .Dot)
                    // Setup savepoint to support removing this '[:.]' if it turns-out to be a trailing '[:.]'
                    sp_2 = self.tokenizer
                else
                    // Reset sp_2 (if any), this will accept the '[:.]'
                    sp_2 = null;

                self.tokenizer.commit_peek();
                amp.word.len += token.word.len;
            }

            if (sp_2) |sp| {
                self.tokenizer = sp;
                if (self.tokenizer.peek()) |token|
                    amp.word.len -= token.word.len;
            }

            if (amp.word.len == first_token.word.len) {
                // std.debug.print("We do not accept an empty amp\n", .{});
                // Do not accept an empty Amp
                self.tokenizer = sp_1;
                return null;
            }

            return amp;
        }
    }
    return null;
}

fn pop_md_link_term(self: *Self) ?Term {
    const sp = self.tokenizer;

    if (self.tokenizer.peek()) |first_token| {
        if ((first_token.symbol != .Exclamation and first_token.symbol != .OpenSquare) or first_token.word.len != 1)
            return null;

        var link = Term{ .word = first_token.word, .kind = .Link };
        self.tokenizer.commit_peek();

        const State = enum { Exclamation, Caption, Link, Meta };
        var state: State = if (first_token.symbol == .Exclamation) .Exclamation else .Caption;
        var open: bool = true;

        while (self.tokenizer.next()) |token| {
            link.word.len += token.word.len;

            switch (state) {
                .Exclamation => {
                    if (token.symbol == .OpenSquare and token.word.len == 1) {
                        state = .Caption;
                        open = true;
                    } else {
                        self.tokenizer = sp;
                        return null;
                    }
                },
                .Caption => {
                    if (open) {
                        if (token.symbol == .CloseSquare and token.word.len == 1)
                            open = false;
                    } else {
                        if (token.symbol == .OpenParens and token.word.len == 1) {
                            state = .Link;
                            open = true;
                        } else {
                            self.tokenizer = sp;
                            return null;
                        }
                    }
                },
                .Link => {
                    if (open) {
                        if (token.symbol == .CloseParens and token.word.len == 1) {
                            open = false;
                            if (self.tokenizer.peek()) |next_token| {
                                if (next_token.symbol == .OpenCurly)
                                    // There is metadata as well: continue
                                    continue;
                            }
                            // No metadata: we are done
                            break;
                        }
                    } else {
                        if (token.symbol == .OpenCurly and token.word.len == 1) {
                            state = .Meta;
                            open = true;
                        }
                    }
                },
                .Meta => {
                    if (open) {
                        if (token.symbol == .CloseCurly and token.word.len == 1) {
                            open = false;
                            break;
                        }
                    }
                },
            }
        }

        return link;
    }
    return null;
}

fn pop_md_wikilink_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (first_token.symbol != .OpenSquare or first_token.word.len != 2)
            return null;

        var wikilink = Term{ .word = first_token.word, .kind = .Wikilink };
        self.tokenizer.commit_peek();

        while (self.tokenizer.next()) |token| {
            wikilink.word.len += token.word.len;

            if (token.symbol == .CloseSquare and token.word.len == first_token.word.len)
                break;
        }

        return wikilink;
    }
    return null;
}

// Only called after Comment and potentially Amp was already found
fn pop_nonmd_text_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (is_newline(first_token))
            return null;

        var text = Term{ .word = first_token.word, .kind = .Text };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            if (is_newline(token))
                break;

            self.tokenizer.commit_peek();
            text.word.len += token.word.len;
        }
        return text;
    }
    return null;
}

fn pop_txt_text_term(self: *Self, accept_initial_amp: bool) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (is_newline(first_token) or (!accept_initial_amp and is_amp_start(self.tokenizer.current(), first_token)))
            return null;

        var text = Term{ .word = first_token.word, .kind = .Text };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            if (is_newline(token) or is_amp_start(self.tokenizer.current(), token))
                break;

            self.tokenizer.commit_peek();
            text.word.len += token.word.len;
        }
        return text;
    }
    return null;
}

fn pop_nonmd_comment_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (!is_comment(first_token, self.language))
            return null;

        var comment = Term{ .word = first_token.word, .kind = .Comment };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            if (is_whitespace(token)) {
                // We add whitespace to the comment start
                self.tokenizer.commit_peek();
                comment.word.len += token.word.len;
            } else break;
        }

        return comment;
    }
    return null;
}

fn pop_nonmd_whitespace_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (!is_whitespace(first_token))
            return null;

        var whitespace = Term{ .word = first_token.word, .kind = .Whitespace };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            if (is_whitespace(token)) {
                self.tokenizer.commit_peek();
                whitespace.word.len += token.word.len;
            } else break;
        }

        return whitespace;
    }
    return null;
}

fn pop_nonmd_code_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (is_newline(first_token) or is_comment(first_token, self.language))
            return null;

        var code = Term{ .word = first_token.word, .kind = .Code };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            if (is_newline(token) or is_comment(token, self.language))
                break;

            self.tokenizer.commit_peek();
            code.word.len += token.word.len;
        }
        return code;
    }
    return null;
}

fn pop_md_section_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (is_section(first_token) == null)
            return null;

        var section = Term{ .word = first_token.word, .kind = .Section };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            switch (token.symbol) {
                .Space, .Tab, .Hashtag => {
                    section.word.len += token.word.len;
                    self.tokenizer.commit_peek();
                },
                else => break,
            }
        }

        return section;
    }
    return null;
}

fn pop_md_bullet_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (is_bullet(first_token) == null)
            return null;

        var bullet = Term{ .word = first_token.word, .kind = .Bullet };
        self.tokenizer.commit_peek();

        while (self.tokenizer.peek()) |token| {
            switch (token.symbol) {
                .Space, .Tab, .Minus, .Star => {
                    bullet.word.len += token.word.len;
                    self.tokenizer.commit_peek();
                },
                else => break,
            }
        }

        return bullet;
    }
    return null;
}

fn pop_md_checkbox_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (first_token.symbol != .OpenSquare or first_token.word.len != 1)
            return null;

        // Popping this checkbox might still fail if it contains more or less that 1 char
        const sp = self.tokenizer;

        var checkbox = Term{ .word = first_token.word, .kind = .Checkbox };
        self.tokenizer.commit_peek();

        if (self.tokenizer.next()) |middle_tkn| {
            if (middle_tkn.symbol != .CloseSquare and middle_tkn.word.len == 1) {
                checkbox.word.len += middle_tkn.word.len;
                if (self.tokenizer.next()) |last_tkn| {
                    if (last_tkn.symbol == .CloseSquare and last_tkn.word.len == 1) {
                        if (self.tokenizer.peek()) |peek_tkn| {
                            if (peek_tkn.symbol == .Space) {
                                checkbox.word.len += last_tkn.word.len;
                                return checkbox;
                            }
                        }
                    }
                }
            }
        }

        self.tokenizer = sp;
    }
    return null;
}
fn pop_md_code_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |first_token| {
        if (first_token.symbol != .Backtick)
            return null;

        var code = Term{ .word = first_token.word, .kind = .Code };
        self.tokenizer.commit_peek();

        while (self.tokenizer.next()) |token| {
            code.word.len += token.word.len;

            if (token.symbol == first_token.symbol and token.word.len == first_token.word.len)
                break;
        }

        return code;
    }
    return null;
}
fn pop_md_formula_term(self: *Self) ?Term {
    // Savepoint to rollback to original state.
    const sp = self.tokenizer;

    if (self.tokenizer.peek()) |first_token| {
        if (first_token.symbol != .Dollar)
            return null;

        var formula = Term{ .word = first_token.word, .kind = .Formula };
        self.tokenizer.commit_peek();

        while (self.tokenizer.next()) |token| {
            formula.word.len += token.word.len;

            if (token.symbol == .Newline and first_token.word.len == 1) {
                // This is an unclosed inline formula: do not detect it.
                self.tokenizer = sp;
                return null;
            }

            if (token.symbol == first_token.symbol and token.word.len == first_token.word.len)
                break;
        }

        return formula;
    }

    return null;
}
fn pop_capital_term(self: *Self) ?Term {
    if (self.tokenizer.peek()) |token| {
        if (token.symbol != .Word)
            return null;
        if (Status.fromCapital(token.word) == null)
            return null;

        const capital = Term{ .word = token.word, .kind = .Capital };
        self.tokenizer.commit_peek();

        return capital;
    }
    return null;
}

fn pop_md_comment_start(self: *Self) ?Term {
    std.debug.assert(self.language == .Markdown);

    // We look for '<!--'

    if (self.tokenizer.peek()) |first_token| {
        // Is this '<'?
        if (first_token.symbol != .OpenAngle or first_token.word.len != 1)
            return null;

        // Setup rollback
        var maybe_sp: ?tkn.Tokenizer = self.tokenizer;
        defer {
            if (maybe_sp) |sp| {
                self.tokenizer = sp;
            }
        }

        var comment_start = Term{ .word = first_token.word, .kind = .Comment };
        self.tokenizer.commit_peek();

        if (self.tokenizer.next()) |token| {
            // Is this '!'?
            if (token.symbol != .Exclamation or token.word.len != 1)
                return null;
            comment_start.word.len += token.word.len;
        }
        if (self.tokenizer.next()) |token| {
            // Is this '--'?
            if (token.symbol != .Minus or token.word.len < 2)
                return null;
            comment_start.word.len += token.word.len;
        }

        // Disable rollback
        maybe_sp = null;

        // We include any additional whitespace into the comment_start
        while (self.tokenizer.peek()) |token| {
            if (is_whitespace(token)) {
                // We add whitespace to the comment start
                self.tokenizer.commit_peek();
                comment_start.word.len += token.word.len;
            } else break;
        }

        return comment_start;
    }

    return null;
}

fn pop_section_node(self: *Self, parent_id: Tree.Id) !bool {
    if (self.tokenizer.peek()) |first_token| {
        if (is_section(first_token)) |my_depth| {
            var node = try self.pop_line() orelse unreachable;
            node.type.text.kind = .Section;
            const entry = try self.tree.addChild(parent_id);
            entry.data.* = node;

            while (self.tokenizer.peek()) |token| {
                if (is_section(token)) |depth| {
                    if (depth <= my_depth)
                        // This is the start of a section with a depth too low: we cannot nest
                        break;
                    std.debug.assert(try self.pop_section_node(entry.id));
                } else if (try self.pop_paragraph_node(entry.id)) {} else if (try self.pop_bullets_node(entry.id)) {} else break;
            }

            return true;
        }
    }
    return false;
}

fn pop_paragraph_node(self: *Self, parent_id: Tree.Id) !bool {
    if (self.tokenizer.peek()) |first_token| {
        if (is_line(first_token)) {
            var node = try self.pop_line() orelse unreachable;
            node.type.text.kind = .Paragraph;
            const entry = try self.tree.addChild(parent_id);
            entry.data.* = node;

            while (try self.pop_bullets_node(entry.id)) {}
            return true;
        }
    }
    return false;
}

fn pop_bullets_node(self: *Self, parent_id: Tree.Id) !bool {
    if (self.tokenizer.peek()) |first_token| {
        if (is_bullet(first_token)) |my_depth| {
            var node = try self.pop_line() orelse unreachable;
            node.type.text.kind = .Bullet;
            const entry = try self.tree.addChild(parent_id);
            entry.data.* = node;

            while (self.tokenizer.peek()) |token| {
                if (is_bullet(token)) |depth| {
                    if (depth <= my_depth)
                        // This is the start of a section with a depth too low: we cannot nest
                        break;
                    std.debug.assert(try self.pop_bullets_node(entry.id));
                } else break;
            }
            return true;
        }
    }
    return false;
}

fn is_section(t: tkn.Token) ?usize {
    return if (t.symbol == .Hashtag) t.word.len else null;
}
fn is_line(t: tkn.Token) bool {
    return t.symbol != .Hashtag and t.symbol != .Space and t.symbol != .Minus and t.symbol != .Star;
}
fn is_bullet(t: tkn.Token) ?usize {
    return if (t.symbol == .Space or t.symbol == .Tab)
        t.word.len
    else if (t.symbol == .Minus or t.symbol == .Star)
        0
    else
        null;
}
fn is_comment(t: tkn.Token, language: Language) bool {
    return switch (language) {
        .Cish => t.symbol == .Slash and t.word.len >= 2,
        .Ruby, .Python => t.symbol == .Hashtag,
        .Lua => t.symbol == .Minus and t.word.len >= 2,
        else => false,
    };
}
fn is_amp_start(maybe_past: ?tkn.Token, t: tkn.Token) bool {
    if (maybe_past) |past|
        if (!is_newline(past) and !is_whitespace(past))
            return false;
    return t.symbol == .Ampersand;
}
fn is_amp_body(t: tkn.Token) bool {
    return t.symbol == .Word or t.symbol == .Underscore or t.symbol == .Colon or t.symbol == .Ampersand or t.symbol == .Dot or t.symbol == .Tilde or t.symbol == .Minus or t.symbol == .Plus or t.symbol == .Equal or t.symbol == .Dollar or t.symbol == .Hat or t.symbol == .Exclamation or t.symbol == .At or t.symbol == .Questionmark or t.symbol == .Hashtag;
}
fn is_whitespace(t: tkn.Token) bool {
    return t.symbol == .Space;
}
fn is_newline(t: tkn.Token) bool {
    return t.symbol == .Newline;
}
fn is_questionmark(t: tkn.Token) bool {
    return t.symbol == .Questionmark;
}
fn is_exclamation(t: tkn.Token) bool {
    return t.symbol == .Exclamation;
}
fn is_comma(t: tkn.Token) bool {
    return t.symbol == .Comma;
}
fn is_quote(t: tkn.Token) bool {
    return t.symbol == .SingleQuote or t.symbol == .DoubleQuote;
}

fn terms(self: *Self) *dto.Terms {
    return &self.tree.ptr(self.root_id).type.file.terms;
}

test "mero.Parser.parse()" {
    const ut = std.testing;

    var aral = std.heap.ArenaAllocator.init(ut.allocator);
    defer aral.deinit();
    const aa = aral.allocator();

    const Scn = struct { content: []const u8, language: Language };
    for (&[_]Scn{
        .{
            .content =
            \\# Title1
            \\
            \\## Section
            \\
            \\Line
            \\- Bullet
            \\# Title2
            \\Line
            \\# Title3
            \\ - Bullet
            \\Line
            \\# Title 4
            \\- b
            \\ - bb
            \\- c
            ,
            .language = .Markdown,
        },
        .{
            .content =
            \\const std = @import("std");
            \\pub fn main() void {
            \\    std.debug.print("Hello world.\n", .{}); // &todo: place real program here
            \\}
            ,
            .language = .Cish,
        },
        .{
            .content =
            \\- [ ] &t1 &2026-01-01
            \\```
            \\aoeuaoue
            \\```
            \\- [ ] &t2
            ,
            .language = .Markdown,
        },
        .{
            .content =
            \\- [ ] `code` [[Wikilink]]
            \\```
            \\aoeuaoue
            \\```
            ,
            .language = .Markdown,
        },
    }) |scn| {
        var tree = Tree.init(ut.allocator);
        defer {
            for (tree.nodes.items) |*node|
                node.data.deinit();
            tree.deinit();
        }

        const f = try tree.addChild(null);
        const n = f.data;
        n.* = Node{
            .a = ut.allocator,
            .type = .{ .file = .{ .language = scn.language } },
            .content = try aa.dupe(u8, scn.content),
        };

        var parser = try Self.init(ut.allocator, f.id, &tree);

        try parser.parse();

        var cb = struct {
            naft_root: rubr.naft.Node,
            fn deinit(my: *@This()) void {
                my.naft_root.deinit();
            }
            pub fn call(my: *@This(), entry: dto.Tree.Entry, before: bool) !void {
                if (!before)
                    return;
                entry.data.write(&my.naft_root, null);
            }
        }{ .naft_root = rubr.naft.Node.root(null) };
        defer cb.deinit();

        try tree.dfsAll(&cb);
    }
}
