extern "c" fn exit(c_int) noreturn;
extern "c" fn puts([*:0]const u8) c_int;
const Record = struct { values: [24]u8, score: ?f64 };

fn copy(destination: *?Record, value: ?Record) void {
    destination.* = value;
}

fn minimum(previous: ?f64, value: f64) f64 {
    return @min(previous orelse 1000, value);
}

fn optionalMinimum(previous: ?f64, value: f64) ?f64 {
    return @min(previous orelse 1000, value);
}

fn equal(a: ?f64, b: ?f64) bool {
    return a == b;
}

pub export fn main() c_int {
    var record: ?Record = undefined;
    copy(&record, .{ .values = @splat(42), .score = 12.5 });
    if (record) |value| {
        for (value.values) |byte| if (byte != 42) exit(31);
        if (value.score.? != 12.5) exit(32);
    } else exit(33);
    copy(&record, null);
    if (record != null) exit(34);
    if (minimum(null, 20) != 20 or minimum(10, 20) != 10 or minimum(30, 20) != 20) exit(35);
    if (optionalMinimum(null, 20).? != 20 or optionalMinimum(10, 20).? != 10) exit(36);
    if (!equal(null, null) or equal(null, 1) or equal(1, null) or !equal(1.5, 1.5) or equal(1.5, 2.5)) exit(37);
    _ = puts("Optional aggregates and floating-point minimum passed");
    return 0;
}
