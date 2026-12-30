//! Test-only graph that exercises every rui primitive and binding for renderer tests.
const std = @import("std");
const ui = @import("root.zig");
const protocol = ui.protocol;

const Item = struct {
    title: []const u8,
    done: bool,
};

const RemoveCtx = struct {
    fixture: *TestFixture,
    key: u64,
};

const RevealCtx = struct {
    runtime: *ui.Runtime,
    node: ui.Node,
};

const TestFixture = struct {
    name: ui.Signal([]const u8),
    active: ui.Signal(bool),
    count: ui.Signal(i64),
    quantity: ui.Signal(f64),
    scale: ui.Signal(f64),
    mode: ui.Signal(i64),
    draft: ui.Signal([]const u8),
    favicon: ui.Signal(ui.Bytes),
    tab_hovered: ui.Signal(bool),
    items: ui.List(Item),

    fn create(allocator: std.mem.Allocator) *ui.Runtime {
        const runtime = ui.Runtime.create(allocator);
        const scope = runtime.rootScope();
        const fixture = scope.create(TestFixture);
        fixture.* = .{
            .name = scope.signal([]const u8, "Guest"),
            .active = scope.signal(bool, false),
            .count = scope.signal(i64, 0),
            .quantity = scope.signal(f64, 1),
            .scale = scope.signal(f64, 1.0),
            .mode = scope.signal(i64, 0),
            .draft = scope.signal([]const u8, ""),
            .favicon = scope.signal(ui.Bytes, .{}),
            .tab_hovered = scope.signal(bool, false),
            .items = .init(scope),
        };
        runtime.setRoot(fixture.buildView(scope));
        for ([_]Item{ .{ .title = "first", .done = true }, .{ .title = "second", .done = false }, .{ .title = "third", .done = false } }) |item| {
            _ = fixture.items.append(item);
        }
        return runtime;
    }

    fn buildView(self: *TestFixture, scope: *ui.Scope) ui.Node {
        const activate_action = scope.action(self, activate);
        const inc_action = scope.action(self, increment);
        const add_action = scope.action(self, addDraft);

        const summary = ui.Column(scope, .{ .spacing = 8, .padding = 12, .background = .control, .corner_radius = 8 }, .{
            ui.Text(scope, .{ .text = scope.computed([]const u8, self, computeSummary) }),
            ui.Progress(scope, .{ .fraction = scope.computed(f64, self, computeProgressFraction) }),
            ui.Row(scope, .{ .spacing = 8 }, .{
                ui.TextField(scope, .{ .text = self.draft, .placeholder = "New item", .on_submit = add_action }),
                ui.Button(scope, .{ .text = "Add", .enabled = scope.computed(bool, self, computeCanAdd), .on_click = add_action }, .{}),
            }),
            ui.ForEach(scope, self.items, self, renderItem),
        });

        return ui.Scroll(scope, .{ .axis = .vertical, .edge_fade = 12, .style = .plain }, .{
            ui.Column(scope, .{ .spacing = 12, .padding = 16 }, .{
                ui.Column(scope, .{ .spacing = 8, .padding = 12 }, .{
                    ui.Stack(scope, .{ .alignment = .leading }, .{
                        ui.Label(scope, .{ .text = "fixture", .icon = "sparkles" }),
                    }),
                    ui.ContextMenu(scope, .{}, ui.Button(scope, .{
                        .style = .plain,
                        .spacing = 6,
                        .padding_h = 8,
                        .padding_v = 4,
                        .background = ui.Color.adaptive(ui.Color.window.mix(.primary, 0.18), ui.Color.window.mix(.primary, 0.22)),
                        .border_color = ui.Color.hex(0x1F66DB).opacity(0.5),
                        .corner_radius = 12,
                        .hovered = self.tab_hovered,
                        .on_click = inc_action,
                    }, .{
                        ui.Image(scope, .{ .bytes = self.favicon, .icon = "globe", .size = 16, .clip_circle = true }),
                        ui.Progress(scope, .{ .indeterminate = true, .style = .ring, .width = 16, .height = 16 }),
                        ui.Text(scope, .{ .text = scope.computed([]const u8, self, computeGreeting) }),
                    }), .{
                        ui.MenuItem(scope, .{ .text = "Increment", .icon = "plus", .on_click = inc_action }),
                    }),
                    ui.Divider(scope),
                    ui.If(scope, self.active, .{
                        .then = ui.Row(scope, .{ .spacing = 8 }, .{
                            ui.Icon(scope, .{ .icon = "checkmark.circle" }),
                            ui.Button(scope, .{ .text = "Deactivate", .on_click = scope.action(self, deactivate) }, .{}),
                        }),
                        .otherwise = ui.Column(scope, .{ .spacing = 8 }, .{
                            ui.TextField(scope, .{ .text = self.name, .placeholder = "Name", .on_submit = activate_action }),
                            ui.Button(scope, .{ .text = "Activate", .on_click = activate_action }, .{}),
                        }),
                    }),
                }),
                ui.Column(scope, .{ .spacing = 8 }, .{
                    ui.Text(scope, .{ .text = "Controls", .weight = .semibold, .color = .secondary }),
                    ui.Row(scope, .{ .spacing = 8 }, .{
                        ui.Button(scope, .{ .text = "-", .enabled = scope.computed(bool, self, computeCanDecrement), .on_click = scope.action(self, decrement) }, .{}),
                        ui.Text(scope, .{ .text = scope.computed([]const u8, self, computeCountLabel) }),
                        ui.Badge(scope, .{ .text = scope.computed([]const u8, self, computeParityLabel) }),
                        ui.Button(scope, .{ .text = "+", .on_click = inc_action }, .{}),
                        ui.Stepper(scope, .{ .text = "Quantity", .value = self.quantity, .min = 0, .max = 100 }),
                    }),
                    ui.Row(scope, .{ .spacing = 8 }, .{
                        ui.Text(scope, .{ .text = scope.computed([]const u8, self, computeScaleLabel) }),
                        ui.Slider(scope, .{ .value = self.scale, .min = 0.5, .max = 2.0, .step = 0.25 }),
                        ui.Badge(scope, .{ .text = scope.computed([]const u8, self, computeModeLabel) }),
                        ui.Picker(scope, .{ .text = "Mode", .selection = self.mode }, .{
                            ui.PickerOption(scope, .{ .text = "Alpha", .tag = 0 }),
                            ui.PickerOption(scope, .{ .text = "Beta", .tag = 1 }),
                        }),
                    }),
                    ui.Link(scope, .{ .text = "Link", .url = "https://example.test" }),
                    ui.Button(scope, .{ .text = "Reveal Summary", .on_click = scope.action(RevealCtx{ .runtime = scope.runtime, .node = summary }, revealNode) }, .{}),
                }),
                summary,
            }),
        });
    }

    fn renderItem(self: *TestFixture, scope: *ui.Scope, key: u64, item: ui.Record(Item)) ui.Node {
        return ui.Row(scope, .{ .spacing = 8 }, .{
            ui.Toggle(scope, .{ .text = item.field(.title), .checked = item.field(.done) }),
            ui.Spacer(scope),
            ui.Button(scope, .{ .text = "Remove", .on_click = scope.action(RemoveCtx{ .fixture = self, .key = key }, removeItem) }, .{}),
        });
    }

    fn doneCount(self: *TestFixture) usize {
        var done: usize = 0;
        for (0..self.items.count()) |index| done += @intFromBool(self.items.at(index).field(.done).get());
        return done;
    }

    fn computeGreeting(self: *TestFixture, arena: std.mem.Allocator) ![]const u8 {
        return std.fmt.allocPrint(arena, "{s}: {s}", .{ if (self.active.get()) "Active" else "Idle", self.name.get() });
    }

    fn computeCountLabel(self: *TestFixture, arena: std.mem.Allocator) ![]const u8 {
        return std.fmt.allocPrint(arena, "{d}", .{self.count.get()});
    }

    fn computeParityLabel(self: *TestFixture) []const u8 {
        return if (@mod(self.count.get(), 2) == 0) "even" else "odd";
    }

    fn computeCanDecrement(self: *TestFixture) bool {
        return self.count.get() > 0;
    }

    fn computeScaleLabel(self: *TestFixture, arena: std.mem.Allocator) ![]const u8 {
        return std.fmt.allocPrint(arena, "{d}%", .{@as(i64, @intFromFloat(@round(self.scale.get() * 100.0)))});
    }

    fn computeProgressFraction(self: *TestFixture) f64 {
        const total = self.items.count();
        if (total == 0) return 0;
        return @as(f64, @floatFromInt(self.doneCount())) / @as(f64, @floatFromInt(total));
    }

    fn computeModeLabel(self: *TestFixture) []const u8 {
        return switch (self.mode.get()) {
            0 => "Alpha",
            1 => "Beta",
            else => "Other",
        };
    }

    fn computeCanAdd(self: *TestFixture) bool {
        return std.mem.trim(u8, self.draft.get(), " \t\r\n").len > 0;
    }

    fn computeSummary(self: *TestFixture, arena: std.mem.Allocator) ![]const u8 {
        return std.fmt.allocPrint(arena, "{d}/{d}", .{ self.doneCount(), self.items.count() });
    }

    fn activate(self: *TestFixture) void {
        self.active.set(true);
    }

    fn deactivate(self: *TestFixture) void {
        self.active.set(false);
    }

    fn increment(self: *TestFixture) void {
        self.count.set(self.count.get() + 1);
    }

    fn decrement(self: *TestFixture) void {
        if (self.count.get() > 0) self.count.set(self.count.get() - 1);
    }

    fn addDraft(self: *TestFixture) void {
        const title = std.mem.trim(u8, self.draft.get(), " \t\r\n");
        if (title.len == 0) return;
        _ = self.items.append(.{ .title = title, .done = false });
        self.draft.set("");
    }

    fn removeItem(ctx: RemoveCtx) void {
        ctx.fixture.items.remove(ctx.key);
    }

    fn revealNode(ctx: RevealCtx) void {
        ctx.runtime.reveal(ctx.node);
    }
};

