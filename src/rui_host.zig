//! AppKit bridge: an NSView that renders a `rui` runtime with SwiftUI.
const std = @import("std");
const rui = @import("rui");
const o = @import("objc.zig");

extern "c" fn rui_swift_host_create(runtime: *rui.Runtime) callconv(.c) o.Id;
extern "c" fn rui_swift_host_detach(host: o.Id) callconv(.c) void;
extern "c" fn rui_swift_host_click(host: o.Id, label: [*]const u8, len: usize) callconv(.c) bool;

/// Owns the runtime it renders. The view follows every change to the runtime on its own.
pub const Host = struct {
    runtime: *rui.Runtime,
    ns_view: o.Id,

    pub fn init(runtime: *rui.Runtime) Host {
        return .{ .runtime = runtime, .ns_view = rui_swift_host_create(runtime) };
    }

    pub fn view(self: *const Host) o.Id {
        return self.ns_view;
    }

    pub fn setFrame(self: *const Host, frame: o.Rect) void {
        o.send(self.ns_view, "setFrame:", void, .{frame});
    }

    /// For tests: clicks the enabled control on screen whose text or accessibility label is `label`.
    pub fn click(self: *const Host, label: []const u8) bool {
        return rui_swift_host_click(self.ns_view, label.ptr, label.len);
    }

    /// Safe inside one of the runtime's own actions: the runtime outlives the dispatch.
    pub fn deinit(self: *Host) void {
        rui_swift_host_detach(self.ns_view);
        o.send(self.ns_view, "removeFromSuperview", void, .{});
        o.release(self.ns_view);
        self.runtime.destroy();
    }
};

test "rui host mounts SwiftUI inside AppKit window and follows live Zig signals" {
    const p = o.pool();
    defer o.release(p);

    const ns_app = o.send(o.cls("NSApplication"), "sharedApplication", o.Id, .{});
    _ = o.send(ns_app, "setActivationPolicy:", bool, .{@as(isize, 2)});

    const State = struct {
        count: rui.Signal(i64),
        clicks: usize = 0,

        fn formatLabel(self: *@This(), arena: std.mem.Allocator) ![]u8 {
            return std.fmt.allocPrint(arena, "Count: {d}", .{self.count.get()});
        }

        fn onClick(self: *@This()) void {
            self.clicks += 1;
            self.count.set(self.count.get() + 1);
        }
    };

    const runtime = rui.Runtime.create(std.testing.allocator);
    const scope = runtime.rootScope();
    var state = State{ .count = scope.signal(i64, 1) };
    const label = scope.computed([]const u8, &state, State.formatLabel);
    const progress = scope.signal(f64, 0.25);
    runtime.setRoot(rui.Column(scope, .{ .padding = 16, .spacing = 10 }, .{
        rui.Row(scope, .{ .spacing = 8 }, .{
            rui.Icon(scope, .{ .icon = "arrow.down.circle", .size = 16, .color = .accent }),
            rui.Text(scope, .{ .text = label, .weight = .bold }),
        }),
        rui.Progress(scope, .{ .fraction = progress }),
        rui.Button(scope, .{ .text = "Increment", .style = .prominent, .on_click = scope.action(&state, State.onClick) }, .{}),
    }));

    var host = Host.init(runtime);
    defer host.deinit();

    const win = o.send(
        o.send(o.cls("NSWindow"), "alloc", o.Id, .{}),
        "initWithContentRect:styleMask:backing:defer:",
        o.Id,
        .{ o.rect(0, 0, 420, 320), @as(usize, 1 | 2 | 4 | 8), @as(usize, 2), false },
    );
    o.send(win, "setReleasedWhenClosed:", void, .{false});
    defer {
        o.send(win, "setContentView:", void, .{@as(o.Id, null)});
        o.send(win, "close", void, .{});
        o.release(win);
    }

    o.send(win, "setContentView:", void, .{host.view()});
    host.setFrame(o.rect(0, 0, 420, 320));
    o.send(host.view(), "layoutSubtreeIfNeeded", void, .{});

    try std.testing.expect(!host.click("Decrement"));
    try std.testing.expect(host.click("Increment"));
    progress.set(0.75);
    o.send(host.view(), "layoutSubtreeIfNeeded", void, .{});

    try std.testing.expectEqual(@as(usize, 1), state.clicks);
    try std.testing.expectEqual(@as(i64, 2), state.count.get());
    try std.testing.expectEqualStrings("Count: 2", label.get());
    // The view took every update without being asked.
    try std.testing.expectEqual(@as(usize, 0), runtime.takeUpdates().len);
}

