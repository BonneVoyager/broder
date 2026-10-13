const objc = @import("objc.zig");
pub fn main() void {
    const pool = objc.pool();
    defer objc.release(pool);
    @import("app.zig").run();
}
