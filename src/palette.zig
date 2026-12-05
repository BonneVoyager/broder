//! Command palette results list, section headings, keycaps, and footer built on `rui`.
//! Filtering mutates signals on a bounded set of persistent row slots without rebuilding the view tree.
const std = @import("std");
const rui = @import("rui");
const rui_host = @import("rui_host.zig");
const o = @import("objc.zig");

pub const suggestions = 3;
pub const capacity = @import("store.zig").Store.search_matches + suggestions;
pub const gutter_width: f64 = 18;
const top_anchor: i64 = @intCast(capacity);

pub const Section = enum {
    tabs,
    navigation,
    web,
    history,
    commands,
    agent,
    bookmarks,

    pub fn heading(self: Section) []const u8 {
        return switch (self) {
            .tabs => "Open Tabs",
            .navigation => "Navigation",
            .web => "Search Web",
            .history => "History",
            .commands => "Commands",
            .agent => "Ask Agent",
            .bookmarks => "Bookmarks",
        };
    }
};

pub const Entry = struct {
    title: []const u8,
    subtitle: []const u8,
    symbol: []const u8,
    section: Section,
    tall: bool,
};

pub const Action = enum {
    open,
    switch_tab,
    run_command,
    search_web,
    ask_agent,
    open_new_tab,

    pub fn title(self: Action) []const u8 {
        return switch (self) {
            .open => "Open",
            .switch_tab => "Switch to Tab",
            .run_command => "Run Command",
            .search_web => "Search Web",
            .ask_agent => "Ask Agent",
            .open_new_tab => "Open New Tab",
        };
    }
};

pub const FooterState = struct {
    service: ?@import("omnibox/bang.zig").Service = null,
    action: Action = .open,
    has_address: bool = false,
    enabled: bool = false,
};

const KeySlot = struct {
    visible: rui.Signal(bool),
    is_enter: rui.Signal(bool),
    text: rui.Signal([]const u8),
};

const Slot = struct {
    owner: *State,
    index: usize,
    click_action: rui.Action,
    visible: rui.Signal(bool),
    show_heading: rui.Signal(bool),
    heading_gap: rui.Signal(bool),
    heading_text: rui.Signal([]const u8),
    tall: rui.Signal(bool),
    row_height: rui.Signal(f64),
    surface: rui.Signal(i64),
    symbol: rui.Signal([]const u8),
    title: rui.Signal([]const u8),
    subtitle: rui.Signal([]const u8),
    show_enter: rui.Signal(bool),
    show_shortcuts: rui.Signal(bool),
    keys: [4]KeySlot,
    selected: bool = false,
    tall_cached: bool = false,
    shortcut_count: usize = 0,

    fn onClick(self: *Slot) void {
        self.owner.on_row(self.owner.ctx, self.index);
    }

    fn setSelected(self: *Slot, selected: bool) void {
        self.selected = selected;
        setInt(self.surface, @intFromEnum(if (selected) rui.Surface.selection else rui.Surface.none));
        setBool(self.show_enter, selected and self.tall_cached);
    }

    fn updateShortcuts(self: *Slot, text: []const u8) void {
        var iterator = (std.unicode.Utf8View.init(text) catch return).iterator();
        var count: usize = 0;
        while (iterator.nextCodepointSlice()) |bytes| {
            if (count == self.keys.len) break;
            const is_enter = std.mem.eql(u8, bytes, "↵");
            setBool(self.keys[count].visible, true);
            setBool(self.keys[count].is_enter, is_enter);
            if (!is_enter) setStr(self.keys[count].text, bytes);
            count += 1;
        }
        for (self.keys[count..]) |key| setBool(key.visible, false);
        self.shortcut_count = count;
        setBool(self.show_shortcuts, !self.tall_cached and count > 0);
    }

    fn update(self: *Slot, entry: Entry, show_heading: bool, heading_gap: bool, selected: bool) void {
        setBool(self.visible, true);
        setBool(self.show_heading, show_heading);
        setBool(self.heading_gap, heading_gap);
        if (show_heading) setStr(self.heading_text, entry.section.heading());
        setStr(self.title, entry.title);
        setStr(self.symbol, entry.symbol);
        const subtitle_changed = !std.mem.eql(u8, self.subtitle.get(), entry.subtitle);
        if (subtitle_changed) setStr(self.subtitle, entry.subtitle);
        const shape_changed = self.tall_cached != entry.tall;
        self.tall_cached = entry.tall;
        setBool(self.tall, entry.tall);
        setFloat(self.row_height, if (entry.tall) 54 else 40);
        if (entry.tall) {
            if (self.shortcut_count != 0) {
                for (self.keys[0..self.shortcut_count]) |key| setBool(key.visible, false);
                self.shortcut_count = 0;
            }
            setBool(self.show_shortcuts, false);
        } else if (subtitle_changed or shape_changed or self.shortcut_count == 0) {
            self.updateShortcuts(entry.subtitle);
        }
        self.setSelected(selected);
    }

    fn hide(self: *Slot) void {
        setBool(self.visible, false);
        self.setSelected(false);
    }
};

