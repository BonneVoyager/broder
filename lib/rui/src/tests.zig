const std = @import("std");
const ui = @import("root.zig");
const c_abi = @import("c_abi.zig");
const protocol = ui.protocol;

test "signal equality skips redundant updates and commands" {
    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();

    const scope = rt.rootScope();
    const flag = scope.signal(bool, false);
    const label = scope.signal([]const u8, "hello");
    _ = rt.takeUpdates();

    flag.set(false);
    label.set("hello");
    try std.testing.expectEqual(@as(usize, 0), rt.takeUpdates().len);

    flag.set(true);
    label.set("world");
    try std.testing.expectEqual(true, flag.get());
    try std.testing.expectEqualStrings("world", label.get());

    var dec = protocol.Decoder.init(rt.takeUpdates());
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

    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var state = State{
        .use_a = scope.signal(bool, true),
        .a = scope.signal(i64, 10),
        .b = scope.signal(i64, 20),
    };
    const out = scope.computed(i64, &state, State.compute);
    try std.testing.expectEqual(@as(i64, 10), out.get());
    try std.testing.expectEqual(@as(usize, 1), state.evals);

    // Changing inactive branch `b` must not re-run compute.
    state.b.set(25);
    try std.testing.expectEqual(@as(usize, 1), state.evals);

    // Flip to branch `b`: `a` becomes stale and must be unsubscribed.
    state.use_a.set(false);
    try std.testing.expectEqual(@as(i64, 25), out.get());
    try std.testing.expectEqual(@as(usize, 2), state.evals);

    state.a.set(999);
    try std.testing.expectEqual(@as(usize, 2), state.evals);

    state.b.set(42);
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

    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var state = State{ .source = scope.signal(i64, 1) };
    state.left = scope.computed(i64, &state, State.computeLeft);
    state.right = scope.computed(i64, &state, State.computeRight);
    const join = scope.computed(i64, &state, State.computeJoin);
    state.positive = scope.computed(bool, &state, State.computePositive);
    const status = scope.computed([]const u8, &state, State.computeStatus);

    try std.testing.expectEqual(@as(i64, 4), join.get());
    try std.testing.expectEqualStrings("positive", status.get());
    try std.testing.expectEqual(@as(usize, 1), state.join_evals);
    try std.testing.expectEqual(@as(usize, 1), state.status_evals);

    // Updating 1 -> 5 updates join ONCE (no glitch) and skips status completely since positive stays true.
    state.source.set(5);
    try std.testing.expectEqual(@as(i64, 16), join.get());
    try std.testing.expectEqual(@as(usize, 2), state.join_evals);
    try std.testing.expectEqual(@as(usize, 1), state.status_evals);

    // Updating 5 -> 0 flips positive to false, triggering status exactly once.
    state.source.set(0);
    try std.testing.expectEqualStrings("non-positive", status.get());
    try std.testing.expectEqual(@as(usize, 2), state.status_evals);
}

test "a batch evaluates dependents once and commits once" {
    const State = struct {
        first: ui.Signal([]const u8),
        last: ui.Signal([]const u8),
        evals: usize = 0,
        commits: usize = 0,

        fn fullName(self: *@This(), arena: std.mem.Allocator) ![]const u8 {
            self.evals += 1;
            return std.fmt.allocPrint(arena, "{s} {s}", .{ self.first.get(), self.last.get() });
        }

        fn committed(raw: ?*anyopaque) callconv(.c) void {
            const self: *@This() = @ptrCast(@alignCast(raw.?));
            self.commits += 1;
        }
    };

    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var state = State{
        .first = scope.signal([]const u8, "Grace"),
        .last = scope.signal([]const u8, "Hopper"),
    };
    const full = scope.computed([]const u8, &state, State.fullName);
    try std.testing.expectEqualStrings("Grace Hopper", full.get());
    try std.testing.expectEqual(@as(usize, 1), state.evals);

    c_abi.rui_set_commit_callback(rt, &state, State.committed);
    rt.beginBatch();
    state.first.set("Ada");
    state.last.set("Lovelace");
    try std.testing.expectEqual(@as(usize, 0), state.commits);
    rt.endBatch();
    try std.testing.expectEqual(@as(usize, 1), state.commits);
    try std.testing.expectEqualStrings("Ada Lovelace", full.get());
    try std.testing.expectEqual(@as(usize, 2), state.evals);

    // An unbatched write is its own transaction; a write that changes nothing commits nothing.
    _ = rt.takeUpdates();
    state.first.set("Ada");
    try std.testing.expectEqual(@as(usize, 1), state.commits);
    state.first.set("Augusta");
    try std.testing.expectEqual(@as(usize, 2), state.commits);
    try std.testing.expectEqualStrings("Augusta Lovelace", full.get());
}

