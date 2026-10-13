const std = @import("std");
const o = @import("objc.zig");
const Id = o.Id;

/// Borrowed NSURL, with Foundation's escaping, Unicode and filesystem semantics.
pub fn resolve(input: []const u8) Id {
    const whitespace = o.send(o.cls("NSCharacterSet"), "whitespaceAndNewlineCharacterSet", Id, .{});
    const trimmed = o.send(o.string(input), "stringByTrimmingCharactersInSet:", Id, .{whitespace});
    const text = o.text(trimmed);
    if (text.len == 0) return null;
    if (std.mem.eql(u8, text, "about:blank")) return url(text);
    if (std.mem.startsWith(u8, text, "/") or std.mem.startsWith(u8, text, "~/")) {
        return o.send(o.cls("NSURL"), "fileURLWithPath:", Id, .{o.send(trimmed, "stringByExpandingTildeInPath", Id, .{})});
    }
    if (std.mem.indexOf(u8, text, "://") != null) {
        const candidate = url(text);
        const scheme = o.text(o.send(o.send(candidate, "scheme", Id, .{}), "lowercaseString", Id, .{}));
        if (std.mem.eql(u8, scheme, "file") or ((std.mem.eql(u8, scheme, "http") or std.mem.eql(u8, scheme, "https")) and o.text(o.send(candidate, "host", Id, .{})).len > 0)) return candidate;
    }
    const host = text[0 .. std.mem.indexOfScalar(u8, text, '/') orelse text.len];
    const range = o.send(trimmed, "rangeOfCharacterFromSet:", o.Range, .{whitespace});
    const localhost = std.mem.eql(u8, host, "localhost") or std.mem.startsWith(u8, host, "localhost:");
    if (range.location == std.math.maxInt(isize) and std.mem.indexOf(u8, text, "://") == null and
        (std.mem.indexOfScalar(u8, host, '.') != null or localhost or std.mem.startsWith(u8, host, "[")))
    {
        const local = localhost or std.mem.startsWith(u8, host, "127.") or std.mem.startsWith(u8, host, "[::1]");
        const prefix = o.string(if (local) "http://" else "https://");
        const candidate = o.send(o.cls("NSURL"), "URLWithString:", Id, .{o.send(prefix, "stringByAppendingString:", Id, .{trimmed})});
        if (o.send(candidate, "host", Id, .{}) != null) return candidate;
    }
    const components = o.send(o.cls("NSURLComponents"), "componentsWithString:", Id, .{o.string("https://duckduckgo.com/")});
    const item = o.send(o.cls("NSURLQueryItem"), "queryItemWithName:value:", Id, .{ o.string("q"), trimmed });
    o.send(components, "setQueryItems:", void, .{o.send(o.cls("NSArray"), "arrayWithObject:", Id, .{item})});
    return o.send(components, "URL", Id, .{});
}
pub fn url(text: []const u8) Id {
    return o.send(o.cls("NSURL"), "URLWithString:", Id, .{o.string(text)});
}
pub fn absolute(value: Id) []const u8 {
    return o.text(o.send(value, "absoluteString", Id, .{}));
}
pub fn origin(value: Id) Id {
    const scheme = o.send(o.send(value, "scheme", Id, .{}), "lowercaseString", Id, .{});
    const s = o.text(scheme);
    if (!std.mem.eql(u8, s, "http") and !std.mem.eql(u8, s, "https")) return null;
    const host = o.text(o.send(o.send(value, "host", Id, .{}), "lowercaseString", Id, .{}));
    if (host.len == 0) return null;
    const port = o.send(o.send(value, "port", Id, .{}), "integerValue", isize, .{});
    const standard = port == 0 or (port == 80 and std.mem.eql(u8, s, "http")) or (port == 443 and std.mem.eql(u8, s, "https"));
    var buf: [4096]u8 = undefined;
    const ipv6 = std.mem.indexOfScalar(u8, host, ':') != null and !std.mem.startsWith(u8, host, "[");
    const base = std.fmt.bufPrint(&buf, "{s}://{s}{s}{s}", .{ s, if (ipv6) "[" else "", host, if (ipv6) "]" else "" }) catch return null;
    if (standard) return o.string(base);
    const suffix = std.fmt.bufPrint(buf[base.len..], ":{d}", .{port}) catch return null;
    return o.string(buf[0 .. base.len + suffix.len]);
}
pub fn secure(value: Id) bool {
    const scheme = o.text(o.send(value, "scheme", Id, .{}));
    const host = o.text(o.send(o.send(value, "host", Id, .{}), "lowercaseString", Id, .{}));
    return host.len > 0 and (std.ascii.eqlIgnoreCase(scheme, "https") or (std.ascii.eqlIgnoreCase(scheme, "http") and
        (std.mem.eql(u8, host, "localhost") or std.mem.endsWith(u8, host, ".localhost") or std.mem.eql(u8, host, "127.0.0.1") or std.mem.eql(u8, host, "::1"))));
}

test "addressesAndSearch" {
    const p = o.pool();
    defer o.release(p);
    const cases = .{
        .{ "  example.com/path  ", "https://example.com/path" },
        .{ "localhost:8080/test", "http://localhost:8080/test" },
        .{ "127.0.0.1:8000", "http://127.0.0.1:8000" },
        .{ "[::1]:8000", "http://[::1]:8000" },
        .{ "https://example.com/a?x=1&y=2", "https://example.com/a?x=1&y=2" },
        .{ "/tmp/test.html", "file:///tmp/test.html" },
        .{ "about:blank", "about:blank" },
    };
    inline for (cases) |c| try std.testing.expectEqualStrings(c[1], absolute(resolve(c[0])));
    try std.testing.expect(resolve("  \n") == null);
    try std.testing.expectEqualStrings("https", o.text(o.send(resolve("javascript:alert(1)"), "scheme", Id, .{})));
    const search = resolve("swift & webkit");
    const components = o.send(o.cls("NSURLComponents"), "componentsWithURL:resolvingAgainstBaseURL:", Id, .{ search, false });
    const items = o.send(components, "queryItems", Id, .{});
    try std.testing.expectEqualStrings("swift & webkit", o.text(o.send(o.send(items, "firstObject", Id, .{}), "value", Id, .{})));
}
test "origins normalize ports case and IPv6; insecure origins stay denied" {
    const p = o.pool();
    defer o.release(p);
    try std.testing.expectEqualStrings("https://example.com", o.text(origin(url("https://Example.COM:443/a"))));
    try std.testing.expectEqualStrings("http://[::1]:8080", o.text(origin(url("http://[::1]:8080/a"))));
    try std.testing.expect(secure(url("https://example.com")));
    try std.testing.expect(secure(url("http://sub.localhost")));
    try std.testing.expect(!secure(url("http://example.com")));
    try std.testing.expect(origin(url("file:///tmp/a")) == null);
}
