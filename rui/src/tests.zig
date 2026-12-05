const std = @import("std");
const ui = @import("root.zig");
const c_abi = @import("c_abi.zig");
const protocol = ui.protocol;

test "signal equality skips redundant updates and commands" {
    const rt = try ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();

    const scope = rt.rootScope();
    const flag = try scope.signal(bool, false);
    const label = try scope.signal([]const u8, "hello");
    rt.clearPendingUpdates();

    try flag.set(false);
    try label.set("hello");
    try std.testing.expectEqual(@as(usize, 0), rt.pendingUpdates().len);

    try flag.set(true);
    try label.set("world");
    try std.testing.expectEqual(true, flag.get());
    try std.testing.expectEqualStrings("world", label.get());

    var dec = protocol.Decoder.init(rt.pendingUpdates());
    const cmd1 = (try dec.next()).?;
    try std.testing.expectEqual(flag.id, cmd1.set_signal.id);
    try std.testing.expectEqual(true, cmd1.set_signal.value.bool);

    const cmd2 = (try dec.next()).?;
    try std.testing.expectEqual(label.id, cmd2.set_signal.id);
    try std.testing.expectEqualStrings("world", cmd2.set_signal.value.string);
    try std.testing.expectEqual(@as(?protocol.Command, null), try dec.next());
}

test "computed cleans up stale conditional subscriptions" {
    const State = struct {
        use_a: ui.Signal(bool),
        a: ui.Signal(i64),
        b: ui.Signal(i64),
        evals: usize = 0,

        fn compute(self: *@This()) i64 {
            self.evals += 1;
            return if (self.use_a.get()) self.a.get() else self.b.get();
        }
    };

    const rt = try ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var state = State{
        .use_a = try scope.signal(bool, true),
        .a = try scope.signal(i64, 10),
        .b = try scope.signal(i64, 20),
    };
    const out = try scope.computed(i64, &state, State.compute);
    try std.testing.expectEqual(@as(i64, 10), out.get());
    try std.testing.expectEqual(@as(usize, 1), state.evals);

    // Changing inactive branch `b` must not re-run compute.
    try state.b.set(25);
    try std.testing.expectEqual(@as(usize, 1), state.evals);

    // Flip to branch `b`: `a` becomes stale and must be unsubscribed.
    try state.use_a.set(false);
    try std.testing.expectEqual(@as(i64, 25), out.get());
    try std.testing.expectEqual(@as(usize, 2), state.evals);

    try state.a.set(999);
    try std.testing.expectEqual(@as(usize, 2), state.evals);

    try state.b.set(42);
    try std.testing.expectEqual(@as(i64, 42), out.get());
    try std.testing.expectEqual(@as(usize, 3), state.evals);
}

test "diamond dependency graph evaluates glitch-free and cuts off unchanged intermediates" {
    const State = struct {
        source: ui.Signal(i64),
        left: ui.Computed(i64) = undefined,
        right: ui.Computed(i64) = undefined,
        positive: ui.Computed(bool) = undefined,
        join_evals: usize = 0,
        status_evals: usize = 0,

        fn computeLeft(self: *@This()) i64 {
            return self.source.get() * 2;
        }
        fn computeRight(self: *@This()) i64 {
            return self.source.get() + 1;
        }
        fn computeJoin(self: *@This()) i64 {
            self.join_evals += 1;
            return self.left.get() + self.right.get();
        }
        fn computePositive(self: *@This()) bool {
            return self.source.get() > 0;
        }
        fn computeStatus(self: *@This()) []const u8 {
            self.status_evals += 1;
            return if (self.positive.get()) "positive" else "non-positive";
        }
    };

    const rt = try ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var state = State{ .source = try scope.signal(i64, 1) };
    state.left = try scope.computed(i64, &state, State.computeLeft);
    state.right = try scope.computed(i64, &state, State.computeRight);
    const join = try scope.computed(i64, &state, State.computeJoin);
    state.positive = try scope.computed(bool, &state, State.computePositive);
    const status = try scope.computed([]const u8, &state, State.computeStatus);

    try std.testing.expectEqual(@as(i64, 4), join.get());
    try std.testing.expectEqualStrings("positive", status.get());
    try std.testing.expectEqual(@as(usize, 1), state.join_evals);
    try std.testing.expectEqual(@as(usize, 1), state.status_evals);

    // Updating 1 -> 5 updates join ONCE (no glitch) and skips status completely since positive stays true.
    try state.source.set(5);
    try std.testing.expectEqual(@as(i64, 16), join.get());
    try std.testing.expectEqual(@as(usize, 2), state.join_evals);
    try std.testing.expectEqual(@as(usize, 1), state.status_evals);

    // Updating 5 -> 0 flips positive to false, triggering status exactly once.
    try state.source.set(0);
    try std.testing.expectEqualStrings("non-positive", status.get());
    try std.testing.expectEqual(@as(usize, 2), state.status_evals);
}

