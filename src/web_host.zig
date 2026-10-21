//! Website-only WebKit setup. Privileged internal documents use internal_bridge
//! and never pass through this configuration or receive these website hooks.
const o = @import("objc.zig");
const adblock = @import("adblock.zig");
const inspector = @import("web_inspector.zig");
const passkeys = @import("passkeys.zig");
extern "c" fn broder_geolocation_configure(o.Id) void;
pub fn configure(config: o.Id, website_data: o.Id, blocker: ?*adblock.Blocker) void {
    broder_geolocation_configure(config);
    o.send(config, "_setMediaCaptureEnabled:", void, .{true});
    if (website_data != null) o.send(config, "setWebsiteDataStore:", void, .{website_data});
    const preferences = o.send(config, "preferences", o.Id, .{});
    o.send(preferences, "setElementFullscreenEnabled:", void, .{true});
    _ = inspector.configure(preferences);
    if (blocker) |b| b.apply(o.send(config, "userContentController", o.Id, .{}));
}
pub fn create(frame: o.Rect, config: o.Id, delegate: o.Id, private: bool, user_agent: o.Id) o.Id {
    const web = o.send(o.send(o.cls("BroderWebView"), "alloc", o.Id, .{}), "initWithFrame:configuration:", o.Id, .{ frame, config });
    _ = passkeys.register(web);
    _ = inspector.configureWindow(web, delegate);
    o.send(web, "setNavigationDelegate:", void, .{delegate});
    o.send(web, "setUIDelegate:", void, .{delegate});
    o.send(web, "setAllowsBackForwardNavigationGestures:", void, .{true});
    o.send(web, "setAllowsMagnification:", void, .{true});
    o.send(web, "setInspectable:", void, .{!private});
    o.send(web, "setCustomUserAgent:", void, .{user_agent});
    return web;
}
