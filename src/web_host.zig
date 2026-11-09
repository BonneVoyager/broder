//! Website-only WebKit setup. Privileged internal documents use internal_bridge
//! and never pass through this configuration or receive these website hooks.
const o = @import("objc.zig");
const adblock = @import("adblock.zig");
const inspector = @import("web_inspector.zig");
const passkeys = @import("passkeys.zig");
extern "c" var NSURLErrorDomain: o.Id;
extern "c" var NSURLErrorFailingURLErrorKey: o.Id;
extern "c" var NSURLErrorFailingURLStringErrorKey: o.Id;
extern "c" fn broder_geolocation_configure(o.Id) void;

/// Keep a failed redirect's destination attached to WebKit's error document,
/// instead of displaying the previous page under the attempted address.
pub fn showFailure(web: o.Id, failure: o.Id) bool {
    if (failure == null) return false;
    const code = o.send(failure, "code", isize, .{});
    const domain = o.send(failure, "domain", o.Id, .{});
    if (code == -999 and o.send(domain, "isEqualToString:", bool, .{NSURLErrorDomain})) return false; // NSURLErrorCancelled
    if (code == 102 and o.send(domain, "isEqualToString:", bool, .{o.string("WebKitErrorDomain")})) return false; // Frame load interrupted by download/policy.
    const info = o.send(failure, "userInfo", o.Id, .{});
    var url = o.send(info, "objectForKey:", o.Id, .{NSURLErrorFailingURLErrorKey});
    if (url == null) {
        const text = o.send(info, "objectForKey:", o.Id, .{NSURLErrorFailingURLStringErrorKey});
        if (text == null) return false;
        url = o.send(o.cls("NSURL"), "URLWithString:", o.Id, .{text});
    }
    const scheme = o.send(url, "scheme", o.Id, .{});
    if (!o.send(scheme, "isEqualToString:", bool, .{o.string("http")}) and !o.send(scheme, "isEqualToString:", bool, .{o.string("https")})) return false;
    const selector = o.sel("_loadAlternateHTMLString:baseURL:forUnreachableURL:");
    if (!o.send(web, "respondsToSelector:", bool, .{selector})) return false;
    var message = o.send(failure, "localizedDescription", o.Id, .{});
    inline for (.{ .{ "&", "&amp;" }, .{ "<", "&lt;" }, .{ ">", "&gt;" } }) |replacement| {
        message = o.send(message, "stringByReplacingOccurrencesOfString:withString:", o.Id, .{ o.string(replacement[0]), o.string(replacement[1]) });
    }
    const prefix = o.string(
        "<!doctype html><meta charset=utf-8>" ++
            "<meta http-equiv=Content-Security-Policy content=\"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'\">" ++
            "<title>Unable to open this page</title>" ++
            "<style>:root{color-scheme:light dark}body{font:16px system-ui;max-width:38em;margin:12vh auto;padding:24px}h1{font-size:24px}p{line-height:1.6}</style>" ++
            "<h1>Unable to open this page</h1><p>",
    );
    const html = o.send(o.send(prefix, "stringByAppendingString:", o.Id, .{message}), "stringByAppendingString:", o.Id, .{o.string("</p><p>Check the connection and reload to try again.</p>")});
    o.send(web, "_loadAlternateHTMLString:baseURL:forUnreachableURL:", void, .{ html, url, url });
    return true;
}

pub fn configure(config: o.Id, website_data: o.Id, blocker: ?*adblock.Blocker) void {
    broder_geolocation_configure(config);
    o.send(config, "_setMediaCaptureEnabled:", void, .{true});
    if (website_data != null) o.send(config, "setWebsiteDataStore:", void, .{website_data});
    const preferences = o.send(config, "preferences", o.Id, .{});
    // Capture unsolicited requests in our UI delegate so the source tab can
    // offer an explicit open action. The delegate blocks before allocating UI.
    o.send(preferences, "setJavaScriptCanOpenWindowsAutomatically:", void, .{true});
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