fn findScrollView(view: o.Id) o.Id {
    if (o.send(view, "isKindOfClass:", bool, .{o.cls("NSScrollView")})) return view;
    const subviews = o.send(view, "subviews", o.Id, .{});
    for (0..o.send(subviews, "count", usize, .{})) |index| {
        if (findScrollView(o.send(subviews, "objectAtIndex:", o.Id, .{index}))) |found| return found;
    }
    return null;
}

fn pump() void {
    const until = o.send(o.cls("NSDate"), "dateWithTimeIntervalSinceNow:", o.Id, .{@as(f64, 0.15)});
    o.send(o.send(o.cls("NSRunLoop"), "mainRunLoop", o.Id, .{}), "runUntilDate:", void, .{until});
}

fn scrollOffset(scroll_view: o.Id) f64 {
    return o.send(o.send(scroll_view, "contentView", o.Id, .{}), "bounds", o.Rect, .{}).origin.y;
}

test "reveal scrolls every time, even back to a node it revealed last" {
    const p = o.pool();
    defer o.release(p);
    _ = o.send(o.cls("NSApplication"), "sharedApplication", o.Id, .{});

    const runtime = rui.Runtime.create(std.testing.allocator);
    const scope = runtime.rootScope();
    var rows: [60]rui.Node = undefined;
    for (&rows) |*row| row.* = rui.Text(scope, .{ .text = "row", .height = 40 });
    runtime.setRoot(rui.Scroll(scope, .{ .max_width = rui.infinity, .max_height = rui.infinity }, .{
        rui.Column(scope, .{}, &rows),
    }));
    var host = Host.init(runtime);
    defer host.deinit();

    const win = o.send(
        o.send(o.cls("NSWindow"), "alloc", o.Id, .{}),
        "initWithContentRect:styleMask:backing:defer:",
        o.Id,
        .{ o.rect(0, 0, 420, 320), @as(usize, 1 | 2 | 4 | 8), @as(usize, 2), false },
    );
    o.send(win, "setReleasedWhenClosed:", void, .{false});
    defer {
        o.send(win, "setContentView:", void, .{@as(o.Id, null)});
        o.send(win, "close", void, .{});
        o.release(win);
    }
    o.send(win, "setContentView:", void, .{host.view()});
    host.setFrame(o.rect(0, 0, 420, 320));
    o.send(host.view(), "layoutSubtreeIfNeeded", void, .{});
    pump();

    const scroll_view = findScrollView(host.view()) orelse return error.NoScrollView;
    try std.testing.expectEqual(@as(f64, 0), scrollOffset(scroll_view));

    runtime.reveal(rows[30]);
    pump();
    try std.testing.expectEqual(@as(f64, 31 * 40 - 320), scrollOffset(scroll_view));

    runtime.reveal(rows[0]);
    pump();
    try std.testing.expectEqual(@as(f64, 0), scrollOffset(scroll_view));

    // The person scrolls away by hand; revealing the same row again must still scroll back.
    const clip = o.send(scroll_view, "contentView", o.Id, .{});
    o.send(clip, "scrollToPoint:", void, .{o.Point{ .x = 0, .y = 400 }});
    o.send(scroll_view, "reflectScrolledClipView:", void, .{clip});
    pump();
    try std.testing.expectEqual(@as(f64, 400), scrollOffset(scroll_view));

    runtime.reveal(rows[0]);
    pump();
    try std.testing.expectEqual(@as(f64, 0), scrollOffset(scroll_view));
}
