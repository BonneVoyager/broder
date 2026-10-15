const std = @import("std");
pub const std_options: std.Options = .{ .enable_segfault_handler = false };
extern "c" fn puts([*:0]const u8) c_int;

pub fn main() void {
    _ = puts("Native ARM64 Zig startup and Mach-O loading passed");
}