const State = struct {
    ctx: ?*anyopaque,
    on_row: *const fn (?*anyopaque, usize) void,
    on_background: *const fn (?*anyopaque) void,
    on_primary: *const fn (?*anyopaque) void,
    slots: [capacity]Slot,
    scroll_target: rui.Signal(i64),
    has_address: rui.Signal(bool),
    primary_enabled: rui.Signal(bool),
    primary_opacity: rui.Signal(f64),
    primary_title: rui.Signal([]const u8),
    background_action: rui.Action,
    primary_action: rui.Action,
    count: usize = 0,
    selected: ?usize = null,
    footer_state: ?FooterState = null,

    fn handleBackground(self: *State) void {
        self.on_background(self.ctx);
    }

    fn handlePrimary(self: *State) void {
        self.on_primary(self.ctx);
    }
};

fn setBool(sig: rui.Signal(bool), val: bool) void {
    if (sig.get() != val) sig.set(val) catch {};
}

fn setInt(sig: rui.Signal(i64), val: i64) void {
    if (sig.get() != val) sig.set(val) catch {};
}

fn setFloat(sig: rui.Signal(f64), val: f64) void {
    if (sig.get() != val) sig.set(val) catch {};
}

fn setStr(sig: rui.Signal([]const u8), val: []const u8) void {
    if (!std.mem.eql(u8, sig.get(), val)) sig.set(val) catch {};
}

fn buildIconKeycap(scope: *rui.Scope, icon_name: []const u8, visible: anytype) std.mem.Allocator.Error!rui.Node {
    return rui.Stack(scope, .{
        .width = 22,
        .height = 22,
        .background = .keycap,
        .corner_radius = 5,
        .border_opacity = 0.16,
        .visible = visible,
    }, .{
        try rui.Icon(scope, .{
            .name = icon_name,
            .size = 11,
            .weight = .medium,
            .color = .secondary,
        }),
    });
}

fn buildTextKeycap(scope: *rui.Scope, text: anytype) std.mem.Allocator.Error!rui.Node {
    return rui.Stack(scope, .{
        .min_width = 22,
        .height = 22,
        .padding_h = 5,
        .background = .keycap,
        .corner_radius = 5,
        .border_opacity = 0.16,
    }, .{
        try rui.Text(scope, .{
            .text = text,
            .font_size = 11,
            .weight = .medium,
            .monospaced = true,
            .color = .secondary,
            .alignment = .center,
            .line_limit = 1,
        }),
    });
}

fn buildDynamicKeycap(scope: *rui.Scope, key: *const KeySlot) std.mem.Allocator.Error!rui.Node {
    return rui.Stack(scope, .{ .visible = key.visible.bind() }, .{
        try rui.If(scope, key.is_enter.bind(), .{
            .then = try buildIconKeycap(scope, "return", true),
            .otherwise = try buildTextKeycap(scope, key.text.bind()),
        }),
    });
}

