const std = @import("std");
const o = @import("objc.zig");
const Id = o.Id;

pub const Destination = struct {
    url: Id,
    text: []const u8,
    kind: enum { navigation, search },
    force_search: bool = false,
};

/// Borrowed NSURL, with Foundation's escaping, Unicode and filesystem semantics.
pub fn resolve(input: []const u8) Id {
    return if (interpret(input)) |destination| destination.url else null;
}

/// Keeps intent separate from the destination host; all returned values are borrowed.
pub fn interpret(input: []const u8) ?Destination {
    const whitespace = o.send(o.cls("NSCharacterSet"), "whitespaceAndNewlineCharacterSet", Id, .{});
    var trimmed = o.send(o.string(input), "stringByTrimmingCharactersInSet:", Id, .{whitespace});
    var text = o.text(trimmed);
    if (text.len == 0) return null;
    // An explicit search escape hatch for otherwise URL-shaped queries.
    const force_search = text[0] == '?';
    if (force_search) {
        trimmed = o.send(o.string(text[1..]), "stringByTrimmingCharactersInSet:", Id, .{whitespace});
        text = o.text(trimmed);
        if (text.len == 0) return null;
    } else if (navigation(text, trimmed, whitespace)) |candidate| {
        return .{ .url = loopback(candidate), .text = text, .kind = .navigation };
    }
    const components = o.send(o.cls("NSURLComponents"), "componentsWithString:", Id, .{o.string("https://duckduckgo.com/")});
    const item = o.send(o.cls("NSURLQueryItem"), "queryItemWithName:value:", Id, .{ o.string("q"), trimmed });
    o.send(components, "setQueryItems:", void, .{o.send(o.cls("NSArray"), "arrayWithObject:", Id, .{item})});
    return .{ .url = o.send(components, "URL", Id, .{}), .text = text, .kind = .search, .force_search = force_search };
}

fn navigation(text: []const u8, trimmed: Id, whitespace: Id) Id {
    inline for (.{ "settings", "history", "extensions" }) |page| {
        if (std.mem.eql(u8, text, "broder://" ++ page) or std.mem.eql(u8, text, "broder://" ++ page ++ "/")) return url("broder://" ++ page ++ "/");
    }
    if (std.ascii.eqlIgnoreCase(text, "about:blank")) return url("about:blank");
    if (std.mem.startsWith(u8, text, "/") or std.mem.startsWith(u8, text, "~/")) {
        return o.send(o.cls("NSURL"), "fileURLWithPath:", Id, .{o.send(trimmed, "stringByExpandingTildeInPath", Id, .{})});
    }
    if (std.mem.indexOf(u8, text, "://") != null) {
        const candidate = url(text);
        const scheme = o.text(o.send(o.send(candidate, "scheme", Id, .{}), "lowercaseString", Id, .{}));
        if (std.mem.eql(u8, scheme, "file") or ((std.mem.eql(u8, scheme, "http") or std.mem.eql(u8, scheme, "https")) and o.text(o.send(candidate, "host", Id, .{})).len > 0)) return candidate;
        return null;
    }
    const range = o.send(trimmed, "rangeOfCharacterFromSet:", o.Range, .{whitespace});
    if (range.location != std.math.maxInt(isize)) return null;
    for (text) |c| if (std.ascii.isControl(c)) return null;

    // Only the authority can establish a host. Dots in a path, query or fragment
    // are not evidence of navigation, and bare email addresses are searches.
    const authority = text[0 .. std.mem.indexOfAny(u8, text, "/?#") orelse text.len];
    if (authority.len == 0 or std.mem.indexOfAny(u8, authority, "@\\%") != null) return null;
    const host_end = if (authority[0] == '[')
        (std.mem.indexOfScalar(u8, authority, ']') orelse return null) + 1
    else
        std.mem.indexOfScalar(u8, authority, ':') orelse authority.len;
    const has_port = host_end < authority.len;
    if (has_port) {
        if (authority[host_end] != ':') return null;
        const port = authority[host_end + 1 ..];
        if (port.len == 0) return null;
        for (port) |c| if (!std.ascii.isDigit(c)) return null;
        _ = std.fmt.parseInt(u16, port, 10) catch return null;
    }
    const candidate = o.send(o.cls("NSURL"), "URLWithString:", Id, .{o.send(o.string("https://"), "stringByAppendingString:", Id, .{trimmed})});
    // Foundation converts internationalized domains to ASCII before validation.
    const host = o.text(o.send(candidate, "host", Id, .{}));
    if (host.len == 0) return null;
    const local = if (std.Io.net.IpAddress.parseLiteral(authority)) |ip| switch (ip) {
        .ip4 => |ip4| ip4.bytes[0] == 127 or std.mem.allEqual(u8, &ip4.bytes, 0),
        .ip6 => |ip6| std.mem.eql(u8, &ip6.bytes, &std.Io.net.Ip6Address.loopback(0).bytes) or std.mem.allEqual(u8, &ip6.bytes, 0),
    } else |_| local: {
        if (!plausibleHostname(host, has_port)) return null;
        const name = std.mem.trimEnd(u8, host, ".");
        break :local std.ascii.eqlIgnoreCase(name, "localhost") or std.ascii.endsWithIgnoreCase(name, ".localhost") or std.mem.indexOfScalar(u8, name, '.') == null;
    };
    if (!local) return candidate;
    return o.send(o.cls("NSURL"), "URLWithString:", Id, .{o.send(o.string("http://"), "stringByAppendingString:", Id, .{trimmed})});
}

