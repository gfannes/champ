const std = @import("std");
const builtin = @import("builtin");

const rubr = @import("rubr.zig");

const tkn = @import("tkn.zig");
const mero = @import("mero.zig");
const cfg = @import("cfg.zig");

const Lsp = @import("app/lsp.zig").Lsp;
const Search = @import("app/search.zig");
const Export = @import("app/export.zig");
const Plan = @import("app/plan.zig");
const Check = @import("app/check.zig");
const Perf = @import("app/perf.zig");
const Test = @import("app/test.zig");
const Wbs = @import("app/wbs.zig");

pub const Error = error{
    UnknownFileType,
    ModeNotSet,
    NotImplemented,
    CouldNotLoadConfig,
    ExpectedForest,
};

// Holds all the data that should not be moved anymore
pub const App = struct {
    const Self = @This();
    const FBA = std.heap.FixedBufferAllocator;

    env_inst: rubr.Env.Instance = .{},
    env: rubr.Env = undefined,

    buffer: [1024]u8 = undefined,
    stdoutw: std.Io.File.Writer = undefined,
    witf: *std.Io.Writer = undefined,

    // gpa: 1075ms
    // fba: 640ms
    maybe_fba: ?FBA = null,

    cli_args: cfg.cli.Args = undefined,

    config_loader: ?cfg.file.Loader = null,
    config: cfg.file.Config = .{},

    maybe_forest: ?mero.Forest = null,

    // Instance should not be moved after init()
    pub fn init(self: *Self, os_init: std.process.Init) !void {
        self.env_inst.environ = os_init.minimal.environ;
        self.env_inst.init();
        self.env = self.env_inst.env();

        self.stdoutw = std.Io.File.stdout().writer(self.env.io, &self.buffer);
        self.witf = &self.stdoutw.interface;

        self.cli_args = .{ .env = self.env };
        try self.cli_args.init(os_init.minimal.args);
    }
    pub fn deinit(self: *Self) void {
        if (self.maybe_forest) |*forest|
            forest.deinit();

        self.cli_args.deinit();

        if (self.maybe_fba) |fba|
            self.env.a.free(fba.buffer);

        {
            const duration_ms = @divTrunc(self.env.duration_ns(), 1_000_000);
            self.witf.print("Duration: {}ms\n", .{duration_ms}) catch {};
        }
        self.env_inst.deinit();
    }

    pub fn parseOptions(self: *Self) !void {
        self.cli_args.parse() catch |err| {
            std.debug.print("{}\n", .{err});
            self.cli_args.print_help = true;
        };
        self.env_inst.log.setLevel(self.cli_args.verbose);

        if (self.cli_args.logfile) |logfile| {
            try self.env_inst.log.toFile(logfile, .{});
        } else if (self.cli_args.mode == .Lsp) {
            try self.env_inst.log.toStderr();
        }
    }

    pub fn loadConfig(self: *Self) !bool {
        self.config_loader = cfg.file.Loader{ .env = self.env, .cli_args = &self.cli_args };
        const cfg_loader = &self.config_loader.?;

        const config_path = try self.cli_args.configPath();
        const filename = config_path.path();
        const ret = cfg_loader.loadFromFile(filename, .Config) catch |err| {
            std.log.err("Could not open '{s}': {}", .{ filename, err });
            return err;
        };

        if (ret)
            std.log.info("Loaded config from '{s}'", .{config_path.path()});

        self.config = cfg_loader.config orelse return Error.CouldNotLoadConfig;

        return ret;
    }

    pub fn run(self: *Self) !void {
        if (self.cli_args.print_help) {
            std.debug.print("{s}", .{self.cli_args.help()});
        } else if (self.cli_args.mode) |mode| {
            switch (mode) {
                cfg.cli.Mode.Lsp => {
                    var obj = Lsp{
                        .env = self.env,
                        .config = &self.config,
                        .cli_args = &self.cli_args,
                    };
                    try obj.init();
                    defer obj.deinit();
                    try obj.call();
                },
                cfg.cli.Mode.Search => {
                    const forest = try self.loadForest();

                    var obj = Search{
                        .env = self.env,
                        .config = &self.config,
                        .forest = forest,
                    };
                    defer obj.deinit();

                    try obj.call(self.cli_args.extra.items, !self.cli_args.reverse);
                    try obj.show(self.cli_args.details > 0);
                },
                cfg.cli.Mode.Export => {
                    const forest = try self.loadForest();

                    var obj = Export{
                        .env = self.env,
                        .config = &self.config,
                        .cli_args = &self.cli_args,
                        .forest = forest,
                    };
                    defer obj.deinit();

                    try obj.call(self.cli_args.extra.items);
                },
                cfg.cli.Mode.Plan => {
                    const forest = try self.loadForest();

                    var obj = Plan{
                        .env = self.env,
                        .config = &self.config,
                        .forest = forest,
                    };
                    defer obj.deinit();

                    try obj.call(self.cli_args.max_order, self.cli_args.extra.items, !self.cli_args.reverse);
                    try obj.show(self.cli_args.all, self.cli_args.details > 0);
                },
                cfg.cli.Mode.Order => {
                    const forest = try self.loadForest();
                    const orders = forest.direct_orders.items;
                    std.sort.block(mero.Forest.DirectOrder, orders, @as(*const mero.Forest, forest), mero.Forest.directOrderLessThan);
                    var entries = std.mem.reverseIterator(orders);
                    while (entries.next()) |order| {
                        try self.env.stdout.print("{s}:{}: {s}\n", .{ order.filepath, order.row + 1, order.tag });
                    }
                    if (self.cli_args.open)
                        try self.openOrderFiles(orders);
                },
                cfg.cli.Mode.Check => {
                    const forest = try self.loadForest();

                    var obj = Check{
                        .env = self.env,
                        .config = &self.config,
                        .forest = forest,
                    };
                    defer obj.deinit();

                    try obj.call(self.cli_args.extra.items, self.cli_args.details);
                    try obj.show();
                },
                cfg.cli.Mode.Perf => {
                    var obj = Perf{
                        .env = self.env,
                        .config = &self.config,
                        .cli_args = &self.cli_args,
                    };
                    try obj.call();
                },
                cfg.cli.Mode.Wbs => {
                    const forest = try self.loadForest();
                    var obj = Wbs{
                        .env = self.env,
                        .config = &self.config,
                        .forest = forest,
                    };
                    try obj.init();
                    defer obj.deinit();
                    try obj.call();
                },
                cfg.cli.Mode.Test => {
                    var obj = Test{
                        .env = self.env,
                        .config = &self.config,
                    };
                    try obj.init();
                    defer obj.deinit();
                    try obj.call();
                },
            }
        } else return Error.ModeNotSet;
    }

    fn openOrderFiles(self: *Self, orders: []const mero.Forest.DirectOrder) !void {
        var arena = std.heap.ArenaAllocator.init(self.env.a);
        defer arena.deinit();
        const a = arena.allocator();

        var seen: std.StringHashMapUnmanaged(void) = .empty;
        var args: std.ArrayList([]const u8) = .empty;
        try args.append(a, "hx");

        const limit = self.cli_args.number orelse orders.len;
        for (orders) |order| {
            if (seen.count() == limit)
                break;
            const canonical = std.Io.Dir.realPathFileAbsoluteAlloc(self.env.io, order.filepath, a) catch |err| switch (err) {
                error.OutOfMemory, error.Canceled => return err,
                else => order.filepath,
            };
            const entry = try seen.getOrPut(a, canonical);
            if (entry.found_existing)
                continue;
            try args.append(a, try std.fmt.allocPrint(a, "{s}:{}", .{ order.filepath, order.row + 1 }));
        }
        if (args.items.len == 1)
            return;

        try self.env.stdout.flush();
        var editor = try std.process.spawn(self.env.io, .{ .argv = args.items });
        defer editor.kill(self.env.io);
        if (!(try editor.wait(self.env.io)).success())
            return error.EditorFailed;
    }

    fn loadForest(self: *Self) !*mero.Forest {
        if (self.maybe_forest) |*forest|
            return forest;

        self.maybe_forest = mero.Forest{ .env = self.env };

        var forest = if (self.maybe_forest) |*ptr| ptr else return error.ExpectedForest;
        try forest.init();
        try forest.load(&self.config);

        return forest;
    }
};