fn buildSlotNode(scope: *rui.Scope, slot: *const Slot) std.mem.Allocator.Error!rui.Node {
    return rui.Column(scope, .{
        .spacing = 4,
        .alignment = .leading,
        .visible = slot.visible.bind(),
        .max_width = rui.infinity,
        .anchor_id = @as(i64, @intCast(slot.index)),
    }, .{
        try rui.Column(scope, .{
            .height = 10,
            .visible = slot.heading_gap.bind(),
        }, .{}),
        try rui.Row(scope, .{
            .padding_h = 12,
            .visible = slot.show_heading.bind(),
        }, .{
            try rui.Text(scope, .{
                .text = slot.heading_text.bind(),
                .font_size = 11,
                .weight = .medium,
                .color = .secondary,
                .line_limit = 1,
            }),
        }),
        try rui.ButtonContent(scope, .{
            .style = .plain,
            .on_click = slot.click_action,
            .accessibility_label = slot.title.bind(),
            .background = slot.surface.bind(),
            .corner_radius = 10,
            .content_shape_rect = true,
            .height = slot.row_height.bind(),
            .max_width = rui.infinity,
        }, .{
            try rui.Row(scope, .{
                .spacing = 12,
                .alignment = .center,
                .padding_h = 12,
                .height = slot.row_height.bind(),
                .max_width = rui.infinity,
            }, .{
                try rui.Icon(scope, .{
                    .name = slot.symbol.bind(),
                    .size = 15,
                    .color = .secondary,
                    .width = 24,
                    .height = 24,
                }),
                try rui.Column(scope, .{
                    .spacing = 2,
                    .alignment = .leading,
                    .max_width = rui.infinity,
                }, .{
                    try rui.Text(scope, .{
                        .text = slot.title.bind(),
                        .font_size = 14,
                        .weight = .medium,
                        .line_limit = 1,
                    }),
                    try rui.Text(scope, .{
                        .text = slot.subtitle.bind(),
                        .font_size = 12,
                        .color = .secondary,
                        .line_limit = 1,
                        .visible = slot.tall.bind(),
                    }),
                }),
                try buildIconKeycap(scope, "return", slot.show_enter.bind()),
                try rui.Row(scope, .{
                    .spacing = 4,
                    .alignment = .center,
                    .visible = slot.show_shortcuts.bind(),
                }, .{
                    try buildDynamicKeycap(scope, &slot.keys[0]),
                    try buildDynamicKeycap(scope, &slot.keys[1]),
                    try buildDynamicKeycap(scope, &slot.keys[2]),
                    try buildDynamicKeycap(scope, &slot.keys[3]),
                }),
            }),
        }),
    });
}