fn plausibleHostname(host: []const u8, has_port: bool) bool {
    // One final dot is valid on a qualified name, but "word." is punctuation.
    const rooted = std.mem.endsWith(u8, host, ".");
    const name = host[0 .. host.len - @intFromBool(rooted)];
    if (name.len == 0 or name.len > 253) return false;
    var labels = std.mem.splitScalar(u8, name, '.');
    var suffix: []const u8 = "";
    while (labels.next()) |label| {
        if (label.len == 0 or label.len > 63 or label[0] == '-' or label[label.len - 1] == '-') return false;
        for (label) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return false;
        suffix = label;
    }
    if (suffix.len == name.len) {
        if (rooted) return false;
        if (std.ascii.eqlIgnoreCase(name, "localhost")) return true;
        if (!has_port) return false;
        for (name) |c| if (std.ascii.isAlphabetic(c)) return true;
        return false;
    }
    // Avoid treating decimals and version numbers as hosts. Do not maintain a
    // partial TLD allowlist: private and internationalized domains work too.
    if (std.ascii.startsWithIgnoreCase(suffix, "xn--")) return suffix.len > 4;
    if (suffix.len < 2) return false;
    for (suffix) |c| if (!std.ascii.isAlphabetic(c)) return false;
    return true;
}
extern "c" fn inet_aton([*:0]const u8, *u32) c_int;

