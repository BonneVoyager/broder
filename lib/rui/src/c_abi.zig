//! The C ABI every native renderer binds to. Zig exports the symbols directly,
//! so there is no header to keep in sync.
const protocol = @import("protocol.zig");
const Runtime = @import("runtime.zig").Runtime;

pub export fn rui_protocol_version() callconv(.c) u32 {
    return protocol.version;
}

/// Returns the commands the renderer has not applied yet and marks them taken.
/// The bytes stay readable until the next call that writes to the runtime.
pub export fn rui_take_updates(runtime: *Runtime, len: *usize) callconv(.c) [*]const u8 {
    const bytes = runtime.takeUpdates();
    len.* = bytes.len;
    return bytes.ptr;
}

/// `call(context)` runs whenever a finished transaction leaves updates to take.
pub export fn rui_set_commit_callback(runtime: *Runtime, context: ?*anyopaque, call: ?*const fn (?*anyopaque) callconv(.c) void) callconv(.c) void {
    runtime.on_commit = if (call) |function| .{ .context = context, .call = function } else null;
}

pub export fn rui_dispatch(runtime: *Runtime, action: u64, data: ?[*]const u8, len: usize) callconv(.c) void {
    runtime.dispatch(@fromBackingInt(action), if (data) |bytes| bytes[0..len] else &.{});
}

pub export fn rui_set_signal_bool(runtime: *Runtime, signal: u64, value: bool) callconv(.c) void {
    runtime.setExternal(@fromBackingInt(signal), .{ .bool = value });
}

pub export fn rui_set_signal_i64(runtime: *Runtime, signal: u64, value: i64) callconv(.c) void {
    runtime.setExternal(@fromBackingInt(signal), .{ .i64 = value });
}

pub export fn rui_set_signal_f64(runtime: *Runtime, signal: u64, value: f64) callconv(.c) void {
    runtime.setExternal(@fromBackingInt(signal), .{ .f64 = value });
}

pub export fn rui_set_signal_string(runtime: *Runtime, signal: u64, data: ?[*]const u8, len: usize) callconv(.c) void {
    runtime.setExternal(@fromBackingInt(signal), .{ .string = if (data) |bytes| bytes[0..len] else &.{} });
}

pub export fn rui_set_signal_bytes(runtime: *Runtime, signal: u64, data: ?[*]const u8, len: usize) callconv(.c) void {
    runtime.setExternal(@fromBackingInt(signal), .{ .bytes = if (data) |bytes| bytes[0..len] else &.{} });
}
