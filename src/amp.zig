const std = @import("std");

pub const Path = @import("amp/Path.zig");
pub const Meta = @import("amp/Meta.zig");
pub const Status = @import("amp/Status.zig");
pub const Date = @import("amp/Date.zig");
pub const Cost = @import("amp/Cost.zig");
pub const Wbs = @import("amp/Wbs.zig");
pub const parse = @import("amp/parse.zig").parse;
pub const Tree = @import("amp/Tree.zig");
pub const Node = @import("amp/Node.zig");

pub fn is_folder_metadata_fp(filepath: []const u8) bool {
    return std.mem.endsWith(u8, filepath, "&.md");
}

test {
    const ut = @import("std").testing;

    ut.refAllDecls(Path);
    ut.refAllDecls(Meta);
    ut.refAllDecls(Status);
    ut.refAllDecls(Date);
    ut.refAllDecls(Cost);
    ut.refAllDecls(Wbs);
    ut.refAllDecls(Tree);
    ut.refAllDecls(Node);
}
