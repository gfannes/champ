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
    EditRequiresCheckPlanOrSearch,
    ExpectedReportFilename,
    OutputRequiresCheckPlanSearchOrExport,
    UnsupportedReportExtension,
};

pub const ReportFormat = enum { naft, md, html };

pub const Mode = enum {
    Search,
    Lsp,
    Plan,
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
    edit: bool = false,
    report_filename: ?[]const u8 = null,
    report_format: ReportFormat = .naft,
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
            } else if (arg.is("-o", "--output")) {
                const filename = (self.args.pop() orelse return error.ExpectedReportFilename).arg;
                if (std.mem.startsWith(u8, filename, "-"))
                    return error.ExpectedReportFilename;
                self.output = filename;
            } else if (arg.is("-e", "--edit")) {
                self.edit = true;
            } else if (arg.is("-n", "--number")) {
                const count = self.args.pop() orelse return error.ExpectedNumber;
                self.number = try count.as(usize);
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
        if (self.edit and self.mode != .Check and self.mode != .Plan and self.mode != .Search)
            return error.EditRequiresCheckPlanOrSearch;
        if (self.output) |filename| {
            switch (self.mode orelse return error.OutputRequiresCheckPlanSearchOrExport) {
                .Export => {},
                .Check, .Plan, .Search => |mode| {
                    const extension = std.fs.path.extension(filename);
                    if (extension.len == 0) return error.UnsupportedReportExtension;
                    const format = if (mode != .Check and std.mem.eql(u8, extension, ".txt"))
                        .md
                    else
                        std.meta.stringToEnum(ReportFormat, extension[1..]) orelse return error.UnsupportedReportExtension;
                    if (mode != .Check and format == .html) return error.UnsupportedReportExtension;
                    self.report_filename = filename;
                    self.report_format = format;
                },
                else => return error.OutputRequiresCheckPlanSearchOrExport,
            }
        }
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
            "    -e  --edit           Open check issues or matching plan/search files in Helix\n" ++
            "    -o  --output FILE    Write results to FILE (plan/search: .md/.txt/.naft, check: .naft/.md/.html)\n" ++
            "    -n  --number COUNT   Limit the number of issues or files opened\n" ++
            "    -o  --output DIR     Output directory for export\n" ++
            "    -r  --reverse        Show highest-priority results first\n" ++
            "    -a  --all        Show all\n" ++
            "    -d  --details        Details, more than one can be specified\n" ++
            "  Commands:\n" ++
            "    lsp                  Lsp server\n" ++
            "    se/search            Search\n" ++
            "    ex/export            Export\n" ++
            "    pl/plan              Plan\n" ++
            "    ch/check             Check [mero|amp|defs]\n" ++
            "    perf                 Performance tests\n" ++
            "    wbs                  Work breakdown structure\n" ++
            "    test                 Test\n" ++
            "  Query:\n" ++
            "    Plan default        Todo, Go, WIP, Question, Blocked\n" ++
            "    Search default      Include nodes with and without a status\n" ++
            "    \\ * / ? ! > < -     Todo, Go, WIP, Question, Blocked, Forward, Planned, Canceled\n" ++
            "    [x] [i] [@]         Done, Info, Assigned\n" ++
            "    .                   Nodes with any status\n" ++
            "    ~                   Nodes without a status\n" ++
            "    [^][~][:]PATH       Path mask, optionally direct-ancestor-only (^), fuzzy (~), or absolute (:)\n" ++
            "    #ORDER =WBS @WORKER $COST DATE\n" ++
            "Developed by Geert Fannes\n";
        return msg;
    }
};
