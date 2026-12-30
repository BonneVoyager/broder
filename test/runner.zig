//! Test runner supporting runtime `--filter=` and `--shard=k/N` selection
//! without recompiling the test binary, plus optional `ORIGAMI_TEST_TIMINGS`.
const builtin = @import("builtin");
const std = @import("std");
const Io = std.Io;
const testing = std.testing;
const panic = std.debug.panic;

pub const std_options: std.Options = .{
    .logFn = log,
};

var log_err_count: usize = 0;
var fba_buffer: [16384]u8 = undefined;
var fba: std.heap.FixedBufferAllocator = .init(&fba_buffer);
var stdin_buffer: [4096]u8 = undefined;
var stdout_buffer: [4096]u8 = undefined;
var stdin_reader: Io.File.Reader = undefined;
var stdout_writer: Io.File.Writer = undefined;
const runner_io: Io = Io.Threaded.global_single_threaded.io();

const Options = struct {
    listen: bool = false,
    filters: []const []const u8 = &.{},
    shard_index: usize = 0,
    shard_count: usize = 1,
    timings_path: ?[]const u8 = null,
};

pub fn main(init: std.process.Init.Minimal) void {
    @disableInstrumentation();
    const arena = fba.allocator();
    const args = init.args.toSlice(arena) catch |err| panic("unable to parse args: {t}", .{err});
    var filters_buf: [32][]const u8 = undefined;
    var filters_len: usize = 0;
    var opts: Options = .{
        .timings_path = init.environ.getPosix("ORIGAMI_TEST_TIMINGS"),
    };

    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--listen=-")) {
            opts.listen = true;
        } else if (std.mem.startsWith(u8, arg, "--seed=")) {
            testing.random_seed = std.fmt.parseUnsigned(u32, arg["--seed=".len..], 0) catch
                @panic("invalid --seed");
        } else if (std.mem.startsWith(u8, arg, "--cache-dir")) {
            // Accepted for compatibility with std.Build.Step.Run.
        } else if (std.mem.startsWith(u8, arg, "--filter=")) {
            if (filters_len >= filters_buf.len) @panic("too many --filter arguments");
            filters_buf[filters_len] = arg["--filter=".len..];
            filters_len += 1;
        } else if (std.mem.startsWith(u8, arg, "--shard=")) {
            const spec = arg["--shard=".len..];
            const slash = std.mem.indexOfScalar(u8, spec, '/') orelse @panic("invalid --shard (expected k/N)");
            opts.shard_index = std.fmt.parseUnsigned(usize, spec[0..slash], 10) catch @panic("invalid --shard index");
            opts.shard_count = std.fmt.parseUnsigned(usize, spec[slash + 1 ..], 10) catch @panic("invalid --shard count");
            if (opts.shard_count == 0 or opts.shard_index >= opts.shard_count) @panic("out-of-range --shard");
        } else if (std.mem.startsWith(u8, arg, "--timings=")) {
            opts.timings_path = arg["--timings=".len..];
        } else {
            panic("unrecognized argument: {s}", .{arg});
        }
    }
    opts.filters = filters_buf[0..filters_len];

    var selected_list: std.ArrayList(u32) = .empty;
    var match_index: usize = 0;
    for (builtin.test_functions, 0..) |test_fn, idx| {
        if (!matchesFilters(test_fn.name, opts.filters)) continue;
        defer match_index += 1;
        if (match_index % opts.shard_count != opts.shard_index) continue;
        selected_list.append(std.heap.page_allocator, @intCast(idx)) catch @panic("OOM");
    }
    const selected = selected_list.items;

    if (opts.listen) {
        mainServer(init, selected, opts) catch |err| panic("test runner server failure: {t}", .{err});
    } else {
        mainTerminal(init, selected, opts);
    }
}

fn matchesFilters(name: []const u8, filters: []const []const u8) bool {
    if (filters.len == 0) return true;
    for (filters) |f| {
        if (std.mem.indexOf(u8, name, f) != null) return true;
    }
    return false;
}

fn recordTiming(opts: Options, ns: u64, name: []const u8) void {
    const path = opts.timings_path orelse return;
    const file = Io.Dir.cwd().createFile(runner_io, path, .{ .truncate = false }) catch return;
    defer file.close(runner_io);
    const end = file.length(runner_io) catch return;
    var line_buf: [1024]u8 = undefined;
    const line = std.fmt.bufPrint(&line_buf, "{d}.{d:0>3}\t{d}/{d}\t{s}\n", .{
        ns / std.time.ns_per_ms,
        (ns % std.time.ns_per_ms) / std.time.ns_per_us,
        opts.shard_index,
        opts.shard_count,
        name,
    }) catch return;
    file.writePositionalAll(runner_io, line, end) catch {};
}

