//! Small Foundation JSON helpers. Returned containers are autoreleased; inserted
//! strings are copied by NSString and therefore never borrow SQLite row memory.
const std = @import("std");
const o = @import("objc.zig");
const Id = o.Id;
extern "c" fn CFGetTypeID(Id) usize;
extern "c" fn CFBooleanGetTypeID() usize;
pub fn object() Id {
    return o.send(o.cls("NSMutableDictionary"), "dictionary", Id, .{});
}
pub fn array() Id {
    return o.send(o.cls("NSMutableArray"), "array", Id, .{});
}
pub fn set(obj: Id, key: []const u8, value: Id) void {
    o.send(obj, "setObject:forKey:", void, .{ value orelse nullValue().?, o.string(key) });
}
pub fn add(list: Id, value: Id) void {
    o.send(list, "addObject:", void, .{value});
}
pub fn get(obj: Id, key: []const u8) Id {
    return if (is(obj, "NSDictionary")) o.send(obj, "objectForKey:", Id, .{o.string(key)}) else null;
}
pub fn nullValue() Id {
    return o.send(o.cls("NSNull"), "null", Id, .{});
}
pub fn boolean(value: bool) Id {
    return o.send(o.cls("NSNumber"), "numberWithBool:", Id, .{value});
}
pub fn number(value: f64) Id {
    return o.send(o.cls("NSNumber"), "numberWithDouble:", Id, .{value});
}
pub fn is(value: Id, class: [*:0]const u8) bool {
    return value != null and o.send(value, "isKindOfClass:", bool, .{o.cls(class)});
}
pub fn string(value: Id) ![]const u8 {
    if (!is(value, "NSString")) return error.InvalidParameters;
    const length = o.send(value, "lengthOfBytesUsingEncoding:", usize, .{@as(usize, 4)});
    const bytes = o.send(value, "UTF8String", ?[*]const u8, .{}) orelse return error.InvalidParameters;
    const text = bytes[0..length];
    if (std.mem.indexOfScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) return error.InvalidParameters;
    return text;
}
pub fn numeric(value: Id) !f64 {
    if (!is(value, "NSNumber") or CFGetTypeID(value) == CFBooleanGetTypeID()) return error.InvalidParameters;
    const n = o.send(value, "doubleValue", f64, .{});
    if (!std.math.isFinite(n)) return error.InvalidParameters;
    return n;
}
pub fn boolValue(value: Id) !bool {
    if (value == null or CFGetTypeID(value) != CFBooleanGetTypeID()) return error.InvalidParameters;
    return o.send(value, "boolValue", bool, .{});
}
pub fn keys(obj: Id, expected: []const []const u8) !void {
    if (!is(obj, "NSDictionary") or o.send(obj, "count", usize, .{}) != expected.len) return error.InvalidParameters;
    for (expected) |key| if (get(obj, key) == null) return error.InvalidParameters;
}
