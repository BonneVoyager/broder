//! Real tab buttons, panels, tracking areas and timers, without desktop input.
const std = @import("std");
const o = @import("objc.zig");
const ui = @import("ui.zig");
const n = @import("ui_native.zig");
const Id = o.Id;
const send = o.send;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;
extern "c" fn class_getInstanceMethod(Id, o.Sel) Id;
extern "c" fn method_getImplementation(Id) *const anyopaque;
extern "c" fn method_setImplementation(Id, *const anyopaque) *const anyopaque;
var current: ?*Fixture = null;
var window_order: *const anyopaque = undefined;

fn eligible(_: Id, _: o.Sel) callconv(.c) bool {
    return if (current) |f| f.eligible else false;
}
fn pointer(_: Id, _: o.Sel) callconv(.c) o.Point {
    return if (current) |f| f.pointer else .{};
}
fn orderWindow(window: Id, selector: o.Sel, order: isize, other: isize) callconv(.c) void {
    std.debug.assert(order == 0); // The fixture must never reach the desktop.
    const original: *const fn (Id, o.Sel, isize, isize) callconv(.c) void = @ptrCast(@alignCast(window_order));
    original(window, selector, order, other);
}
fn orderPanel(panel: Id, selector: o.Sel, order: isize, other: isize) callconv(.c) void {
    const f = current.?;
    if (send(panel, "parentWindow", Id, .{}) == f.window or std.mem.indexOfScalar(Id, f.created.items, panel) != null) {
        if (std.mem.indexOfScalar(Id, f.created.items, panel) == null) f.created.append(alloc, o.retain(panel)) catch @panic("Out of memory");
        const index = std.mem.indexOfScalar(Id, f.ordered.items, panel);
        if (order == 0) {
            if (index) |i| _ = f.ordered.swapRemove(i);
        } else if (index == null) f.ordered.append(alloc, panel) catch @panic("Out of memory");
        return;
    }
    const original: *const fn (Id, o.Sel, isize, isize) callconv(.c) void = @ptrCast(@alignCast(f.order_imp));
    original(panel, selector, order, other);
}