test "batched updates evaluate dependents once at transaction end" {
    const State = struct {
        first: ui.Signal([]const u8),
        last: ui.Signal([]const u8),
        evals: usize = 0,

        fn fullName(self: *@This(), alloc: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
            self.evals += 1;
            return std.fmt.allocPrint(alloc, "{s} {s}", .{ self.first.get(), self.last.get() });
        }

        fn updateBoth(self: *@This()) std.mem.Allocator.Error!void {
            try self.first.set("Ada");
            try self.last.set("Lovelace");
        }
    };

    const rt = try ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var state = State{
        .first = try scope.signal([]const u8, "Grace"),
        .last = try scope.signal([]const u8, "Hopper"),
    };
    const full = try scope.computed([]const u8, &state, State.fullName);
    try std.testing.expectEqualStrings("Grace Hopper", full.get());
    try std.testing.expectEqual(@as(usize, 1), state.evals);

    try rt.batch(&state, State.updateBoth);
    try std.testing.expectEqualStrings("Ada Lovelace", full.get());
    try std.testing.expectEqual(@as(usize, 2), state.evals);
}

test "ForEach list keeps stable node identities across insertions and removals" {
    const Item = struct {
        name: []const u8,
        selected: ?ui.Signal(bool) = null,
    };
    const Renderer = struct {
        fn render(_: *const @This(), item_scope: *ui.Scope, _: u64, item: *Item) std.mem.Allocator.Error!ui.Node {
            const sig = try item_scope.signal(bool, false);
            item.selected = sig;
            return ui.Toggle(item_scope, .{ .text = item.name, .checked = sig.bind() });
        }
    };

    const rt = try ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var list = try ui.List(Item).init(scope);
    defer list.deinit();

    const renderer = Renderer{};
    const list_node = try ui.ForEach(scope, &list, &renderer, Renderer.render);
    try rt.setRoot(list_node);
    rt.clearPendingUpdates();

    const k1 = try list.append(.{ .name = "Alpha" });
    const k2 = try list.append(.{ .name = "Beta" });
    try std.testing.expectEqual(@as(i64, 2), list.count());

    // Capture the two inserted child node IDs.
    var dec = protocol.Decoder.init(rt.pendingUpdates());
    var inserted: [2]ui.NodeId = .{ .none, .none };
    var idx: usize = 0;
    while (try dec.next()) |cmd| {
        if (cmd == .insert_child) {
            inserted[idx] = cmd.insert_child.child;
            idx += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 2), idx);
    try std.testing.expect(inserted[0] != inserted[1]);

    // Removing first item destroys only first item's node & signal; second item stays untouched.
    rt.clearPendingUpdates();
    const removed = list.removeByKey(k1);
    try std.testing.expect(removed != null);
    try std.testing.expectEqual(@as(i64, 1), list.count());

    var saw_remove = false;
    var saw_destroy_node = false;
    var saw_destroy_sig = false;
    var dec2 = protocol.Decoder.init(rt.pendingUpdates());
    while (try dec2.next()) |cmd| {
        switch (cmd) {
            .remove_child => |r| {
                try std.testing.expectEqual(list_node.id, r.parent);
                try std.testing.expectEqual(inserted[0], r.child);
                saw_remove = true;
            },
            .destroy_node => |n| {
                try std.testing.expectEqual(inserted[0], n);
                saw_destroy_node = true;
            },
            .destroy_signal => saw_destroy_sig = true,
            else => {},
        }
    }
    try std.testing.expect(saw_remove and saw_destroy_node and saw_destroy_sig);
    try std.testing.expect(list.findByKey(k2) != null);
}

