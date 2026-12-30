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
    const class = o.cls("OrigamiTabButton");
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
    drag.origami_tab_overlay_hide(panel);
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
    // The command palette can cover a tab.
    const root = send(window, "contentView", Id, .{});
    const parent = send(root, "superview", Id, .{});
    const hit = send(root, "hitTest:", Id, .{send(parent, "convertPoint:fromView:", o.Point, .{ point, @as(Id, null) })});
    return hit == button or send(hit, "isDescendantOf:", bool, .{button});
}

fn previewFrame(tab: o.Rect, screen: o.Rect, vertical: bool) o.Rect {
    const right = tab.origin.x + tab.size.width + 6;
    const left = tab.origin.x - 326;
    const x = if (vertical) (if (right + 320 <= screen.origin.x + screen.size.width) right else left) else tab.origin.x;
    const y = if (vertical) tab.origin.y + tab.size.height - 220 else tab.origin.y - 226;
    return o.rect(
        @min(@max(x, screen.origin.x), screen.origin.x + screen.size.width - 320),
        @min(@max(y, screen.origin.y), screen.origin.y + screen.size.height - 220),
        320,
        220,
    );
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
    const vertical = send(send(button, "strip", Id, .{}), "vertical", bool, .{});
    const frame = previewFrame(tab, screen, vertical);
    const panel = drag.origami_tab_overlay_create(frame, image, o.rect(0, 0, 320, 220));
    defer o.release(panel);
    send(panel, "setHasShadow:", void, .{true});
    send(panel, "setLevel:", void, .{@as(isize, 3)}); // NSFloatingWindowLevel
    send(button, "setHoverOverlay:", void, .{panel});
    send(window, "addChildWindow:ordered:", void, .{ panel, @as(isize, 1) });
    send(panel, "orderFront:", void, .{@as(Id, null)});
}

test "tab hover vertical previews prefer the page side and fall back left within the screen" {
    const testing = @import("std").testing;
    const screen = o.rect(-1440, 30, 1440, 900);
    const tab = o.rect(-1400, 700, 234, 30);
    const right = previewFrame(tab, screen, true);
    try testing.expectEqual(tab.origin.x + tab.size.width + 6, right.origin.x);
    try testing.expectEqual(tab.origin.y + tab.size.height, right.origin.y + right.size.height);
    const edge_tab = o.rect(-250, 40, 234, 30);
    const left = previewFrame(edge_tab, screen, true);
    try testing.expectEqual(edge_tab.origin.x - 6, left.origin.x + left.size.width);
    try testing.expectEqual(screen.origin.y, left.origin.y);
    const horizontal = previewFrame(tab, screen, false);
    try testing.expectEqual(tab.origin.x, horizontal.origin.x);
    try testing.expectEqual(tab.origin.y - 6, horizontal.origin.y + horizontal.size.height);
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
    const cell = send(button, "superview", Id, .{});
    send(cell, "setPostsFrameChangedNotifications:", void, .{true});
    send(center, "addObserver:selector:name:object:", void, .{ button, o.sel("dismissHoverPreview:"), o.string("NSViewFrameDidChangeNotification"), cell });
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