const Fixture = struct {
    pool: Id,
    app: Id,
    policy: isize,
    window: Id,
    scroll: Id,
    clip: Id,
    buttons: [2]Id,
    active_method: Id,
    active_imp: *const anyopaque,
    order_method: Id,
    order_imp: *const anyopaque,
    eligible: bool = false,
    pointer: o.Point = .{},
    created: std.ArrayList(Id) = .empty,
    ordered: std.ArrayList(Id) = .empty,

    fn init() Fixture {
        const pool = o.pool();
        const app = send(o.cls("NSApplication"), "sharedApplication", Id, .{});
        ui.register();
        @import("tab_drag.zig").register();
        @import("tab_hover.zig").register();
        const policy = send(app, "activationPolicy", isize, .{});
        _ = send(app, "setActivationPolicy:", bool, .{@as(isize, 2)});
        if (o.objc_getClass("BroderTestHoverWindow") == null) {
            window_order = method_getImplementation(class_getInstanceMethod(o.cls("NSWindow"), o.sel("orderWindow:relativeTo:")));
            const class = o.objc_allocateClassPair(o.cls("NSWindow"), "BroderTestHoverWindow", 0);
            o.method(class, "isVisible", &eligible, "B@:");
            o.method(class, "isKeyWindow", &eligible, "B@:");
            o.method(class, "mouseLocationOutsideOfEventStream", &pointer, "{CGPoint=dd}@:");
            o.method(class, "orderWindow:relativeTo:", &orderWindow, "v@:qq");
            o.objc_registerClassPair(class);
        }
        const window = send(send(o.cls("BroderTestHoverWindow"), "alloc", Id, .{}), "initWithContentRect:styleMask:backing:defer:", Id, .{ o.rect(0, 0, 520, 300), @as(usize, 1), @as(usize, 2), false });
        send(window, "setReleasedWhenClosed:", void, .{false});
        const root = n.view("BroderView", o.rect(0, 0, 520, 300));
        send(window, "setContentView:", void, .{root});
        o.release(root);
        const scroll = n.view("NSScrollView", o.rect(0, 0, 500, 40));
        n.add(root, scroll);
        o.release(scroll);
        const clip = send(scroll, "contentView", Id, .{});
        send(clip, "setPostsBoundsChangedNotifications:", void, .{true});
        const strip = n.view("BroderTabStrip", o.rect(0, 0, 1800, 40));
        send(scroll, "setDocumentView:", void, .{strip});
        o.release(strip);
        var buttons: [2]Id = undefined;
        for (&buttons, 0..) |*button, i| {
            const cell = n.view("BroderView", o.rect(2 + 239 * @as(f64, @floatFromInt(i)), 5, 234, 30));
            n.add(strip, cell);
            o.release(cell);
            button.* = n.view("BroderTabButton", n.bounds(cell));
            n.add(cell, button.*);
            const image = send(send(o.cls("NSImage"), "alloc", Id, .{}), "initWithSize:", Id, .{o.Size{ .width = 320, .height = 220 }});
            send(button.*, "setContentsPreview:", void, .{image});
            o.release(image);
        }
        const active_method = class_getInstanceMethod(o.cls("NSApplication"), o.sel("isActive"));
        const order_method = class_getInstanceMethod(o.cls("NSPanel"), o.sel("orderWindow:relativeTo:"));
        return .{
            .pool = pool,
            .app = app,
            .policy = policy,
            .window = window,
            .scroll = scroll,
            .clip = clip,
            .buttons = buttons,
            .active_method = active_method,
            .active_imp = method_getImplementation(active_method),
            .order_method = order_method,
            .order_imp = method_getImplementation(order_method),
        };
    }

    fn enable(self: *Fixture) void {
        // Intercept panel presentation before enabling the process-local pointer.
        current = self;
        _ = method_setImplementation(self.order_method, @ptrCast(&orderPanel));
        _ = method_setImplementation(self.active_method, @ptrCast(&eligible));
        self.eligible = true;
        self.pointAt(self.buttons[0], 80);
    }
    fn pointAt(self: *Fixture, button: Id, x: f64) void {
        self.pointer = send(button, "convertPoint:toView:", o.Point, .{ o.Point{ .x = x, .y = 15 }, @as(Id, null) });
    }
    fn scrollTo(self: *Fixture, x: f64) void {
        send(self.clip, "scrollToPoint:", void, .{o.Point{ .x = x }});
        send(self.scroll, "reflectScrolledClipView:", void, .{self.clip});
    }
    fn notify(self: *Fixture, name: []const u8, object: Id) void {
        _ = self;
        send(send(o.cls("NSNotificationCenter"), "defaultCenter", Id, .{}), "postNotificationName:object:", void, .{ o.string(name), object });
    }
    fn isolated(self: *Fixture) !void {
        const visible: *const fn (Id, o.Sel) callconv(.c) bool = @ptrCast(@alignCast(method_getImplementation(class_getInstanceMethod(o.cls("NSWindow"), o.sel("isVisible")))));
        try expect(!visible(self.window, o.sel("isVisible")));
        for (self.created.items) |panel| try expect(!send(panel, "isVisible", bool, .{}));
    }
    fn deinit(self: *Fixture) void {
        for (self.buttons) |button| send(button, "hideHoverPreview", void, .{});
        for (self.created.items) |panel| {
            send(send(panel, "parentWindow", Id, .{}), "removeChildWindow:", void, .{panel});
            send(panel, "orderOut:", void, .{@as(Id, null)});
        }
        self.eligible = false;
        send(self.window, "close", void, .{});
        _ = method_setImplementation(self.active_method, self.active_imp);
        _ = method_setImplementation(self.order_method, self.order_imp);
        current = null;
        for (self.buttons) |button| o.release(button);
        o.release(self.window);
        for (self.created.items) |panel| o.release(panel);
        self.created.deinit(alloc);
        self.ordered.deinit(alloc);
        _ = send(self.app, "setActivationPolicy:", bool, .{self.policy});
        o.release(self.pool);
    }
};