test "C ABI end-to-end command stream and dispatch" {
    const rt = try ui.Runtime.create(std.testing.allocator);
    defer c_abi.rui_destroy(rt);

    const State = struct {
        name: ui.Signal([]const u8),
        active: ui.Signal(bool),

        fn computeLabel(self: *@This(), alloc: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
            if (self.active.get()) return std.fmt.allocPrint(alloc, "Active: {s}", .{self.name.get()});
            return std.fmt.allocPrint(alloc, "Idle: {s}", .{self.name.get()});
        }

        fn activate(self: *@This()) void {
            self.active.set(true) catch {};
        }
    };

    const scope = rt.rootScope();
    var state = State{
        .name = try scope.signal([]const u8, "Guest"),
        .active = try scope.signal(bool, false),
    };
    const label = try scope.computed([]const u8, &state, State.computeLabel);
    const act = try scope.action(&state, State.activate);

    const root = try ui.Column(scope, .{}, .{
        try ui.Text(scope, .{ .text = label.bind() }),
        try ui.TextField(scope, .{ .text = state.name.bind(), .placeholder = "Name" }),
        try ui.Button(scope, .{ .text = "Apply", .on_click = act }),
    });
    try rt.setRoot(root);

    const root_id = c_abi.rui_root(rt);
    try std.testing.expectEqual(@intFromEnum(root.id), root_id);

    const needed = c_abi.rui_pending_updates_size(rt);
    try std.testing.expect(needed > 0);
    try std.testing.expectEqual(needed, c_abi.rui_read_updates(rt, null, 0));

    var small: [4]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 0), c_abi.rui_read_updates(rt, &small, small.len));
    try std.testing.expectEqual(needed, c_abi.rui_pending_updates_size(rt));

    const buf = try std.testing.allocator.alloc(u8, needed);
    defer std.testing.allocator.free(buf);
    try std.testing.expectEqual(needed, c_abi.rui_read_updates(rt, buf.ptr, buf.len));
    try std.testing.expectEqual(@as(usize, 0), c_abi.rui_pending_updates_size(rt));

    const new_name = "Linus";
    c_abi.rui_set_signal_string(rt, @intFromEnum(state.name.id), new_name.ptr, new_name.len);
    c_abi.rui_dispatch(rt, @intFromEnum(act.id), null, 0);

    const delta_len = c_abi.rui_pending_updates_size(rt);
    try std.testing.expect(delta_len > 0);
    const delta = try std.testing.allocator.alloc(u8, delta_len);
    defer std.testing.allocator.free(delta);
    _ = c_abi.rui_read_updates(rt, delta.ptr, delta.len);

    var saw_updated = false;
    var dec = protocol.Decoder.init(delta);
    while (try dec.next()) |cmd| {
        if (cmd == .set_signal and cmd.set_signal.id == label.signal_id) {
            if (std.mem.eql(u8, cmd.set_signal.value.string, "Active: Linus")) {
                saw_updated = true;
            }
        }
    }
    try std.testing.expect(saw_updated);
}

test "Runtime.destroy called inside Runtime.dispatch defers teardown safely without leaks" {
    const rt = try ui.Runtime.create(std.testing.allocator);
    const Ctx = struct {
        runtime: *ui.Runtime,
        closed: bool = false,
        fn close(self: *@This()) void {
            self.closed = true;
            self.runtime.destroy();
        }
    };
    var ctx = Ctx{ .runtime = rt };
    const scope = rt.rootScope();
    const act = try scope.action(&ctx, Ctx.close);
    rt.dispatch(act.id, "");
    try std.testing.expect(ctx.closed);
}