/// Every protocol enum as `Name: tag=value ...` lines, so a renderer's test can
/// prove its own copy of the enums matches.
const schema = blk: {
    @setEvalBranchQuota(100_000);
    var text: []const u8 = "";
    for (.{ protocol.Op, protocol.ValueType, protocol.NodeKind, protocol.Prop, protocol.Event, protocol.Alignment, protocol.FontWeight, protocol.Axis, protocol.ControlStyle, protocol.SystemColor }) |E| {
        text = text ++ @typeName(E)[std.mem.findScalarLast(u8, @typeName(E), '.').? + 1 ..] ++ ":";
        for (std.meta.fieldNames(E)) |name| text = text ++ std.fmt.comptimePrint(" {s}={d}", .{ name, @backingInt(@field(E, name)) });
        text = text ++ "\n";
    }
    break :blk text;
};

export fn rui_test_fixture_create() callconv(.c) *ui.Runtime {
    return TestFixture.create(std.heap.c_allocator);
}

/// Two labels with a spacer between them, for checking how a row shares its width.
export fn rui_test_spacer_row_create() callconv(.c) *ui.Runtime {
    const runtime = ui.Runtime.create(std.heap.c_allocator);
    const scope = runtime.rootScope();
    runtime.setRoot(ui.Row(scope, .{ .spacing = 12 }, .{
        ui.Text(scope, .{ .text = "Background Tab" }),
        ui.Spacer(scope),
        ui.Text(scope, .{ .text = "Switch to Tab" }),
    }));
    return runtime;
}

export fn rui_test_schema(len: *usize) callconv(.c) [*]const u8 {
    len.* = schema.len;
    return schema.ptr;
}
