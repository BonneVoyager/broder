//! Hover-preview ownership, tracking, timers and native panel presentation.
const drag = @import("tab_drag.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
const Id = o.Id;
const send = o.send;

var registered = false;
// AppKit's weak table prevents a preview owner from keeping a removed tab alive.
var owners: Id = null;

pub fn register() void {
    if (registered) return;
    registered = true;
    owners = o.retain(send(o.cls("NSHashTable"), "weakObjectsHashTable", Id, .{}));
    const class = o.cls("BroderTabButton");
    inline for (.{
        .{ "hideHoverPreview", &hide, "v@:" },
        .{ "showHoverPreview", &show, "v@:" },
        .{ "mouseEntered:", &entered, "v@:@" },
        .{ "mouseExited:", &dismiss, "v@:@" },
        .{ "dismissHoverPreview:", &dismiss, "v@:@" },
        .{ "updateTrackingAreas", &updateTracking, "v@:" },
        .{ "viewWillMoveToWindow:", &moveToWindow, "v@:@" },
    }) |entry| o.method(class, entry[0], entry[1], entry[2]);
}

fn owner() Id {
    return send(owners, "anyObject", Id, .{});
}

fn hide(button: Id, _: o.Sel) callconv(.c) void {
    send(o.cls("NSObject"), "cancelPreviousPerformRequestsWithTarget:selector:object:", void, .{ button, o.sel("showHoverPreview"), @as(Id, null) });
    if (owner() == button) send(owners, "removeAllObjects", void, .{});
    send(send(o.cls("NSNotificationCenter"), "defaultCenter", Id, .{}), "removeObserver:", void, .{button});
    const panel = send(button, "hoverOverlay", Id, .{});
    drag.broder_tab_overlay_hide(panel);
    send(button, "setHoverOverlay:", void, .{@as(Id, null)});
}

fn dismiss(button: Id, selector: o.Sel, _: Id) callconv(.c) void {
    hide(button, selector);
}

fn pointerIsOverTab(button: Id) bool {
    const window = send(button, "window", Id, .{});
    if (window == null or send(button, "isHiddenOrHasHiddenAncestor", bool, .{}) or !send(button, "isEnabled", bool, .{})) return false;
    const point = send(window, "mouseLocationOutsideOfEventStream", o.Point, .{});
    if (!drag.contains(send(button, "convertPoint:fromView:", o.Point, .{ point, @as(Id, null) }), send(button, "visibleRect", o.Rect, .{}))) return false;
    // A sticky selected tab or the command palette can cover a background tab.
    const root = send(window, "contentView", Id, .{});
    const parent = send(root, "superview", Id, .{});
    const hit = send(root, "hitTest:", Id, .{send(parent, "convertPoint:fromView:", o.Point, .{ point, @as(Id, null) })});
    return hit == button or send(hit, "isDescendantOf:", bool, .{button});
}

fn show(button: Id, selector: o.Sel) callconv(.c) void {
    const window = send(button, "window", Id, .{});
    const app = send(o.cls("NSApplication"), "sharedApplication", Id, .{});
    const image = send(button, "contentsPreview", Id, .{});
    if (owner() != button or !send(window, "isVisible", bool, .{}) or !send(window, "isKeyWindow", bool, .{}) or
        !send(app, "isActive", bool, .{}) or send(button, "dragImage", Id, .{}) != null or image == null or !pointerIsOverTab(button))
    {
        hide(button, selector);
        return;
    }
    if (send(button, "hoverOverlay", Id, .{}) != null) return;
    const tab = send(window, "convertRectToScreen:", o.Rect, .{send(button, "convertRect:toView:", o.Rect, .{ n.bounds(button), @as(Id, null) })});
    const screen = send(send(window, "screen", Id, .{}), "visibleFrame", o.Rect, .{});
    const frame = o.rect(
        @min(@max(tab.origin.x, screen.origin.x), screen.origin.x + screen.size.width - 320),
        @max(tab.origin.y - 226, screen.origin.y),
        320,
        220,
    );
    const panel = drag.broder_tab_overlay_create(frame, image, o.rect(0, 0, 320, 220));
    defer o.release(panel);
    send(panel, "setHasShadow:", void, .{true});
    send(panel, "setLevel:", void, .{@as(isize, 3)}); // NSFloatingWindowLevel
    send(button, "setHoverOverlay:", void, .{panel});
    send(window, "addChildWindow:ordered:", void, .{ panel, @as(isize, 1) });
    send(panel, "orderFront:", void, .{@as(Id, null)});
}

fn entered(button: Id, selector: o.Sel, _: Id) callconv(.c) void {
    if (send(button, "dragImage", Id, .{}) != null) return;
    if (owner()) |previous| hide(previous, selector);
    hide(button, selector);
    send(owners, "addObject:", void, .{button});
    const center = send(o.cls("NSNotificationCenter"), "defaultCenter", Id, .{});
    const window = send(button, "window", Id, .{});
    for ([_][]const u8{
        "NSWindowDidResignKeyNotification", "NSWindowWillCloseNotification", "NSWindowDidMiniaturizeNotification",
        "NSWindowWillMoveNotification",     "NSWindowDidResizeNotification",
    }) |name| {
        send(center, "addObserver:selector:name:object:", void, .{ button, o.sel("dismissHoverPreview:"), o.string(name), window });
    }
    send(center, "addObserver:selector:name:object:", void, .{ button, o.sel("dismissHoverPreview:"), o.string("NSApplicationWillResignActiveNotification"), send(o.cls("NSApplication"), "sharedApplication", Id, .{}) });
    const clip = send(send(button, "enclosingScrollView", Id, .{}), "contentView", Id, .{});
    if (clip != null) send(center, "addObserver:selector:name:object:", void, .{ button, o.sel("dismissHoverPreview:"), o.string("NSViewBoundsDidChangeNotification"), clip });
    send(button, "prepareContentsPreview", void, .{});
    send(button, "performSelector:withObject:afterDelay:", void, .{ o.sel("showHoverPreview"), @as(Id, null), @as(f64, 0.35) });
}

fn updateTracking(button: Id, selector: o.Sel) callconv(.c) void {
    o.superVoidNoArgs(button, "NSButton", "updateTrackingAreas");
    // AppKit updates NSTrackingInVisibleRect itself. Replacing the area during
    // layout can discard the exit corresponding to an earlier enter.
    if (send(button, "previewTracking", Id, .{}) == null) {
        const area = send(send(o.cls("NSTrackingArea"), "alloc", Id, .{}), "initWithRect:options:owner:userInfo:", Id, .{ o.rect(0, 0, 0, 0), @as(usize, 0x01 | 0x20 | 0x200), button, @as(Id, null) });
        defer o.release(area);
        send(button, "setPreviewTracking:", void, .{area});
        send(button, "addTrackingArea:", void, .{area});
    }
    if (!send(send(button, "window", Id, .{}), "isVisible", bool, .{}) or (owner() == button and !pointerIsOverTab(button))) hide(button, selector);
}

fn moveToWindow(button: Id, selector: o.Sel, window: Id) callconv(.c) void {
    if (window != send(button, "window", Id, .{})) hide(button, selector);
    o.superVoid(button, "NSButton", "viewWillMoveToWindow:", window);
}
