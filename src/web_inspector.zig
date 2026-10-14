//! Checked WebKit SPI, matching the former Swift WebInspector implementation.
const o = @import("objc.zig");
const send = o.send;

pub fn configure(preferences: o.Id) bool {
    if (!responds(preferences, "_setDeveloperExtrasEnabled:")) return false;
    send(preferences, "_setDeveloperExtrasEnabled:", void, .{true});
    return true;
}

pub fn configureWindow(web: o.Id, delegate: o.Id) bool {
    if (!responds(web, "_setInspectorAttachmentView:")) return false;
    if (get(web)) |inspector| {
        if (responds(inspector, "setDelegate:")) send(inspector, "setDelegate:", void, .{delegate});
    }
    if (responds(web, "_inspectorAttachmentView")) {
        const current = send(web, "_inspectorAttachmentView", o.Id, .{});
        const frame = send(current, "frame", o.Rect, .{});
        if (send(current, "isHidden", bool, .{}) and frame.size.width == 0 and frame.size.height == 0) return true;
    }
    // A hidden, empty attachment view keeps WebKit's inspector in its own
    // floating window, without shrinking or reparenting the tab viewport.
    const attachment = o.new("NSView");
    defer o.release(attachment);
    send(attachment, "setHidden:", void, .{true});
    send(web, "_setInspectorAttachmentView:", void, .{attachment});
    return true;
}

pub fn get(web: o.Id) o.Id {
    if (!responds(web, "_inspector")) return null;
    const inspector = send(web, "_inspector", o.Id, .{});
    if (!responds(inspector, "show") or !responds(inspector, "close")) return null;
    return inspector;
}

pub fn available(web: o.Id) bool {
    const preferences = send(send(web, "configuration", o.Id, .{}), "preferences", o.Id, .{});
    return responds(preferences, "_setDeveloperExtrasEnabled:") and responds(web, "_setInspectorAttachmentView:") and get(web) != null;
}

pub fn show(web: o.Id, delegate: o.Id) bool {
    const preferences = send(send(web, "configuration", o.Id, .{}), "preferences", o.Id, .{});
    if (!configure(preferences) or !configureWindow(web, delegate)) return false;
    const inspector = get(web) orelse return false;
    send(inspector, "show", void, .{});
    return true;
}

pub fn close(web: o.Id) void {
    if (get(web)) |inspector| {
        if (responds(inspector, "setDelegate:")) send(inspector, "setDelegate:", void, .{@as(o.Id, null)});
        send(inspector, "close", void, .{});
    }
}

fn responds(object: o.Id, comptime selector: [*:0]const u8) bool {
    return send(object, "respondsToSelector:", bool, .{o.sel(selector)});
}