pub const View = struct {
    allocator: std.mem.Allocator,
    state: *State,
    host: rui_host.Host,

    pub fn init(
        allocator: std.mem.Allocator,
        context: anytype,
        comptime rowClicked: anytype,
        comptime backgroundClicked: anytype,
        comptime primaryClicked: anytype,
    ) !View {
        const Context = @TypeOf(context);
        const Callbacks = struct {
            fn onRow(raw: ?*anyopaque, index: usize) void {
                const typed: Context = @ptrCast(@alignCast(raw.?));
                rowClicked(typed, index);
            }
            fn onBackground(raw: ?*anyopaque) void {
                const typed: Context = @ptrCast(@alignCast(raw.?));
                backgroundClicked(typed);
            }
            fn onPrimary(raw: ?*anyopaque) void {
                const typed: Context = @ptrCast(@alignCast(raw.?));
                primaryClicked(typed);
            }
        };
        return initErased(
            allocator,
            @ptrCast(context),
            Callbacks.onRow,
            Callbacks.onBackground,
            Callbacks.onPrimary,
        );
    }

    fn initErased(
        allocator: std.mem.Allocator,
        ctx: ?*anyopaque,
        on_row: *const fn (?*anyopaque, usize) void,
        on_background: *const fn (?*anyopaque) void,
        on_primary: *const fn (?*anyopaque) void,
    ) !View {
        const rt = try rui.Runtime.create(allocator);
        errdefer rt.destroy();

        const state = try allocator.create(State);
        errdefer allocator.destroy(state);

        const scope = rt.rootScope();
        state.* = .{
            .ctx = ctx,
            .on_row = on_row,
            .on_background = on_background,
            .on_primary = on_primary,
            .slots = undefined,
            .scroll_target = try scope.signal(i64, top_anchor),
            .has_address = try scope.signal(bool, false),
            .primary_enabled = try scope.signal(bool, false),
            .primary_opacity = try scope.signal(f64, 0.4),
            .primary_title = try scope.signal([]const u8, Action.open.title()),
            .background_action = try scope.action(state, State.handleBackground),
            .primary_action = try scope.action(state, State.handlePrimary),
        };

        const anchor_node = try rui.Column(scope, .{ .height = 0, .anchor_id = top_anchor }, .{});
        const rows_column = try rui.Column(scope, .{
            .spacing = 2,
            .alignment = .leading,
            .padding_v = 12,
            .max_width = rui.infinity,
        }, .{anchor_node});

        for (&state.slots, 0..) |*slot, i| {
            var keys: [4]KeySlot = undefined;
            for (&keys) |*key| {
                key.* = .{
                    .visible = try scope.signal(bool, false),
                    .is_enter = try scope.signal(bool, false),
                    .text = try scope.signal([]const u8, ""),
                };
            }
            slot.* = .{
                .owner = state,
                .index = i,
                .click_action = undefined,
                .visible = try scope.signal(bool, false),
                .show_heading = try scope.signal(bool, false),
                .heading_gap = try scope.signal(bool, false),
                .heading_text = try scope.signal([]const u8, ""),
                .tall = try scope.signal(bool, false),
                .row_height = try scope.signal(f64, 40),
                .surface = try scope.signal(i64, @intFromEnum(rui.Surface.none)),
                .symbol = try scope.signal([]const u8, "magnifyingglass"),
                .title = try scope.signal([]const u8, ""),
                .subtitle = try scope.signal([]const u8, ""),
                .show_enter = try scope.signal(bool, false),
                .show_shortcuts = try scope.signal(bool, false),
                .keys = keys,
            };
            slot.click_action = try scope.action(slot, Slot.onClick);
            const slot_node = try buildSlotNode(scope, slot);
            try rt.insertChild(rows_column.id, slot_node.id, @intCast(i + 1));
        }

        const scroll_node = try rui.Scroll(scope, .{
            .axis = .vertical,
            .scroll_to = state.scroll_target.bind(),
            .padding_h = 8,
            .max_width = rui.infinity,
            .max_height = rui.infinity,
        }, .{
            try rui.Row(scope, .{
                .spacing = 0,
                .alignment = .leading,
                .max_width = rui.infinity,
            }, .{
                rows_column,
                try rui.Column(scope, .{ .width = gutter_width, .height = 1 }, .{}),
            }),
        });

        const footer_node = try rui.Row(scope, .{
            .spacing = 12,
            .alignment = .center,
            .padding_h = 16,
            .height = 64,
            .max_width = rui.infinity,
        }, .{
            try rui.Row(scope, .{ .spacing = 18, .alignment = .center }, .{
                try rui.Row(scope, .{ .spacing = 4, .alignment = .center }, .{
                    try buildIconKeycap(scope, "arrow.up", true),
                    try buildIconKeycap(scope, "arrow.down", true),
                    try rui.Text(scope, .{ .text = "Select", .font_size = 13, .color = .secondary }),
                }),
                try rui.Row(scope, .{
                    .spacing = 6,
                    .alignment = .center,
                    .visible = state.has_address.bind(),
                }, .{
                    try buildIconKeycap(scope, "arrow.right.to.line", true),
                    try rui.Text(scope, .{ .text = "Complete", .font_size = 13, .color = .secondary }),
                }),
            }),
            try rui.Spacer(scope),
            try rui.Row(scope, .{
                .spacing = 8,
                .alignment = .center,
                .padding_h = 6,
                .padding_v = 4,
                .height = 44,
                .background = .glass,
                .corner_radius = 22,
                .border_opacity = 0.12,
            }, .{
                try rui.ButtonContent(scope, .{
                    .style = .plain,
                    .on_click = state.background_action,
                    .accessibility_label = "Open in Background Tab",
                    .visible = state.has_address.bind(),
                    .height = 36,
                    .padding_h = 12,
                }, .{
                    try rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
                        try rui.Text(scope, .{ .text = "Background Tab", .font_size = 13, .color = .secondary }),
                        try rui.Row(scope, .{ .spacing = 4, .alignment = .center }, .{
                            try buildTextKeycap(scope, "⌘"),
                            try buildIconKeycap(scope, "return", true),
                        }),
                    }),
                }),
                try rui.ButtonContent(scope, .{
                    .style = .plain,
                    .on_click = state.primary_action,
                    .enabled = state.primary_enabled.bind(),
                    .opacity = state.primary_opacity.bind(),
                    .accessibility_label = state.primary_title.bind(),
                    .height = 36,
                    .padding_h = 12,
                }, .{
                    try rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
                        try rui.Text(scope, .{
                            .text = state.primary_title.bind(),
                            .font_size = 13,
                            .weight = .medium,
                        }),
                        try buildIconKeycap(scope, "return", true),
                    }),
                }),
            }),
        });

        const root = try rui.Column(scope, .{
            .spacing = 0,
            .alignment = .leading,
            .max_width = rui.infinity,
            .max_height = rui.infinity,
        }, .{
            scroll_node,
            footer_node,
        });
        try rt.setRoot(root);

        return .{
            .allocator = allocator,
            .state = state,
            .host = rui_host.Host.init(rt),
        };
    }

    pub fn deinit(self: *View) void {
        self.host.deinit();
        self.allocator.destroy(self.state);
    }

    pub fn view(self: *const View) o.Id {
        return self.host.view();
    }

    pub fn runtime(self: *const View) *rui.Runtime {
        return self.host.runtime;
    }

    pub fn setFrame(self: *const View, frame: o.Rect) void {
        self.host.setFrame(frame);
    }

    fn applyFooter(self: *View, footer: FooterState) void {
        const title = if (footer.service) |service| service.prompt() else footer.action.title();
        setStr(self.state.primary_title, title);
        setBool(self.state.has_address, footer.has_address);
        setBool(self.state.primary_enabled, footer.enabled);
        setFloat(self.state.primary_opacity, if (footer.enabled) 1.0 else 0.4);
        self.state.footer_state = footer;
    }

    pub fn update(self: *View, entries: []const Entry, selected: usize, footer: FooterState) void {
        std.debug.assert(entries.len <= capacity);
        var previous: ?Section = null;
        for (entries, 0..) |entry, i| {
            const show_heading = previous != entry.section;
            const heading_gap = show_heading and i != 0;
            previous = entry.section;
            self.state.slots[i].update(entry, show_heading, heading_gap, i == selected);
        }
        if (entries.len < self.state.count) {
            for (self.state.slots[entries.len..self.state.count]) |*slot| slot.hide();
        }
        self.state.count = entries.len;
        self.state.selected = if (selected < entries.len) selected else null;
        self.applyFooter(footer);
        self.host.sync();
    }

    pub fn updateFooter(self: *View, footer: FooterState) void {
        self.applyFooter(footer);
        self.host.sync();
    }

    pub fn select(self: *View, index: usize) void {
        if (index >= self.state.count) return;
        if (self.state.selected) |previous| {
            if (previous != index) self.state.slots[previous].setSelected(false);
        }
        self.state.slots[index].setSelected(true);
        self.state.selected = index;
        setInt(self.state.scroll_target, @intCast(index));
        self.host.sync();
    }

    pub fn resetScroll(self: *View) void {
        if (self.state.scroll_target.get() == top_anchor) {
            setInt(self.state.scroll_target, -1);
            self.host.sync();
        }
        setInt(self.state.scroll_target, top_anchor);
        self.host.sync();
    }

    pub fn count(self: *const View) usize {
        return self.state.count;
    }

    pub fn selectedIndex(self: *const View) ?usize {
        return self.state.selected;
    }

    pub fn primaryTitle(self: *const View) []const u8 {
        return self.state.primary_title.get();
    }

    pub fn hasAddress(self: *const View) bool {
        return self.state.has_address.get();
    }

    pub fn isPrimaryEnabled(self: *const View) bool {
        return self.state.primary_enabled.get();
    }

    pub fn footerState(self: *const View) ?FooterState {
        return self.state.footer_state;
    }

    pub fn rowTitle(self: *const View, index: usize) []const u8 {
        return self.state.slots[index].title.get();
    }

    pub fn rowVisible(self: *const View, index: usize) bool {
        return self.state.slots[index].visible.get();
    }

    pub fn rowSelected(self: *const View, index: usize) bool {
        return self.state.slots[index].selected;
    }

    pub fn rowShortcutCount(self: *const View, index: usize) usize {
        return self.state.slots[index].shortcut_count;
    }

    pub fn triggerPrimary(self: *View) void {
        self.host.runtime.dispatch(self.state.primary_action.id, "");
    }

    pub fn triggerBackground(self: *View) void {
        self.host.runtime.dispatch(self.state.background_action.id, "");
    }

    pub fn triggerRow(self: *View, index: usize) void {
        self.host.runtime.dispatch(self.state.slots[index].click_action.id, "");
    }
};

