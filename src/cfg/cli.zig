// Command-line interface arguments

const std = @import("std");
const rubr = @import("../rubr.zig");
const Env = rubr.Env;

const Error = error{
    CouldNotFindExeName,
    UnknownMode,
    ModeDoesNotSupportExtra,
    ExpectedNumber,
    ExpectedOrder,
    OpenRequiresOrder,
};

pub const Mode = enum {
    Search,
    Lsp,
    Plan,
    Order,
    Check,
    Perf,
    Export,
    Wbs,
    Test,
};

pub const Args = struct {
    const Self = @This();
    const Strings = std.ArrayList([]const u8);

    env: Env,

    exe_name: []const u8 = &.{},
    print_help: bool = false,
    groves: Strings = undefined,
    logfile: ?[]const u8 = null,
    configfile: ?[]const u8 = null,
    do_scan: bool = false,
    do_parse: bool = false,
    verbose: usize = 0,
    mode: ?Mode = null,
    max_order: i32 = std.math.maxInt(i32),
    reverse: bool = false,
    details: u8 = 0,
    all: bool = false,
    output: ?[]const u8 = null,
    open: bool = false,
    number: ?usize = null,
    extra: Strings = undefined,

    args: rubr.cli.Args = undefined,

    pub fn init(self: *Self, os_args: std.process.Args) !void {
        self.args = rubr.cli.Args{ .a = self.env.a };
        try self.args.setupFromOS(os_args);

        self.groves = Strings.empty;
        self.extra = Strings.empty;
    }
    pub fn deinit(self: *Self) void {
        self.args.deinit();
    }

    pub fn parse(self: *Self) !void {
        self.exe_name = (self.args.pop() orelse return error.CouldNotFindExeName).arg;

        while (self.args.pop()) |arg| {
            if (arg.is("-h", "--help")) {
                self.print_help = true;
            } else if (arg.is("-v", "--verbose")) {
                const v = self.args.pop() orelse return error.ExpectedNumber;
                self.verbose = try v.as(usize);
            } else if (arg.is("-g", "--grove")) {
                if (self.args.pop()) |x|
                    try self.groves.append(self.env.aa, x.arg);
            } else if (arg.is("-o", "--open")) {
                self.open = true;
            } else if (arg.is("-n", "--number")) {
                const count = self.args.pop() orelse return error.ExpectedNumber;
                self.number = try count.as(usize);
            } else if (arg.is("--output", "--output")) {
                if (self.args.pop()) |x|
                    self.output = x.arg;
            } else if (arg.is("-l", "--log")) {
                if (self.args.pop()) |x|
                    self.logfile = x.arg;
            } else if (arg.is("-u", "--config")) {
                if (self.args.pop()) |x|
                    self.configfile = x.arg;
            } else if (arg.is("-s", "--scan")) {
                self.do_scan = true;
            } else if (arg.is("-P", "--parse")) {
                self.do_parse = true;
            } else if (arg.is("-O", "--max-order")) {
                const order = self.args.pop() orelse return error.ExpectedOrder;
                self.max_order = try order.as(i32);
            } else if (arg.is("-r", "--reverse")) {
                self.reverse = true;
            } else if (arg.is("-a", "--all")) {
                self.all = true;
            } else if (arg.is("-d", "--details")) {
                self.details += 1;
            } else {
                if (self.mode) |mode| {
                    switch (mode) {
                        .Search, .Export, .Plan, .Check, .Test => try self.extra.append(self.env.aa, arg.arg),
                        else => {
                            std.debug.print("{} does not support extra argument '{s}'\n", .{ mode, arg.arg });
                            return error.ModeDoesNotSupportExtra;
                        },
                    }
                } else if (arg.is("lsp", "lsp")) {
                    self.mode = .Lsp;
                } else if (arg.is("se", "search")) {
                    self.mode = .Search;
                } else if (arg.is("ex", "export")) {
                    self.mode = .Export;
                } else if (arg.is("pl", "plan")) {
                    self.mode = .Plan;
                } else if (arg.is("order", "--order")) {
                    self.mode = .Order;
                } else if (arg.is("ch", "check")) {
                    self.mode = .Check;
                } else if (arg.is("perf", "perf")) {
                    self.mode = .Perf;
                } else if (arg.is("wbs", "wbs")) {
                    self.mode = .Wbs;
                } else if (arg.is("test", "test")) {
                    self.mode = .Test;
                } else {
                    std.debug.print("Unknown mode '{s}'\n", .{arg.arg});
                    return error.UnknownMode;
                }
            }
        }
        if (self.open and self.mode != .Order)
            return error.OpenRequiresOrder;
    }

    pub fn configPath(self: Self) !rubr.fs.Path {
        if (self.configfile) |filename| {
            var path: rubr.fs.Path = undefined;
            if (std.fs.path.isAbsolute(filename)) {
                try path.set(filename);
            } else {
                path = try rubr.fs.Path.cwd(self.env.io);
                try path.add(filename);
            }
            return path;
        }

        var path = try rubr.fs.Path.home(self.env.envmap);
        try path.add(".config");
        try path.add("champ");
        try path.add("config.zon");
        return path;
    }

    pub fn help(_: Self) []const u8 {
        // &:zig:build:info Couple this with info from build.zig.zon
        const msg = "" ++
            "champ <options> <command>\n" ++
            "  Options:\n" ++
            "    -h  --help           Print this help\n" ++
            "    -v  --verbose LEVEL  Verbosity LEVEL [optional, default 0]\n" ++
            "    -g  --grove   NAME   Use grove NAME\n" ++
            "    -l  --log     FILE   Log to FILE\n" ++
            "    -u  --config  FILE   Use config FILE\n" ++
            "    -s  --scan           Scan\n" ++
            "    -P  --parse          Parse\n" ++
            "    -O  --max-order      Maximum order to show\n" ++
            "    -o  --open           Open files from order in Helix\n" ++
            "    -n  --number COUNT   Limit the number of files opened\n" ++
            "        --output DIR     Output directory for export\n" ++
            "    -r  --reverse        Reverse\n" ++
            "    -a  --all        Show all\n" ++
            "    -d  --details        Details, more than one can be specified\n" ++
            "  Commands:\n" ++
            "    lsp                  Lsp server\n" ++
            "    se/search            Search\n" ++
            "    ex/export            Export\n" ++
            "    pl/plan              Plan\n" ++
            "    order/--order        List explicitly declared orders\n" ++
            "    ch/check             Check [mero|amp|defs]\n" ++
            "    perf                 Performance tests\n" ++
            "    wbs                  Work breakdown structure\n" ++
            "    test                 Test\n" ++
            "  Query:\n" ++
            "    .: Chores with any status\n" ++
            "    ,: Chores status [ ] TODO\n" ++
            "    *: Chores status [*] GO\n" ++
            "    /: Chores status [/] WIP\n" ++
            "    @: Chores status [x] DONE\n" ++
            "    ?: Chores status [?] QUESTION\n" ++
            "    ;: Chores status [i] INFO\n" ++
            "    !: Chores status [!] BLOCKED\n" ++
            "    <: Chores status [<] HANDLED\n" ++
            "    >: Chores status [>] PLANNED\n" ++
            "    ~: Chores status [~] ASSIGNED\n" ++
            "    -: Chores status [-] CANCELED\n" ++
            "Developed by Geert Fannes\n";
        return msg;
    }
};