fn enter(button: Id) void {
    send(button, "mouseEntered:", void, .{@as(Id, null)});
}
fn show(button: Id) void {
    send(button, "showHoverPreview", void, .{});
}
fn exit(button: Id) void {
    send(button, "mouseExited:", void, .{@as(Id, null)});
}
fn pumpTimers() void {
    const deadline = send(o.cls("NSDate"), "dateWithTimeIntervalSinceNow:", Id, .{@as(f64, 0.45)});
    while (send(deadline, "timeIntervalSinceNow", f64, .{}) > 0)
        _ = send(send(o.cls("NSRunLoop"), "currentRunLoop", Id, .{}), "runMode:beforeDate:", bool, .{ o.string("kCFRunLoopDefaultMode"), deadline });
}

test "tab hover previews keep one owner and close every panel" {
    var f = Fixture.init();
    defer f.deinit();
    f.enable();
    const first = f.buttons[0];
    const second = f.buttons[1];
    enter(first);
    enter(first); // Tracking-area updates can deliver duplicate enters.
    pumpTimers();
    try equal(@as(usize, 1), f.ordered.items.len);
    show(first);
    try equal(@as(usize, 1), f.ordered.items.len);
    f.pointAt(second, 80);
    enter(second); // The previous tracking area might never send an exit.
    show(second);
    try equal(@as(usize, 1), f.ordered.items.len);
    try expect(send(first, "hoverOverlay", Id, .{}) == null);
    exit(first); // A late exit must not dismiss the new owner.
    try equal(@as(usize, 1), f.ordered.items.len);
    exit(second);
    try equal(@as(usize, 0), f.ordered.items.len);
    try equal(@as(usize, 0), send(send(f.window, "childWindows", Id, .{}), "count", usize, .{}));
    try f.isolated();
}

test "scrolling the tab strip dismisses visible and pending hover previews" {
    var f = Fixture.init();
    defer f.deinit();
    f.enable();
    const first = f.buttons[0];
    enter(first);
    show(first);
    try equal(@as(usize, 1), f.ordered.items.len);
    f.scrollTo(100);
    try equal(@as(usize, 0), f.ordered.items.len);
    f.scrollTo(0);
    f.pointAt(first, 180);
    enter(first);
    f.scrollTo(10); // The pointer stays inside the tab, but its timer must cancel.
    pumpTimers();
    try equal(@as(usize, 0), f.ordered.items.len);
    try equal(@as(usize, 0), send(send(f.window, "childWindows", Id, .{}), "count", usize, .{}));
    try f.isolated();
}

test "tab hover previews validate pointer and window lifecycle" {
    var f = Fixture.init();
    defer f.deinit();
    f.enable();
    const first = f.buttons[0];
    enter(first);
    f.pointer = .{ .x = 400, .y = 100 }; // Leave without an exit callback.
    pumpTimers();
    try equal(@as(usize, 0), f.ordered.items.len);
    f.pointAt(first, 80);
    enter(first);
    show(first);
    try equal(@as(usize, 1), f.ordered.items.len);
    f.notify("NSWindowDidResignKeyNotification", f.window);
    try equal(@as(usize, 0), f.ordered.items.len);
    enter(first);
    show(first);
    f.notify("NSApplicationWillResignActiveNotification", f.app);
    try equal(@as(usize, 0), f.ordered.items.len);
    enter(first);
    n.remove(send(first, "superview", Id, .{}));
    pumpTimers();
    try equal(@as(usize, 0), f.ordered.items.len);
    try f.isolated();
}