/// WebKit refuses every load of the unspecified address (0.0.0.0, [::]) so
/// pages cannot reach local services through it. Like Chrome, an address the
/// user typed or opened from another app still reaches the local server: the
/// OS would route it to loopback anyway. Page-initiated loads stay blocked.
pub fn loopback(value: Id) Id {
    const scheme = o.text(o.send(value, "scheme", Id, .{}));
    if (!std.ascii.eqlIgnoreCase(scheme, "http") and !std.ascii.eqlIgnoreCase(scheme, "https")) return value;
    const components = o.send(o.cls("NSURLComponents"), "componentsWithURL:resolvingAgainstBaseURL:", Id, .{ value, false });
    if (components == null) return value;
    const host = o.text(o.send(value, "host", Id, .{}));
    var buffer: [64]u8 = undefined;
    const replacement = if (std.Io.net.Ip6Address.parse(host, 0)) |ip6|
        (if (std.mem.allEqual(u8, &ip6.bytes, 0)) "[::1]" else return value)
    else |_| ipv4: {
        // WebKit's URL parser reads "0", "0x0" and "0.0" as 0.0.0.0, as inet_aton does.
        const name = std.mem.trimEnd(u8, host, ".");
        if (name.len == 0 or name.len >= buffer.len) return value;
        @memcpy(buffer[0..name.len], name);
        buffer[name.len] = 0;
        var address: u32 = undefined;
        if (inet_aton(buffer[0..name.len :0], &address) == 0 or address != 0) return value;
        break :ipv4 "127.0.0.1";
    };
    const string = o.send(components, "string", Id, .{});
    const range = o.send(components, "rangeOfHost", o.Range, .{});
    if (range.location == std.math.maxInt(isize)) return value;
    const rewritten = o.send(string, "stringByReplacingCharactersInRange:withString:", Id, .{ range, o.string(replacement) });
    return o.send(o.cls("NSURL"), "URLWithString:", Id, .{rewritten}) orelse value;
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
test "address heuristics search ambiguous text without losing punctuation" {
    const p = o.pool();
    defer o.release(p);
    const queries = [_][]const u8{
        "immiseration.",      "immiseration...",           "hello!",       "what?",             "e.g.",                "3.14",                    "1.2.3",             "v1.2.3",
        "user@example.com",   "user:password@example.com", "example.com,", "example.com!",      "\"example.com\"",     ".com",                    "example..com",      "example.com..",
        "-example.com",       "example-.com",              "example.c",    "example.c0m",       "example_com",         "example_com.test",        "example.com:",      "example.com:abc",
        "example.com:65536",  "example.com:+80",           "localhost:",   "localhost:nope",    "localhost:8080:90",   "256.1.2.3",               "127.1",             "[word]",
        "[::1",               "[::gg]",                    "[::1]extra",   "[::1]:65536",       "word/path.com",       "word?site=example.com",   "word#example.com",  "two words.com",
        "example.com\tquery", "example.com\u{a0}query",    "foo\\bar.com", "java%20script.com", "javascript:alert(1)", "mailto:user@example.com", "ftp://example.com", "https://",
        "C++ & C#",           "100%",
        "猫。",
    };
    for (queries) |query| {
        const destination = interpret(query).?;
        errdefer std.debug.print("misclassified search: {s}\n", .{query});
        try std.testing.expectEqual(.search, destination.kind);
        try std.testing.expectEqualStrings(query, destination.text);
        try std.testing.expectEqualStrings("duckduckgo.com", o.text(o.send(destination.url, "host", Id, .{})));
        const components = o.send(o.cls("NSURLComponents"), "componentsWithURL:resolvingAgainstBaseURL:", Id, .{ destination.url, false });
        const items = o.send(components, "queryItems", Id, .{});
        try std.testing.expectEqual(@as(usize, 1), o.send(items, "count", usize, .{}));
        try std.testing.expectEqualStrings(query, o.text(o.send(o.send(items, "firstObject", Id, .{}), "value", Id, .{})));
    }
}

test "address heuristics preserve URLs local hosts IP literals and international domains" {
    const p = o.pool();
    defer o.release(p);
    const cases = [_][2][]const u8{
        .{ "example.com?x=1.2&y=3", "https://example.com?x=1.2&y=3" },
        .{ "example.com#section", "https://example.com#section" },
        .{ "example.com./path", "https://example.com./path" },
        .{ "my-site.example:8443/a", "https://my-site.example:8443/a" },
        .{ "example.technology", "https://example.technology" },
        .{ "bücher.de", "https://xn--bcher-kva.de" },
        .{ "例子.中国", "https://xn--fsqu00a.xn--fiqs8s" },
        .{ "localhost?x=1", "http://localhost?x=1" },
        .{ "LOCALHOST:3000#top", "http://LOCALHOST:3000#top" },
        .{ "app.localhost:3000/", "http://app.localhost:3000/" },
        .{ "devbox:3000/", "http://devbox:3000/" },
        .{ "127.0.0.2:8000", "http://127.0.0.2:8000" },
        .{ "192.168.1.1", "https://192.168.1.1" },
        .{ "127.example.com", "https://127.example.com" },
        .{ "[::1]?x=1", "http://[::1]?x=1" },
        .{ "[0:0:0:0:0:0:0:1]:8080", "http://[0:0:0:0:0:0:0:1]:8080" },
        .{ "[2001:db8::1]:443/path", "https://[2001:db8::1]:443/path" },
        .{ "http://intranet/", "http://intranet/" },
        .{ "http://immiseration./", "http://immiseration./" },
        .{ "https://example.com/a b", "https://example.com/a%20b" },
        .{ "file:///tmp/a%20b.html", "file:///tmp/a%20b.html" },
        .{ "duckduckgo.com", "https://duckduckgo.com" },
        .{ "https://duckduckgo.com/?q=hello", "https://duckduckgo.com/?q=hello" },
    };
    for (cases) |c| {
        const destination = interpret(c[0]).?;
        errdefer std.debug.print("misclassified address: {s}\n", .{c[0]});
        try std.testing.expectEqual(.navigation, destination.kind);
        try std.testing.expectEqualStrings(c[1], absolute(destination.url));
    }
}

test "address heuristics support explicit search and trim surrounding Unicode whitespace" {
    const p = o.pool();
    defer o.release(p);
    const cases = [_][2][]const u8{
        .{ "? example.com", "example.com" },
        .{ "?https://example.com", "https://example.com" },
        .{ "? /tmp/file.html", "/tmp/file.html" },
        .{ " \u{a0}? C++ & C# \u{2003}", "C++ & C#" },
    };
    for (cases) |c| {
        const destination = interpret(c[0]).?;
        try std.testing.expectEqual(.search, destination.kind);
        try std.testing.expect(destination.force_search);
        try std.testing.expectEqualStrings(c[1], destination.text);
        const components = o.send(o.cls("NSURLComponents"), "componentsWithURL:resolvingAgainstBaseURL:", Id, .{ destination.url, false });
        const items = o.send(components, "queryItems", Id, .{});
        try std.testing.expectEqualStrings(c[1], o.text(o.send(o.send(items, "firstObject", Id, .{}), "value", Id, .{})));
    }
    try std.testing.expectEqualStrings("immiseration.", interpret(" \u{a0}immiseration.\u{2003}\n").?.text);
    try std.testing.expect(interpret(" \u{a0}? \n") == null);
}

test "unspecified addresses the user opens reach loopback" {
    const p = o.pool();
    defer o.release(p);
    const typed = [_][2][]const u8{
        .{ "0.0.0.0:4010", "http://127.0.0.1:4010" },
        .{ "0.0.0.0:4010/app?x=1#top", "http://127.0.0.1:4010/app?x=1#top" },
        .{ "[::]:4010/", "http://[::1]:4010/" },
        .{ "http://0.0.0.0:4010/", "http://127.0.0.1:4010/" },
        .{ "https://0.0.0.0/", "https://127.0.0.1/" },
        .{ "http://0:4010/", "http://127.0.0.1:4010/" },
        .{ "http://[0:0:0:0:0:0:0:0]:80/a", "http://[::1]:80/a" },
        .{ "http://user@0.0.0.0:1/", "http://user@127.0.0.1:1/" },
    };
    for (typed) |c| {
        errdefer std.debug.print("unspecified address: {s}\n", .{c[0]});
        const destination = interpret(c[0]).?;
        try std.testing.expectEqual(.navigation, destination.kind);
        try std.testing.expectEqualStrings(c[1], absolute(destination.url));
    }
    for ([_][]const u8{ "http://0.0.0.1/", "http://10.0.0.0/", "http://[::2]/", "http://example.com/0.0.0.0", "file:///0.0.0.0", "http://0.example/" }) |text|
        try std.testing.expectEqualStrings(text, absolute(loopback(url(text))));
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

test "trusted address input canonicalizes only known internal pages" {
    const pool = o.pool();
    defer o.release(pool);
    try std.testing.expectEqualStrings("broder://settings/", absolute(resolve("broder://settings")));
    try std.testing.expectEqualStrings("broder://history/", absolute(resolve("broder://history/")));
    try std.testing.expectEqualStrings("broder://extensions/", absolute(resolve("broder://extensions")));
    for ([_][]const u8{ "broder://settings/evil", "broder://user@settings/", "broder://settings.evil/", "broder://settings/?profile=regular" }) |input|
        try std.testing.expectEqual(.search, interpret(input).?.kind);
}