test "Bytes signals, Image, ContextMenu, MenuItem, hover, and Scroll scroll_to round-trip" {
    const rt = try ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    const raw_png = "\x89PNG\r\n\x1a\n\xff\x00\xfe";
    const img_bytes = try scope.signal(ui.Bytes, .{ .data = raw_png });
    const hovered = try scope.signal(bool, false);
    const scroll_target = try scope.signal(i64, 0);

    const State = struct {
        menu_clicks: usize = 0,
        hover_events: usize = 0,
        fn onMenu(self: *@This()) void {
            self.menu_clicks += 1;
        }
        fn onHover(self: *@This(), payload: []const u8) void {
            if (payload.len == 1 and payload[0] == 1) self.hover_events += 1;
        }
    };
    var state = State{};
    const menu_act = try scope.action(&state, State.onMenu);
    const hover_act = try scope.action(&state, State.onHover);

    const img = try ui.Image(scope, .{
        .bytes = img_bytes.bind(),
        .fallback_icon = "globe",
        .size = 16,
        .clip_circle = true,
        .scale = 0.75,
    });
    const row_btn = try ui.ButtonContent(scope, .{
        .style = .plain,
        .spacing = 8,
        .padding_h = 12,
        .padding_v = 6,
        .background = .soft,
        .border_width = 2,
        .border_color = .accent,
        .underline = true,
        .animated = true,
        .content_shape_rect = true,
        .hovered = hovered.bind(),
        .on_hover = hover_act,
        .anchor_id = 3,
    }, .{
        img,
        try ui.Progress(scope, .{ .indeterminate = true, .style = .ring, .color = .accent }),
        try ui.Text(scope, .{ .text = "Tab Title", .color = .on_contrast }),
    });
    const ctx_menu = try ui.ContextMenu(scope, .{}, row_btn, .{
        try ui.MenuItem(scope, .{ .text = "Close Tab", .icon = "xmark", .on_click = menu_act }),
        try ui.Divider(scope),
        try ui.MenuItem(scope, .{ .text = "Vertical Tabs", .checked = true, .on_click = menu_act }),
    });
    const scroll = try ui.Scroll(scope, .{
        .axis = .vertical,
        .scroll_to = scroll_target.bind(),
        .shows_indicators = false,
    }, .{ctx_menu});
    try rt.setRoot(scroll);

    var dec = protocol.Decoder.init(rt.pendingUpdates());
    var saw_bytes_create = false;
    var saw_image_node = false;
    var saw_menu_node = false;
    while (try dec.next()) |cmd| {
        switch (cmd) {
            .create_signal => |cs| if (cs.id == img_bytes.id) {
                try std.testing.expectEqualSlices(u8, raw_png, cs.value.bytes);
                saw_bytes_create = true;
            },
            .create_node => |cn| {
                if (cn.kind == .image) saw_image_node = true;
                if (cn.kind == .context_menu) saw_menu_node = true;
            },
            else => {},
        }
    }
    try std.testing.expect(saw_bytes_create and saw_image_node and saw_menu_node);

    rt.clearPendingUpdates();
    try img_bytes.set(.{ .data = raw_png });
    try std.testing.expectEqual(@as(usize, 0), rt.pendingUpdates().len);

    const updated_png = "\x89PNG\x01\x02";
    c_abi.rui_set_signal_bytes(rt, @intFromEnum(img_bytes.id), updated_png.ptr, updated_png.len);
    try std.testing.expectEqualSlices(u8, updated_png, img_bytes.get().data);

    rt.dispatch(menu_act.id, "");
    rt.dispatch(hover_act.id, &.{1});
    try std.testing.expectEqual(@as(usize, 1), state.menu_clicks);
    try std.testing.expectEqual(@as(usize, 1), state.hover_events);
}
