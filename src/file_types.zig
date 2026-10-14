//! Translate WebKit's HTML accept hints into native macOS picker filters.
const std = @import("std");
const o = @import("objc.zig");
const send = o.send;

pub fn configure(panel: o.Id, parameters: o.Id, directories: bool) void {
    // NSOpenPanel may be reused; a previous upload's filter must never leak.
    send(panel, "setAllowedContentTypes:", void, .{send(o.cls("NSArray"), "array", o.Id, .{})});
    if (directories) return;
    const types = o.new("NSMutableArray");
    defer o.release(types);
    // These guarded WebKit getters expose the input's original accept tokens.
    inline for (.{ "_acceptedFileExtensions", "_acceptedMIMETypes" }, 0..) |selector, kind| {
        if (send(parameters, "respondsToSelector:", bool, .{o.sel(selector)})) {
            const tokens = send(parameters, selector, o.Id, .{});
            for (0..send(tokens, "count", usize, .{})) |index| {
                const token = send(tokens, "objectAtIndex:", o.Id, .{index});
                const text = o.text(token);
                const type_ = if (kind == 0)
                    send(o.cls("UTType"), "typeWithFilenameExtension:", o.Id, .{o.string(std.mem.trim(u8, text, "."))})
                else blk: {
                    const group: ?[]const u8 = if (std.ascii.eqlIgnoreCase(text, "image/*")) "public.image" else if (std.ascii.eqlIgnoreCase(text, "audio/*")) "public.audio" else if (std.ascii.eqlIgnoreCase(text, "video/*")) "public.movie" else null;
                    if (group) |identifier| break :blk send(o.cls("UTType"), "typeWithIdentifier:", o.Id, .{o.string(identifier)});
                    if (std.mem.eql(u8, text, "*/*")) return;
                    const mime = send(o.cls("UTType"), "typeWithMIMEType:", o.Id, .{token});
                    // Unknown MIME types have no filename mapping. Leave the
                    // picker usable instead of filtering out every file.
                    break :blk if (send(mime, "isDeclared", bool, .{})) mime else null;
                };
                if (type_ != null and !send(types, "containsObject:", bool, .{type_})) send(types, "addObject:", void, .{type_});
            }
        }
    }
    if (send(types, "count", usize, .{}) > 0) send(panel, "setAllowedContentTypes:", void, .{types});
}