fn mainServer(init: std.process.Init.Minimal, selected: []const u32, opts: Options) !void {
    @disableInstrumentation();
    stdin_reader = .initStreaming(.stdin(), runner_io, &stdin_buffer);
    stdout_writer = .initStreaming(.stdout(), runner_io, &stdout_buffer);
    var server: std.zig.Server = .{
        .in = &stdin_reader.interface,
        .out = &stdout_writer.interface,
    };
    try server.serveStringMessage(.zig_version, builtin.zig_version_string);

    while (true) {
        const hdr = try server.receiveMessage();
        switch (hdr.tag) {
            .exit => std.process.exit(0),
            .query_test_metadata => {
                const gpa = std.heap.page_allocator;
                var string_bytes: std.ArrayList(u8) = .empty;
                defer string_bytes.deinit(gpa);
                try string_bytes.append(gpa, 0);

                const names = try gpa.alloc(u32, selected.len);
                defer gpa.free(names);
                const expected_panic_msgs = try gpa.alloc(u32, selected.len);
                defer gpa.free(expected_panic_msgs);

                for (selected, names, expected_panic_msgs) |fn_idx, *name, *expected_panic_msg| {
                    const test_fn = builtin.test_functions[fn_idx];
                    name.* = @intCast(string_bytes.items.len);
                    try string_bytes.ensureUnusedCapacity(gpa, test_fn.name.len + 1);
                    string_bytes.appendSliceAssumeCapacity(test_fn.name);
                    string_bytes.appendAssumeCapacity(0);
                    expected_panic_msg.* = 0;
                }

                try server.serveTestMetadata(.{
                    .names = names,
                    .expected_panic_msgs = expected_panic_msgs,
                    .string_bytes = string_bytes.items,
                });
            },
            .run_test => {
                testing.environ = init.environ;
                testing.allocator_instance = .init(std.heap.page_allocator, .{
                    .canary = 0xc3a701ba,
                    .check_write_after_free = true,
                });
                testing.io_instance = .init(testing.allocator, .{
                    .argv0 = .init(init.args),
                    .environ = init.environ,
                });
                log_err_count = 0;
                const index = try server.receiveBody_u32();
                const test_fn = builtin.test_functions[selected[index]];

                try server.serveStringMessage(.test_started, &.{});
                const started = Io.Timestamp.now(runner_io, .awake);

                const TestResults = std.zig.Server.Message.TestResults;
                const status: TestResults.Status = if (test_fn.func()) |_|
                    .pass
                else |err| switch (err) {
                    error.SkipZigTest => .skip,
                    else => s: {
                        if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
                        break :s .fail;
                    },
                };
                const elapsed_ns: u64 = @intCast(@max(0, started.untilNow(runner_io, .awake).nanoseconds));
                recordTiming(opts, elapsed_ns, test_fn.name);

                testing.io_instance.deinit();
                const leak_count = testing.allocator_instance.deinit();
                try server.serveTestResults(.{
                    .index = index,
                    .flags = .{
                        .status = status,
                        .fuzz = false,
                        .log_err_count = std.math.lossyCast(@FieldType(TestResults.Flags, "log_err_count"), log_err_count),
                        .leak_count = std.math.lossyCast(@FieldType(TestResults.Flags, "leak_count"), leak_count),
                    },
                });
            },
            else => {
                std.debug.print("unsupported message: {x}\n", .{@backingInt(hdr.tag)});
                std.process.exit(1);
            },
        }
    }
}

fn mainTerminal(init: std.process.Init.Minimal, selected: []const u32, opts: Options) void {
    @disableInstrumentation();
    var ok_count: usize = 0;
    var skip_count: usize = 0;
    var fail_count: usize = 0;
    var leaks: usize = 0;

    for (selected, 0..) |fn_idx, i| {
        const test_fn = builtin.test_functions[fn_idx];
        testing.allocator_instance = .init(std.heap.page_allocator, .{
            .canary = 0xc3a701ba,
            .check_write_after_free = true,
        });
        testing.io_instance = .init(testing.allocator, .{
            .argv0 = .init(init.args),
            .environ = init.environ,
        });
        defer {
            testing.io_instance.deinit();
            if (testing.allocator_instance.deinit() != 0) leaks += 1;
        }
        testing.log_level = .warn;
        testing.environ = init.environ;

        std.debug.print("{d}/{d} {s}...", .{ i + 1, selected.len, test_fn.name });
        const started = Io.Timestamp.now(runner_io, .awake);
        if (test_fn.func()) |_| {
            ok_count += 1;
            const elapsed_ns: u64 = @intCast(@max(0, started.untilNow(runner_io, .awake).nanoseconds));
            recordTiming(opts, elapsed_ns, test_fn.name);
            std.debug.print("OK ({d}ms)\n", .{elapsed_ns / std.time.ns_per_ms});
        } else |err| switch (err) {
            error.SkipZigTest => {
                skip_count += 1;
                std.debug.print("SKIP\n", .{});
            },
            else => {
                fail_count += 1;
                std.debug.print("FAIL ({t})\n", .{err});
                if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            },
        }
    }
    if (ok_count == selected.len) {
        std.debug.print("All {d} tests passed.\n", .{ok_count});
    } else {
        std.debug.print("{d} passed; {d} skipped; {d} failed.\n", .{ ok_count, skip_count, fail_count });
    }
    if (leaks != 0 or log_err_count != 0 or fail_count != 0) std.process.exit(1);
}

pub fn log(
    comptime message_level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    @disableInstrumentation();
    if (@backingInt(message_level) <= @backingInt(std.log.Level.err)) log_err_count +|= 1;
    if (@backingInt(message_level) <= @backingInt(testing.log_level)) {
        std.debug.print("[" ++ @tagName(scope) ++ "] (" ++ @tagName(message_level) ++ "): " ++ format ++ "\n", args);
    }
}
