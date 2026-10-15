// Run with the native ARM64 backend; no std.testing runner is needed.
const Block = struct { slice: [:null]const ?[*:0]const u8 };
const Twelve = extern struct { bytes: [12]u8 };
const Payload = union(enum) { bytes: [24]u8, number: u64 };
const Point = extern struct { x: f64, y: f64 };
const Rect = extern struct { origin: Point, size: Point };
var global_slice: []const u8 = "alpha";

extern "c" fn exit(c_int) noreturn;
extern "c" fn puts([*:0]const u8) c_int;
extern "c" fn check_c_twelve(Twelve) c_int;
extern "c" fn change_c_rect(Rect) Rect;

fn checkBlock(block: Block) void {
    if (block.slice.len != 2 or block.slice[0].?[0] != 'a' or block.slice[2] != null) exit(10);
}

fn checkTwelve(value: Twelve) void {
    for (value.bytes, 0..) |byte, i| if (byte != i + 1) exit(11);
}

fn stacked(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, padding: u64, value: Twelve) void {
    if (a + b + c + d + e + f + g + h + padding != 45) exit(15);
    checkTwelve(value);
}

fn stackedLarge(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, padding: u64, value: [24]u8) void {
    if (a + b + c + d + e + f + g + h + padding != 45) exit(51);
    for (value) |byte| if (byte != 42) exit(52);
}

fn copyPayload(destination: *Payload, source: Payload) void {
    destination.* = source;
}

fn acrossCall(value: [5]u8) [5]u8 {
    _ = puts("Checking five-byte values across a C call");
    return value;
}

fn checkGlobalSlice() void {
    if (global_slice.len != 5 or global_slice.ptr[0] != 'a') exit(18);
    global_slice = "beta";
}

fn checkRect(value: Rect) callconv(.c) void {
    if (value.origin.x != 12 or value.origin.y != 24 or value.size.x != 680 or value.size.y != 480) exit(12);
}

fn forward(args: anytype) void {
    const combined = .{@as(usize, 1)} ++ args;
    checkRect(combined[1]);
}

fn forwardRect(value: Rect) void {
    forward(.{value});
}

fn copyArray(comptime n: usize, input: *const [n]u8) [n]u8 {
    return input.*;
}

pub export fn main() c_int {
    inline for (.{ 32, 65, 512 }) |n| {
        var source_array: [n]u8 = undefined;
        for (&source_array, 0..) |*byte, i| byte.* = @truncate(i);
        const copied = copyArray(n, &source_array);
        for (copied, 0..) |byte, i| if (byte != @as(u8, @truncate(i))) exit(53);
    }
    checkGlobalSlice();
    if (global_slice.len != 4 or global_slice.ptr[0] != 'b') exit(19);
    const block = [_:null]?[*:0]const u8{ "alpha", "beta" };
    checkBlock(.{ .slice = &block });
    checkTwelve(.{ .bytes = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } });
    stacked(1, 2, 3, 4, 5, 6, 7, 8, 9, .{ .bytes = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } });
    stackedLarge(1, 2, 3, 4, 5, 6, 7, 8, 9, @splat(42));
    const five = acrossCall(.{ 1, 2, 3, 4, 5 });
    for (five, 0..) |byte, i| if (byte != i + 1) exit(16);
    if (check_c_twelve(.{ .bytes = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 } }) != 1) exit(17);
    const changed = change_c_rect(.{ .origin = .{ .x = 11, .y = 22 }, .size = .{ .x = 677, .y = 476 } });
    checkRect(changed);
    var source: Payload = .{ .bytes = undefined };
    for (&source.bytes, 0..) |*byte, i| byte.* = @intCast(i + 1);
    var destination: Payload = undefined;
    copyPayload(&destination, source);
    switch (destination) {
        .bytes => |bytes| for (bytes, 0..) |byte, i| {
            if (byte != i + 1) exit(13);
        },
        .number => exit(14),
    }
    forwardRect(.{ .origin = .{ .x = 12, .y = 24 }, .size = .{ .x = 680, .y = 480 } });
    _ = puts("ARM64 aggregate regressions passed");
    return 0;
}
