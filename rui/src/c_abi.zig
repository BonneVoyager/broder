//! Stable C ABI exported by Zig for native renderers (SwiftUI, Kotlin/JNI, Web).
const std = @import("std");
const ui = @import("root.zig");
const Runtime = ui.Runtime;

pub export fn rui_protocol_version() callconv(.c) u32 {
    return ui.protocol.version;
}

pub export fn rui_root(rt: ?*const Runtime) callconv(.c) u64 {
    const runtime = rt orelse return 0;
    return @intFromEnum(runtime.root());
}

pub export fn rui_pending_updates_size(rt: ?*const Runtime) callconv(.c) usize {
    const runtime = rt orelse return 0;
    return runtime.pendingUpdates().len;
}

pub export fn rui_read_updates(rt: ?*Runtime, buffer: ?[*]u8, capacity: usize) callconv(.c) usize {
    const runtime = rt orelse return 0;
    const pending = runtime.pendingUpdates();
    if (buffer == null or capacity == 0) return pending.len;
    return runtime.drainUpdates(buffer.?[0..capacity]);
}

pub export fn rui_dispatch(rt: ?*Runtime, action: u64, data: ?[*]const u8, len: usize) callconv(.c) void {
    const runtime = rt orelse return;
    const payload: []const u8 = if (data) |ptr| ptr[0..len] else &.{};
    runtime.dispatch(@enumFromInt(action), payload);
}

pub export fn rui_set_signal_bool(rt: ?*Runtime, signal: u64, value: bool) callconv(.c) void {
    const runtime = rt orelse return;
    runtime.setSignalExternal(@enumFromInt(signal), .{ .bool = value }) catch {};
}

pub export fn rui_set_signal_i64(rt: ?*Runtime, signal: u64, value: i64) callconv(.c) void {
    const runtime = rt orelse return;
    runtime.setSignalExternal(@enumFromInt(signal), .{ .i64 = value }) catch {};
}

pub export fn rui_set_signal_f64(rt: ?*Runtime, signal: u64, value: f64) callconv(.c) void {
    const runtime = rt orelse return;
    runtime.setSignalExternal(@enumFromInt(signal), .{ .f64 = value }) catch {};
}

pub export fn rui_set_signal_string(rt: ?*Runtime, signal: u64, data: ?[*]const u8, len: usize) callconv(.c) void {
    const runtime = rt orelse return;
    const slice: []const u8 = if (data) |ptr| ptr[0..len] else &.{};
    runtime.setSignalExternal(@enumFromInt(signal), .{ .string = slice }) catch {};
}

pub export fn rui_set_signal_bytes(rt: ?*Runtime, signal: u64, data: ?[*]const u8, len: usize) callconv(.c) void {
    const runtime = rt orelse return;
    const slice: []const u8 = if (data) |ptr| ptr[0..len] else &.{};
    runtime.setSignalExternal(@enumFromInt(signal), .{ .bytes = slice }) catch {};
}

pub export fn rui_release_node(rt: ?*Runtime, node: u64) callconv(.c) void {
    const runtime = rt orelse return;
    runtime.releaseNode(@enumFromInt(node));
}

pub export fn rui_destroy(rt: ?*Runtime) callconv(.c) void {
    const runtime = rt orelse return;
    runtime.destroy();
}
