//! Minimal AppKit bridge hosting a `rui` SwiftUI view tree inside an NSView.
const std = @import("std");
const rui = @import("rui");
const o = @import("objc.zig");

comptime {
    _ = rui.c_abi;
}

const Id = o.Id;
const send = o.send;

extern "c" fn rui_swift_host_create(rt: *rui.Runtime) callconv(.c) Id;
extern "c" fn rui_swift_host_sync(host: Id) callconv(.c) void;
extern "c" fn rui_swift_host_detach(host: Id) callconv(.c) void;

pub const Host = struct {
    runtime: *rui.Runtime,
    ns_view: Id,

    pub fn init(runtime: *rui.Runtime) Host {
        return .{
            .runtime = runtime,
            .ns_view = rui_swift_host_create(runtime),
        };
    }

    pub fn view(self: *const Host) Id {
        return self.ns_view;
    }

    pub fn setFrame(self: *const Host, frame: o.Rect) void {
        if (self.ns_view != null) send(self.ns_view, "setFrame:", void, .{frame});
    }

    pub fn sync(self: *Host) void {
        if (self.ns_view != null) rui_swift_host_sync(self.ns_view);
    }

    pub fn deinit(self: *Host) void {
        if (self.ns_view != null) {
            rui_swift_host_detach(self.ns_view);
            send(self.ns_view, "removeFromSuperview", void, .{});
            o.release(self.ns_view);
            self.ns_view = null;
        }
        self.runtime.destroy();
    }
};

test "rui host mounts SwiftUI inside AppKit window and syncs live Zig signals" {
    const p = o.pool();
    defer o.release(p);

    const ns_app = send(o.cls("NSApplication"), "sharedApplication", Id, .{});
    _ = send(ns_app, "setActivationPolicy:", bool, .{@as(isize, 2)});

    const runtime = try rui.Runtime.create(std.testing.allocator);
    const scope = runtime.rootScope();

    const State = struct {
        count: rui.Signal(i64),
        label: rui.Computed([]const u8),
        progress: rui.Signal(f64),
        clicks: usize = 0,

        fn computeLabel(s: *@This(), a: std.mem.Allocator) std.mem.Allocator.Error![]u8 {
            return std.fmt.allocPrint(a, "Count: {d}", .{s.count.get()});
        }

        fn onClick(s: *@This()) void {
            s.clicks += 1;
            s.count.set(s.count.get() + 1) catch {};
        }
    };

    var state = State{
        .count = try scope.signal(i64, 1),
        .label = undefined,
        .progress = try scope.signal(f64, 0.25),
    };
    state.label = try scope.computed([]const u8, &state, State.computeLabel);

    const click_action = try scope.action(&state, State.onClick);
    const root = try rui.Card(scope, .{ .title = "Host Test", .padding = 16, .spacing = 10 }, .{
        try rui.Row(scope, .{ .spacing = 8 }, .{
            try rui.Icon(scope, .{ .name = "arrow.down.circle", .size = 16, .color = .accent }),
            try rui.Text(scope, .{ .text = state.label.bind(), .weight = .bold }),
        }),
        try rui.Progress(scope, .{ .fraction = state.progress.bind() }),
        try rui.Button(scope, .{ .text = "Increment", .style = .prominent, .on_click = click_action }),
    });
    try runtime.setRoot(root);

    var host = Host.init(runtime);
    defer host.deinit();

    const win = send(
        send(o.cls("NSWindow"), "alloc", Id, .{}),
        "initWithContentRect:styleMask:backing:defer:",
        Id,
        .{ o.rect(0, 0, 420, 320), @as(usize, 1 | 2 | 4 | 8), @as(usize, 2), false },
    );
    send(win, "setReleasedWhenClosed:", void, .{false});
    defer {
        send(win, "setContentView:", void, .{@as(Id, null)});
        send(win, "close", void, .{});
        o.release(win);
    }

    send(win, "setContentView:", void, .{host.view()});
    host.setFrame(o.rect(0, 0, 420, 320));
    send(host.view(), "layoutSubtreeIfNeeded", void, .{});

    runtime.dispatch(click_action.id, "");
    try state.progress.set(0.75);
    host.sync();
    send(host.view(), "layoutSubtreeIfNeeded", void, .{});

    try std.testing.expectEqual(@as(usize, 1), state.clicks);
    try std.testing.expectEqual(@as(i64, 2), state.count.get());
    try std.testing.expectEqualStrings("Count: 2", state.label.get());
    try std.testing.expectEqual(@as(usize, 0), runtime.pendingUpdates().len);
}
