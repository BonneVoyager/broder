extern "c" fn exit(c_int) noreturn;
extern "c" fn puts([*:0]const u8) c_int;

fn mask(input: *const [16]u8, threshold: u8) u16 {
    const bytes: @Vector(16, u8) = input.*;
    const selected = bytes >= @as(@Vector(16, u8), @splat(threshold));
    if (@reduce(.And, selected)) return 0xffff;
    if (!@reduce(.Or, selected)) return 0;
    return @bitCast(selected);
}

fn lanes(input: *const [16]u8, amount: u8, index: usize) u8 {
    const bytes: @Vector(16, u8) = input.*;
    const shifted = bytes +% @as(@Vector(16, u8), @splat(amount));
    const reverse = @shuffle(u8, shifted, undefined, [16]i32{ 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0 });
    const result: [16]u8 = reverse;
    return result[index];
}

fn roundTrip(value: @Vector(16, u8)) @Vector(16, u8) {
    return value +% @as(@Vector(16, u8), @splat(1));
}

pub export fn main() c_int {
    const bytes = [16]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 128, 129, 130, 131, 252, 253, 254, 255 };
    if (mask(&bytes, 128) != 0xff00) exit(41);
    if (mask(&bytes, 0) != 0xffff) exit(42);
    const zeroes: [16]u8 = @splat(0);
    if (mask(&zeroes, 1) != 0) exit(43);
    for (0..16) |index| if (lanes(&bytes, 3, index) != bytes[15 - index] +% 3) exit(44);
    const result: [16]u8 = roundTrip(bytes);
    for (result, bytes) |actual, original| if (actual != original +% 1) exit(45);
    _ = puts("Vector comparisons, packed masks, reductions, splats, arithmetic, and shuffles passed");
    return 0;
}
