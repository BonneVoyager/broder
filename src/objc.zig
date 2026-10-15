//! Direct, explicitly typed Objective-C dispatch, following zwift's runtime bridge.
//! Objects returned by alloc/init/copy are owned. Other returns are borrowed.
const std = @import("std");
const builtin = @import("builtin");
pub const Id = ?*anyopaque;
pub const Sel = *opaque {};
pub const Point = extern struct { x: f64 = 0, y: f64 = 0 };
pub const Size = extern struct { width: f64 = 0, height: f64 = 0 };
pub const Rect = extern struct { origin: Point = .{}, size: Size = .{} };
pub const Range = extern struct { location: usize, length: usize };
pub extern "c" fn objc_getClass([*:0]const u8) Id;
pub extern "c" fn sel_registerName([*:0]const u8) Sel;
extern "c" fn objc_msgSend() void;
extern "c" fn objc_msgSend_stret() void;
extern "c" fn objc_msgSendSuper() void;
pub fn superVoidNoArgs(target: Id, class: [*:0]const u8, selector: [*:0]const u8) void {
    const Super = extern struct { object: Id, superclass: Id };
    var info = Super{ .object = target, .superclass = cls(class) };
    const f: *const fn (*Super, Sel) callconv(.c) void = @ptrCast(&objc_msgSendSuper);
    f(&info, sel(selector));
}
pub fn superVoid(target: Id, class: [*:0]const u8, selector: [*:0]const u8, argument: Id) void {
    const Super = extern struct { object: Id, superclass: Id };
    var info = Super{ .object = target, .superclass = cls(class) };
    const f: *const fn (*Super, Sel, Id) callconv(.c) void = @ptrCast(&objc_msgSendSuper);
    f(&info, sel(selector), argument);
}
pub fn superBool(target: Id, class: [*:0]const u8, selector: [*:0]const u8, argument: Id) bool {
    const Super = extern struct { object: Id, superclass: Id };
    var info = Super{ .object = target, .superclass = cls(class) };
    const f: *const fn (*Super, Sel, Id) callconv(.c) bool = @ptrCast(&objc_msgSendSuper);
    return f(&info, sel(selector), argument);
}
pub extern "c" fn objc_allocateClassPair(Id, [*:0]const u8, usize) Id;
pub extern "c" fn objc_registerClassPair(Id) void;
extern "c" fn class_addMethod(Id, Sel, *const anyopaque, [*:0]const u8) bool;

pub fn rect(x: f64, y: f64, w: f64, h: f64) Rect {
    return .{ .origin = .{ .x = x, .y = y }, .size = .{ .width = w, .height = h } };
}
pub fn cls(name: [*:0]const u8) Id {
    return objc_getClass(name) orelse @panic("Missing Objective-C class");
}
pub fn sel(name: [*:0]const u8) Sel {
    return sel_registerName(name);
}
pub fn method(class: Id, name: [*:0]const u8, implementation: anytype, encoding: [*:0]const u8) void {
    if (!class_addMethod(class, sel(name), @ptrCast(implementation), encoding)) @panic("Cannot register Objective-C method");
}
pub fn send(target: Id, comptime name: [*:0]const u8, comptime R: type, args: anytype) R {
    // Explicit function signatures also work on Zig versions without @Type reification.
    const F = switch (args.len) {
        0 => *const fn (Id, Sel) callconv(.c) R,
        1 => *const fn (Id, Sel, @TypeOf(args[0])) callconv(.c) R,
        2 => *const fn (Id, Sel, @TypeOf(args[0]), @TypeOf(args[1])) callconv(.c) R,
        3 => *const fn (Id, Sel, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2])) callconv(.c) R,
        4 => *const fn (Id, Sel, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3])) callconv(.c) R,
        5 => *const fn (Id, Sel, @TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3]), @TypeOf(args[4])) callconv(.c) R,
        else => @compileError("Unsupported Objective-C argument count"),
    };
    const uses_stret = builtin.cpu.arch == .x86_64 and @typeInfo(R) == .@"struct" and @sizeOf(R) > 16;
    const f: F = @ptrCast(if (uses_stret) &objc_msgSend_stret else &objc_msgSend);
    return @call(.auto, f, .{ target, sel(name) } ++ args);
}
pub fn new(name: [*:0]const u8) Id {
    return send(send(cls(name), "alloc", Id, .{}), "init", Id, .{});
}
pub fn release(value: Id) void {
    send(value, "release", void, .{});
}
pub fn retain(value: Id) Id {
    return send(value, "retain", Id, .{});
}
pub fn string(bytes: []const u8) Id {
    const result = send(send(cls("NSString"), "alloc", Id, .{}), "initWithBytes:length:encoding:", Id, .{ bytes.ptr, bytes.len, @as(usize, 4) });
    return send(result, "autorelease", Id, .{});
}
pub fn text(value: Id) []const u8 {
    const ptr = send(value, "UTF8String", ?[*:0]const u8, .{}) orelse return "";
    return std.mem.span(ptr);
}
pub fn pool() Id {
    return new("NSAutoreleasePool");
}

test "NSString respects slice length and Unicode; geometry ABI" {
    const p = pool();
    defer release(p);
    const s = "Café suffix";
    try std.testing.expectEqualStrings("Café", text(string(s[0..5])));
    const view = send(send(cls("NSView"), "alloc", Id, .{}), "initWithFrame:", Id, .{rect(12, 24, 680, 480)});
    defer release(view);
    try std.testing.expectEqual(rect(12, 24, 680, 480), send(view, "frame", Rect, .{}));
}
