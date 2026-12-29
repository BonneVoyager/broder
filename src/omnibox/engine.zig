const o = @import("../objc.zig");

pub const Engine = enum {
    duckduckgo,
    brave,
    kagi,
    ecosia,
    google,
    duckai,

    pub fn target(self: Engine) Target {
        return switch (self) {
            .duckduckgo => .{ .name = "DuckDuckGo", .endpoint = "https://duckduckgo.com/" },
            .brave => .{ .name = "Brave Search", .endpoint = "https://search.brave.com/search" },
            .kagi => .{ .name = "Kagi", .endpoint = "https://kagi.com/search" },
            .ecosia => .{ .name = "Ecosia", .endpoint = "https://www.ecosia.org/search" },
            .google => .{ .name = "Google", .endpoint = "https://www.google.com/search" },
            // A chat rather than a results page. Duck.ai ignores a one-word `q`
            // unless `bang` is set, and only sends it when `prompt` is 1.
            .duckai => .{ .name = "Duck.ai", .endpoint = "https://duck.ai/chat", .fixed = &.{ .{ "bang", "true" }, .{ "prompt", "1" } } },
        };
    }
};

pub const Target = struct {
    name: []const u8,
    endpoint: []const u8,
    parameter: []const u8 = "q",
    /// Parameters the service needs after the query, whatever is asked.
    fixed: []const [2][]const u8 = &.{},

    pub fn url(self: Target, query: o.Id) o.Id {
        const components = o.send(o.cls("NSURLComponents"), "componentsWithString:", o.Id, .{o.string(self.endpoint)});
        const item = o.send(o.cls("NSURLQueryItem"), "queryItemWithName:value:", o.Id, .{ o.string(self.parameter), query });
        const items = o.send(o.cls("NSMutableArray"), "arrayWithObject:", o.Id, .{item});
        for (self.fixed) |pair| o.send(items, "addObject:", void, .{o.send(o.cls("NSURLQueryItem"), "queryItemWithName:value:", o.Id, .{ o.string(pair[0]), o.string(pair[1]) })});
        o.send(components, "setQueryItems:", void, .{items});
        // Form-style search endpoints decode a literal plus as a space.
        const encoded = o.send(components, "percentEncodedQuery", o.Id, .{});
        o.send(components, "setPercentEncodedQuery:", void, .{o.send(encoded, "stringByReplacingOccurrencesOfString:withString:", o.Id, .{ o.string("+"), o.string("%2B") })});
        return o.send(components, "URL", o.Id, .{});
    }
};
