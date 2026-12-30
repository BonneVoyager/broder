//! CTAP largeBlob uses bounded raw RFC 1951 DEFLATE through system zlib.
const std = @import("std");
extern "c" fn origami_blob_bound(usize) usize;
extern "c" fn origami_blob_compress([*]const u8, usize, [*]u8, *usize) bool;
extern "c" fn origami_blob_decompress([*]const u8, usize, [*]u8, usize, usize) bool;
const limit = 1_048_576;
pub fn decompress(a: std.mem.Allocator, input: []const u8, size: u64) ![]const u8 {
    if (size > limit or input.len > limit) return error.InvalidBlob;
    const out = try a.alloc(u8, @intCast(size + 1));
    if (!origami_blob_decompress(input.ptr, input.len, out.ptr, out.len, @intCast(size))) return error.InvalidBlob;
    return out[0..@intCast(size)];
}
pub fn compress(a: std.mem.Allocator, input: []const u8) ![]const u8 {
    if (input.len > limit) return error.InvalidBlob;
    const out = try a.alloc(u8, origami_blob_bound(input.len));
    var len = out.len;
    if (!origami_blob_compress(input.ptr, input.len, out.ptr, &len)) return error.InvalidBlob;
    return out[0..len];
}