test "a record sets every field in one transaction and holds colour fields" {
    const Row = struct {
        title: []const u8 = "",
        fraction: f64 = 0,
        surface: ui.Color = .clear,
    };

    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    const row = ui.Record(Row).init(scope, .{});
    const node = ui.Row(scope, .{ .background = row.field(.surface) }, .{
        ui.Text(scope, .{ .text = row.field(.title) }),
        ui.Progress(scope, .{ .fraction = row.field(.fraction) }),
    });
    rt.setRoot(node);
    _ = rt.takeUpdates();

    const selection = ui.Color.primary.opacity(0.12);
    row.set(.{ .title = "Report.pdf", .fraction = 0.5, .surface = selection });
    try std.testing.expectEqual(selection, row.field(.surface).get());

    var dec = protocol.Decoder.init(rt.takeUpdates());
    var changed: usize = 0;
    while (try dec.next()) |cmd| : (changed += 1) try std.testing.expect(cmd == .set_signal);
    try std.testing.expectEqual(@as(usize, 3), changed);

    row.set(.{ .title = "Report.pdf", .fraction = 0.75, .surface = selection });
    dec = protocol.Decoder.init(rt.takeUpdates());
    try std.testing.expectEqual(row.field(.fraction).id, (try dec.next()).?.set_signal.id);
    try std.testing.expectEqual(@as(?protocol.Command, null), try dec.next());
}

test "children may be a tuple or a slice, and null children are skipped" {
    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    var show_cancel = false;
    _ = &show_cancel;
    const cells = [_]ui.Node{ ui.Text(scope, .{ .text = "a" }), ui.Text(scope, .{ .text = "b" }) };
    _ = rt.takeUpdates();
    const row = ui.Row(scope, .{}, .{
        if (show_cancel) ui.Button(scope, .{ .text = "Cancel" }, .{}) else null,
        ui.Column(scope, .{}, &cells),
        ui.Button(scope, .{ .text = "OK" }, .{}),
    });

    var dec = protocol.Decoder.init(rt.takeUpdates());
    var row_children: u32 = 0;
    var cell_children: u32 = 0;
    while (try dec.next()) |cmd| {
        if (cmd != .insert_child) continue;
        if (cmd.insert_child.parent == row.id) {
            try std.testing.expectEqual(row_children, cmd.insert_child.index);
            row_children += 1;
        } else {
            try std.testing.expectEqual(cells[cell_children].id, cmd.insert_child.child);
            cell_children += 1;
        }
    }
    try std.testing.expectEqual(@as(u32, 2), row_children);
    try std.testing.expectEqual(@as(u32, 2), cell_children);
}

const Item = struct {
    name: []const u8,
    selected: bool = false,
};

fn renderItem(_: void, scope: *ui.Scope, _: u64, row: ui.Record(Item)) ui.Node {
    return ui.Toggle(scope, .{ .text = row.field(.name), .checked = row.field(.selected) });
}

test "ForEach list keeps stable node identities across insertions and removals" {
    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    const list = ui.List(Item).init(scope);
    const list_node = ui.ForEach(scope, list, {}, renderItem);
    rt.setRoot(list_node);
    const empty_signals = rt.signals.count();
    _ = rt.takeUpdates();

    const k1 = list.append(.{ .name = "Alpha" });
    _ = list.append(.{ .name = "Beta" });
    try std.testing.expectEqual(@as(usize, 2), list.count());

    var dec = protocol.Decoder.init(rt.takeUpdates());
    var inserted: [2]protocol.NodeId = .{ .none, .none };
    var idx: usize = 0;
    while (try dec.next()) |cmd| {
        if (cmd == .insert_child) {
            inserted[idx] = cmd.insert_child.child;
            idx += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 2), idx);
    try std.testing.expect(inserted[0] != inserted[1]);

    // Removing the first row destroys only its node and signals; the second row is untouched.
    list.remove(k1);
    try std.testing.expectEqual(@as(usize, 1), list.count());
    try std.testing.expectEqualStrings("Beta", list.at(0).field(.name).get());

    var saw_remove = false;
    var saw_destroy_node = false;
    var destroyed_signals: usize = 0;
    var dec2 = protocol.Decoder.init(rt.takeUpdates());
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
            .destroy_signal => destroyed_signals += 1,
            else => {},
        }
    }
    try std.testing.expect(saw_remove and saw_destroy_node);
    try std.testing.expectEqual(@as(usize, 2), destroyed_signals);

    // A removed row leaves nothing behind in the runtime.
    list.removeAt(0);
    try std.testing.expectEqual(empty_signals, rt.signals.count());
    try std.testing.expectEqual(@as(usize, 0), rt.actions.count());
}