test "filtering reuses bounded rui nodes and dispatches current slot after shrinking and growing" {
    const pool = o.pool();
    defer o.release(pool);
    _ = o.send(o.cls("NSApplication"), "sharedApplication", o.Id, .{});

    const Context = struct {
        clicked: ?usize = null,
        background_clicks: usize = 0,
        primary_clicks: usize = 0,

        fn clickRow(self: *@This(), index: usize) void {
            self.clicked = index;
        }
        fn clickBackground(self: *@This()) void {
            self.background_clicks += 1;
        }
        fn clickPrimary(self: *@This()) void {
            self.primary_clicks += 1;
        }
    };

    var context = Context{};
    var palette_view = try View.init(
        std.testing.allocator,
        &context,
        Context.clickRow,
        Context.clickBackground,
        Context.clickPrimary,
    );
    defer palette_view.deinit();

    const initial_nodes = palette_view.runtime().nodes.count();
    const initial_ns_view = palette_view.view();

    var entries: [capacity]Entry = @splat(.{
        .title = "History",
        .subtitle = "https://example.test",
        .symbol = "clock",
        .section = .history,
        .tall = true,
    });
    palette_view.update(&entries, 0, .{ .action = .open, .has_address = true, .enabled = true });
    try std.testing.expectEqual(initial_nodes, palette_view.runtime().nodes.count());
    try std.testing.expectEqualStrings("Open", palette_view.primaryTitle());
    try std.testing.expect(palette_view.hasAddress());

    palette_view.select(capacity - 1);
    try std.testing.expect(palette_view.rowSelected(capacity - 1) and !palette_view.rowSelected(0));

    entries[0] = .{ .title = "Settings", .subtitle = "⌘,", .symbol = "gearshape", .section = .commands, .tall = false };
    palette_view.update(entries[0..1], 0, .{ .action = .run_command, .has_address = false, .enabled = true });
    try std.testing.expectEqualStrings("Settings", palette_view.rowTitle(0));
    try std.testing.expectEqualStrings("Run Command", palette_view.primaryTitle());
    try std.testing.expect(!palette_view.hasAddress());
    try std.testing.expect(!palette_view.rowVisible(capacity - 1));
    try std.testing.expectEqual(@as(usize, 2), palette_view.rowShortcutCount(0));

    entries[0].subtitle = "⌥⌘L";
    palette_view.update(entries[0..1], 0, .{ .action = .run_command, .has_address = false, .enabled = true });
    try std.testing.expectEqual(@as(usize, 3), palette_view.rowShortcutCount(0));

    palette_view.update(&.{}, 0, .{ .action = .open, .has_address = false, .enabled = false });
    try std.testing.expect(!palette_view.rowVisible(0));
    try std.testing.expect(!palette_view.isPrimaryEnabled());

    entries[0] = entries[1];
    palette_view.update(&entries, 0, .{ .action = .open, .has_address = true, .enabled = true });
    try std.testing.expectEqual(initial_nodes, palette_view.runtime().nodes.count());
    try std.testing.expectEqual(initial_ns_view, palette_view.view());

    palette_view.triggerRow(capacity - 1);
    palette_view.triggerBackground();
    palette_view.triggerPrimary();
    try std.testing.expectEqual(@as(?usize, capacity - 1), context.clicked);
    try std.testing.expectEqual(@as(usize, 1), context.background_clicks);
    try std.testing.expectEqual(@as(usize, 1), context.primary_clicks);
}
