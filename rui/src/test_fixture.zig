//! Test-only graph fixture exercising all rui view primitives and bindings for SwiftUI backend tests.
const std = @import("std");
const ui = @import("root.zig");
const c_abi = @import("c_abi.zig");

comptime {
    _ = c_abi;
}

const Item = struct {
    title: []u8,
    initial_done: bool,
    done: ?ui.Signal(bool) = null,
};

const RemoveCtx = struct {
    fixture: *TestFixture,
    key: u64,
};

const TestFixture = struct {
    allocator: std.mem.Allocator,
    runtime: *ui.Runtime,

    name: ui.Signal([]const u8),
    secret: ui.Signal([]const u8),
    notes: ui.Signal([]const u8),
    active: ui.Signal(bool),
    count: ui.Signal(i64),
    scale: ui.Signal(f64),
    mode: ui.Signal(i64),
    draft: ui.Signal([]const u8),
    favicon: ui.Signal(ui.Bytes),
    tab_hovered: ui.Signal(bool),
    scroll_target: ui.Signal(i64),
    items: ui.List(Item),

    greeting: ui.Computed([]const u8),
    count_label: ui.Computed([]const u8),
    parity_label: ui.Computed([]const u8),
    can_decrement: ui.Computed(bool),
    scale_label: ui.Computed([]const u8),
    progress_fraction: ui.Computed(f64),
    mode_label: ui.Computed([]const u8),
    can_add: ui.Computed(bool),
    summary: ui.Computed([]const u8),

    fn create(allocator: std.mem.Allocator) !*ui.Runtime {
        const runtime = try ui.Runtime.create(allocator);
        errdefer runtime.destroy();

        const fixture = try allocator.create(TestFixture);
        errdefer allocator.destroy(fixture);

        const scope = runtime.rootScope();
        fixture.* = .{
            .allocator = allocator,
            .runtime = runtime,
            .name = try scope.signal([]const u8, "Guest"),
            .secret = try scope.signal([]const u8, ""),
            .notes = try scope.signal([]const u8, "notes"),
            .active = try scope.signal(bool, false),
            .count = try scope.signal(i64, 0),
            .scale = try scope.signal(f64, 1.0),
            .mode = try scope.signal(i64, 0),
            .draft = try scope.signal([]const u8, ""),
            .favicon = try scope.signal(ui.Bytes, .{}),
            .tab_hovered = try scope.signal(bool, false),
            .scroll_target = try scope.signal(i64, 0),
            .items = try ui.List(Item).init(scope),
            .greeting = undefined,
            .count_label = undefined,
            .parity_label = undefined,
            .can_decrement = undefined,
            .scale_label = undefined,
            .progress_fraction = undefined,
            .mode_label = undefined,
            .can_add = undefined,
            .summary = undefined,
        };
        runtime.attachOwner(fixture, TestFixture.deinitOwner);

        fixture.greeting = try scope.computed([]const u8, fixture, computeGreeting);
        fixture.count_label = try scope.computed([]const u8, fixture, computeCountLabel);
        fixture.parity_label = try scope.computed([]const u8, fixture, computeParityLabel);
        fixture.can_decrement = try scope.computed(bool, fixture, computeCanDecrement);
        fixture.scale_label = try scope.computed([]const u8, fixture, computeScaleLabel);
        fixture.progress_fraction = try scope.computed(f64, fixture, computeProgressFraction);
        fixture.mode_label = try scope.computed([]const u8, fixture, computeModeLabel);
        fixture.can_add = try scope.computed(bool, fixture, computeCanAdd);
        fixture.summary = try scope.computed([]const u8, fixture, computeSummary);

        const root = try fixture.buildView(scope);
        try runtime.setRoot(root);

        try fixture.appendItem("first", true);
        try fixture.appendItem("second", false);
        try fixture.appendItem("third", false);

        return runtime;
    }

    fn deinitOwner(raw: *anyopaque, allocator: std.mem.Allocator) void {
        const self: *TestFixture = @ptrCast(@alignCast(raw));
        for (self.items.itemsMut()) |entry| {
            self.allocator.free(entry.value.title);
        }
        self.items.deinit();
        allocator.destroy(self);
    }

    fn buildView(self: *TestFixture, scope: *ui.Scope) std.mem.Allocator.Error!ui.Node {
        const activate_action = try scope.action(self, activate);
        const deactivate_action = try scope.action(self, deactivate);
        const inc_action = try scope.action(self, increment);
        const dec_action = try scope.action(self, decrement);
        const add_action = try scope.action(self, addDraft);

        return try ui.Scroll(scope, .{ .axis = .vertical, .scroll_to = self.scroll_target.bind() }, .{
            try ui.Column(scope, .{ .spacing = 12, .padding = 16 }, .{
                try ui.Card(scope, .{ .spacing = 8, .padding = 12, .anchor_id = 1 }, .{
                    try ui.Label(scope, .{ .text = "fixture", .icon = "sparkles" }),
                    try ui.ContextMenu(scope, .{}, try ui.ButtonContent(scope, .{
                        .style = .plain,
                        .spacing = 6,
                        .padding_h = 8,
                        .padding_v = 4,
                        .background = .glass,
                        .corner_radius = 12,
                        .hovered = self.tab_hovered.bind(),
                        .on_click = inc_action,
                    }, .{
                        try ui.Image(scope, .{ .bytes = self.favicon.bind(), .fallback_icon = "globe", .size = 16, .clip_circle = true }),
                        try ui.Progress(scope, .{ .indeterminate = true, .style = .ring, .width = 16, .height = 16 }),
                        try ui.Text(scope, .{ .text = self.greeting.bind() }),
                    }), .{
                        try ui.MenuItem(scope, .{ .text = "Increment", .icon = "plus", .on_click = inc_action }),
                    }),
                    try ui.Divider(scope),
                    try ui.If(scope, self.active.bind(), .{
                        .then = try ui.Row(scope, .{ .spacing = 8 }, .{
                            try ui.Icon(scope, .{ .name = "checkmark.circle" }),
                            try ui.Button(scope, .{ .text = "Deactivate", .on_click = deactivate_action }),
                        }),
                        .otherwise = try ui.Column(scope, .{ .spacing = 8 }, .{
                            try ui.TextField(scope, .{
                                .text = self.name.bind(),
                                .placeholder = "Name",
                                .on_submit = activate_action,
                            }),
                            try ui.SecureField(scope, .{
                                .text = self.secret.bind(),
                                .placeholder = "Secret",
                            }),
                            try ui.Button(scope, .{ .text = "Activate", .on_click = activate_action }),
                        }),
                    }),
                }),
                try ui.Section(scope, .{ .title = "Controls", .expanded = true }, .{
                    try ui.Row(scope, .{ .spacing = 8 }, .{
                        try ui.Button(scope, .{ .text = "-", .enabled = self.can_decrement.bind(), .on_click = dec_action }),
                        try ui.Text(scope, .{ .text = self.count_label.bind() }),
                        try ui.Badge(scope, .{ .text = self.parity_label.bind() }),
                        try ui.Button(scope, .{ .text = "+", .on_click = inc_action }),
                        try ui.Stepper(scope, .{ .text = "Count", .value = self.count.bind(), .min = 0, .max = 100 }),
                    }),
                    try ui.Grid(scope, .{ .columns = 2, .spacing = 8 }, .{
                        try ui.Text(scope, .{ .text = self.scale_label.bind() }),
                        try ui.Slider(scope, .{ .value = self.scale.bind(), .min = 0.5, .max = 2.0, .step = 0.25 }),
                        try ui.Badge(scope, .{ .text = self.mode_label.bind() }),
                        try ui.Picker(scope, .{ .text = "Mode", .selection = self.mode.bind() }, .{
                            try ui.PickerOption(scope, .{ .text = "Alpha", .tag = 0 }),
                            try ui.PickerOption(scope, .{ .text = "Beta", .tag = 1 }),
                        }),
                    }),
                    try ui.TextEditor(scope, .{ .text = self.notes.bind(), .height = 48 }),
                    try ui.Link(scope, .{ .text = "Link", .url = "https://example.test" }),
                }),
                try ui.Card(scope, .{ .spacing = 8, .padding = 12, .anchor_id = 2 }, .{
                    try ui.Text(scope, .{ .text = self.summary.bind() }),
                    try ui.Progress(scope, .{ .fraction = self.progress_fraction.bind() }),
                    try ui.Row(scope, .{ .spacing = 8 }, .{
                        try ui.TextField(scope, .{ .text = self.draft.bind(), .placeholder = "New item", .on_submit = add_action }),
                        try ui.Button(scope, .{ .text = "Add", .enabled = self.can_add.bind(), .on_click = add_action }),
                    }),
                    try ui.ForEach(scope, &self.items, self, renderItem),
                }),
            }),
        });
    }

    fn renderItem(self: *TestFixture, item_scope: *ui.Scope, key: u64, item: *Item) std.mem.Allocator.Error!ui.Node {
        const done = try item_scope.signal(bool, item.initial_done);
        item.done = done;
        const remove_action = try item_scope.action(RemoveCtx{ .fixture = self, .key = key }, removeItem);
        return try ui.Row(item_scope, .{ .spacing = 8 }, .{
            try ui.Toggle(item_scope, .{ .text = item.title, .checked = done.bind() }),
            try ui.Spacer(item_scope),
            try ui.Button(item_scope, .{ .text = "Remove", .on_click = remove_action }),
        });
    }

    fn appendItem(self: *TestFixture, title: []const u8, done: bool) std.mem.Allocator.Error!void {
        const owned = try self.allocator.dupe(u8, title);
        errdefer self.allocator.free(owned);
        _ = try self.items.append(.{ .title = owned, .initial_done = done });
    }

    fn computeGreeting(self: *TestFixture, alloc: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
        if (self.active.get()) return std.fmt.allocPrint(alloc, "Active: {s}", .{self.name.get()});
        return std.fmt.allocPrint(alloc, "Idle: {s}", .{self.name.get()});
    }

    fn computeCountLabel(self: *TestFixture, alloc: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
        return std.fmt.allocPrint(alloc, "{d}", .{self.count.get()});
    }

    fn computeParityLabel(self: *TestFixture) []const u8 {
        return if (@mod(self.count.get(), 2) == 0) "even" else "odd";
    }

    fn computeCanDecrement(self: *TestFixture) bool {
        return self.count.get() > 0;
    }

    fn computeScaleLabel(self: *TestFixture, alloc: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
        const pct: i64 = @intFromFloat(@round(self.scale.get() * 100.0));
        return std.fmt.allocPrint(alloc, "{d}%", .{pct});
    }

    fn computeProgressFraction(self: *TestFixture) f64 {
        const total = self.items.count();
        if (total == 0) return 0.0;
        var done_count: usize = 0;
        for (self.items.entries.items) |entry| {
            if (entry.value.done) |sig| if (sig.get()) {
                done_count += 1;
            };
        }
        return @as(f64, @floatFromInt(done_count)) / @as(f64, @floatFromInt(total));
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

    fn computeSummary(self: *TestFixture, alloc: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
        const total = self.items.count();
        var done_count: usize = 0;
        for (self.items.entries.items) |entry| {
            if (entry.value.done) |sig| if (sig.get()) {
                done_count += 1;
            };
        }
        return std.fmt.allocPrint(alloc, "{d}/{d}", .{ done_count, total });
    }

    fn activate(self: *TestFixture) void {
        self.active.set(true) catch {};
    }

    fn deactivate(self: *TestFixture) void {
        self.active.set(false) catch {};
    }

    fn increment(self: *TestFixture) void {
        self.count.set(self.count.get() + 1) catch {};
    }

    fn decrement(self: *TestFixture) void {
        const cur = self.count.get();
        if (cur > 0) self.count.set(cur - 1) catch {};
    }

    fn addDraft(self: *TestFixture) void {
        const trimmed = std.mem.trim(u8, self.draft.get(), " \t\r\n");
        if (trimmed.len == 0) return;
        self.appendItem(trimmed, false) catch return;
        self.draft.set("") catch {};
    }

    fn removeItem(ctx: RemoveCtx) void {
        if (ctx.fixture.items.removeByKey(ctx.key)) |removed| {
            ctx.fixture.allocator.free(removed.title);
        }
    }
};

pub export fn rui_test_fixture_create() callconv(.c) ?*ui.Runtime {
    return TestFixture.create(std.heap.c_allocator) catch null;
}