test "reconcile reuses rows by key, moves them, and drops the rest" {
    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    const list = ui.List(Item).init(scope);
    const list_node = ui.ForEach(scope, list, {}, renderItem);
    list.reconcile(&.{ .{ .name = "a" }, .{ .name = "b" }, .{ .name = "c" } }, .name);
    const a = list.at(0);
    const c = list.at(2);
    c.field(.selected).set(true);
    const ids_before = rt.next_id;
    _ = rt.takeUpdates();

    list.reconcile(&.{ .{ .name = "c", .selected = true }, .{ .name = "a" } }, .name);
    try std.testing.expectEqual(@as(usize, 2), list.count());
    try std.testing.expectEqual(c.ids, list.at(0).ids);
    try std.testing.expectEqual(a.ids, list.at(1).ids);
    try std.testing.expectEqual(ids_before, rt.next_id);

    var moved: usize = 0;
    var removed: usize = 0;
    var dec = protocol.Decoder.init(rt.takeUpdates());
    while (try dec.next()) |cmd| {
        switch (cmd) {
            .insert_child => |insert| {
                try std.testing.expectEqual(list_node.id, insert.parent);
                try std.testing.expectEqual(@as(u32, 0), insert.index);
                moved += 1;
            },
            .remove_child => removed += 1,
            .set_signal => |set| if (set.id != list.state.count.id) return error.UnchangedFieldWasSet,
            else => {},
        }
    }
    try std.testing.expectEqual(@as(usize, 1), moved);
    try std.testing.expectEqual(@as(usize, 2), removed);

    list.reconcile(&.{}, .name);
    try std.testing.expectEqual(@as(usize, 0), list.count());
}

test "C ABI end-to-end command stream and dispatch" {
    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();

    const State = struct {
        name: ui.Signal([]const u8),
        active: ui.Signal(bool),

        fn computeLabel(self: *@This(), arena: std.mem.Allocator) ![]const u8 {
            if (self.active.get()) return std.fmt.allocPrint(arena, "Active: {s}", .{self.name.get()});
            return std.fmt.allocPrint(arena, "Idle: {s}", .{self.name.get()});
        }

        fn activate(self: *@This()) void {
            self.active.set(true);
        }
    };

    const scope = rt.rootScope();
    var state = State{
        .name = scope.signal([]const u8, "Guest"),
        .active = scope.signal(bool, false),
    };
    const label = scope.computed([]const u8, &state, State.computeLabel);
    const act = scope.action(&state, State.activate);

    const root = ui.Column(scope, .{}, .{
        ui.Text(scope, .{ .text = label }),
        ui.TextField(scope, .{ .text = state.name, .placeholder = "Name" }),
        ui.Button(scope, .{ .text = "Apply", .on_click = act }, .{}),
    });
    rt.setRoot(root);

    var len: usize = 0;
    var dec = protocol.Decoder.init(c_abi.rui_take_updates(rt, &len)[0..len]);
    var saw_root = false;
    while (try dec.next()) |cmd| {
        if (cmd == .set_root) saw_root = cmd.set_root == root.id;
    }
    try std.testing.expect(saw_root);
    _ = c_abi.rui_take_updates(rt, &len);
    try std.testing.expectEqual(@as(usize, 0), len);

    const new_name = "Linus";
    c_abi.rui_set_signal_string(rt, @backingInt(state.name.id), new_name.ptr, new_name.len);
    // The renderer may not write a computed signal or a value of the wrong type.
    c_abi.rui_set_signal_string(rt, @backingInt(label.id), new_name.ptr, new_name.len);
    c_abi.rui_set_signal_bool(rt, @backingInt(state.name.id), true);
    c_abi.rui_dispatch(rt, @backingInt(act.id), null, 0);

    var saw_updated = false;
    dec = protocol.Decoder.init(c_abi.rui_take_updates(rt, &len)[0..len]);
    while (try dec.next()) |cmd| {
        if (cmd == .set_signal and cmd.set_signal.id == label.id) {
            saw_updated = std.mem.eql(u8, cmd.set_signal.value.string, "Active: Linus");
        }
    }
    try std.testing.expect(saw_updated);
}

test "Runtime.destroy called inside Runtime.dispatch defers teardown safely without leaks" {
    const rt = ui.Runtime.create(std.testing.allocator);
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
    const act = scope.action(&ctx, Ctx.close);
    rt.dispatch(act.id, "");
    try std.testing.expect(ctx.closed);
}

