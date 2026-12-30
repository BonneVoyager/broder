//! The only privileged page routes. Website routing must never confer this privilege.
const std = @import("std");
pub const Page = enum { settings, history, extensions, bookmarks };
pub fn url(page: Page) [:0]const u8 {
    return switch (page) {
        .settings => "origami://settings/",
        .history => "origami://history/",
        .extensions => "origami://extensions/",
        .bookmarks => "origami://bookmarks/",
    };
}
pub fn classify(value: []const u8) ?Page {
    inline for (.{ Page.settings, Page.history, Page.extensions, Page.bookmarks }) |page| {
        if (std.mem.eql(u8, value, url(page))) return page;
    }
    return null;
}
test "internal routes require exact canonical documents" {
    try std.testing.expectEqual(Page.settings, classify("origami://settings/").?);
    try std.testing.expectEqual(Page.history, classify("origami://history/").?);
    try std.testing.expectEqual(Page.extensions, classify("origami://extensions/").?);
    try std.testing.expectEqual(Page.bookmarks, classify("origami://bookmarks/").?);
    for ([_][]const u8{ "origami://extensions/?id=x", "origami://extensions/evil", "origami://settings", "origami://SETTINGS/", "origami://settings.evil/", "origami://settings/?x", "origami://settings/#x", "origami://settings/%2e%2e/", "origami://user@settings/", "origami://settings:80/", "https://settings/" }) |value| try std.testing.expect(classify(value) == null);
}
