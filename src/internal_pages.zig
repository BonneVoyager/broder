//! The only privileged page routes. Website routing must never confer this privilege.
const std = @import("std");
pub const Page = enum { settings, history, extensions, bookmarks };
pub fn url(page: Page) [:0]const u8 {
    return switch (page) {
        .settings => "broder://settings/",
        .history => "broder://history/",
        .extensions => "broder://extensions/",
        .bookmarks => "broder://bookmarks/",
    };
}
pub fn classify(value: []const u8) ?Page {
    inline for (.{ Page.settings, Page.history, Page.extensions, Page.bookmarks }) |page| {
        if (std.mem.eql(u8, value, url(page))) return page;
    }
    return null;
}
test "internal routes require exact canonical documents" {
    try std.testing.expectEqual(Page.settings, classify("broder://settings/").?);
    try std.testing.expectEqual(Page.history, classify("broder://history/").?);
    try std.testing.expectEqual(Page.extensions, classify("broder://extensions/").?);
    try std.testing.expectEqual(Page.bookmarks, classify("broder://bookmarks/").?);
    for ([_][]const u8{ "broder://extensions/?id=x", "broder://extensions/evil", "broder://settings", "broder://SETTINGS/", "broder://settings.evil/", "broder://settings/?x", "broder://settings/#x", "broder://settings/%2e%2e/", "broder://user@settings/", "broder://settings:80/", "https://settings/" }) |value| try std.testing.expect(classify(value) == null);
}