test "Bytes signals, Image, ContextMenu, MenuItem, hover, and reveal round-trip" {
    const rt = ui.Runtime.create(std.testing.allocator);
    defer rt.destroy();
    const scope = rt.rootScope();

    const raw_png = "\x89PNG\r\n\x1a\n\xff\x00\xfe";
    const img_bytes = scope.signal(ui.Bytes, .{ .data = raw_png });
    const hovered = scope.signal(bool, false);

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
    const menu_act = scope.action(&state, State.onMenu);
    const hover_act = scope.action(&state, State.onHover);

    const img = ui.Image(scope, .{
        .bytes = img_bytes,
        .icon = "globe",
        .size = 16,
        .clip_circle = true,
        .scale = 0.75,
    });
    const row_btn = ui.Button(scope, .{
        .style = .plain,
        .spacing = 8,
        .padding_h = 12,
        .padding_v = 6,
        .background = ui.Color.adaptive(ui.Color.hex(0xE0E0E0).mix(.window, 0.06), ui.Color.hex(0xC2C2C2).mix(.window, 0.06)),
        .border_width = 2,
        .border_color = .accent,
        .animated = true,
        .content_shape_rect = true,
        .hovered = hovered,
        .on_hover = hover_act,
    }, .{
        img,
        ui.Progress(scope, .{ .indeterminate = true, .style = .ring, .color = .accent }),
        ui.Text(scope, .{ .text = "Tab Title", .color = ui.Color.hex(0x141414) }),
    });
    const ctx_menu = ui.ContextMenu(scope, .{}, row_btn, .{
        ui.MenuItem(scope, .{ .text = "Close Tab", .icon = "xmark", .on_click = menu_act }),
        ui.Divider(scope),
        ui.MenuItem(scope, .{ .text = "Vertical Tabs", .checked = true, .on_click = menu_act }),
    });
    const scroll = ui.Scroll(scope, .{
        .axis = .vertical,
        .shows_indicators = false,
    }, .{ctx_menu});
    rt.setRoot(scroll);

    var dec = protocol.Decoder.init(rt.takeUpdates());
    var saw_bytes_create = false;
    var saw_image_node = false;
    var saw_menu_node = false;
    var colors: usize = 0;
    while (try dec.next()) |cmd| {
        switch (cmd) {
            .create_signal => |cs| if (cs.id == img_bytes.id) {
                try std.testing.expectEqualSlices(u8, raw_png, cs.value.bytes);
                saw_bytes_create = true;
            },
            .set_prop => |set| if (set.node == row_btn.id) switch (set.prop) {
                // A colour crosses the wire whole: both appearances, the blend and the opacity.
                .background => {
                    try std.testing.expectEqual(protocol.SystemColor.window, set.value.color.dark.toward.system);
                    try std.testing.expectEqual(@as(u8, 0xC2), set.value.color.dark.base.red);
                    try std.testing.expectEqual(@as(f64, 0.06), set.value.color.light.mix);
                    colors += 1;
                },
                .border_color => {
                    try std.testing.expectEqual(ui.Color.accent, set.value.color);
                    colors += 1;
                },
                else => {},
            },
            .create_node => |cn| {
                if (cn.kind == .image) saw_image_node = true;
                if (cn.kind == .context_menu) saw_menu_node = true;
            },
            else => {},
        }
    }
    try std.testing.expect(saw_bytes_create and saw_image_node and saw_menu_node);
    try std.testing.expectEqual(@as(usize, 2), colors);

    img_bytes.set(.{ .data = raw_png });
    try std.testing.expectEqual(@as(usize, 0), rt.takeUpdates().len);

    const updated_png = "\x89PNG\x01\x02";
    c_abi.rui_set_signal_bytes(rt, @backingInt(img_bytes.id), updated_png.ptr, updated_png.len);
    try std.testing.expectEqualSlices(u8, updated_png, img_bytes.get().data);

    _ = rt.takeUpdates();
    rt.reveal(img);
    rt.reveal(img);
    dec = protocol.Decoder.init(rt.takeUpdates());
    try std.testing.expectEqual(img.id, (try dec.next()).?.reveal);
    try std.testing.expectEqual(img.id, (try dec.next()).?.reveal);

    rt.dispatch(menu_act.id, "");
    rt.dispatch(hover_act.id, &.{1});
    try std.testing.expectEqual(@as(usize, 1), state.menu_clicks);
    try std.testing.expectEqual(@as(usize, 1), state.hover_events);
}
