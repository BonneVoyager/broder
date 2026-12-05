//! Command palette results list, section headings, keycaps, and footer built on `rui`.
//! The rows are a fixed pool built once: filtering sets their state and never rebuilds the view tree.
const std = @import("std");
const rui = @import("rui");
const rui_host = @import("rui_host.zig");
const theme = @import("rui_theme.zig");
const o = @import("objc.zig");

pub const capacity = @import("store.zig").Store.search_matches + 3;
pub const gutter_width: f64 = 18;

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

const Row = struct {
    visible: bool = false,
    heading: []const u8 = "",
    show_heading: bool = false,
    heading_gap: bool = false,
    tall: bool = false,
    height: f64 = 40,
    surface: rui.Color = .clear,
    symbol: []const u8 = "magnifyingglass",
    title: []const u8 = "",
    subtitle: []const u8 = "",
    show_enter: bool = false,
    show_shortcuts: bool = false,
};

const Key = struct {
    visible: bool = false,
    enter: bool = false,
    text: []const u8 = "",
};

const Slot = struct {
    row: rui.Record(Row),
    /// A command's shortcut, one keycap per glyph.
    keys: [4]rui.Record(Key),
};

const Footer = struct {
    title: []const u8 = "Open",
    has_address: bool = false,
    enabled: bool = false,
    opacity: f64 = 0.4,
};

fn iconKeycap(scope: *rui.Scope, icon: []const u8, visible: anytype) rui.Node {
    return rui.Stack(scope, .{
        .width = 22,
        .height = 22,
        .background = theme.keycap,
        .corner_radius = 5,
        .border_color = rui.Color.primary.opacity(0.16),
        .visible = visible,
    }, .{
        rui.Icon(scope, .{ .icon = icon, .size = 11, .weight = .medium, .color = .secondary }),
    });
}

fn textKeycap(scope: *rui.Scope, text: anytype) rui.Node {
    return rui.Stack(scope, .{
        .min_width = 22,
        .height = 22,
        .padding_h = 5,
        .background = theme.keycap,
        .corner_radius = 5,
        .border_color = rui.Color.primary.opacity(0.16),
    }, .{
        rui.Text(scope, .{
            .text = text,
            .size = 11,
            .weight = .medium,
            .monospaced = true,
            .color = .secondary,
            .alignment = .center,
            .line_limit = 1,
        }),
    });
}

fn shortcutKeycap(scope: *rui.Scope, key: rui.Record(Key)) rui.Node {
    return rui.Stack(scope, .{ .visible = key.field(.visible) }, .{
        rui.If(scope, key.field(.enter), .{
            .then = iconKeycap(scope, "return", true),
            .otherwise = textKeycap(scope, key.field(.text)),
        }),
    });
}

fn hint(scope: *rui.Scope, text: []const u8) rui.Node {
    return rui.Text(scope, .{ .text = text, .size = 13, .color = .secondary });
}

fn buildRow(scope: *rui.Scope, slot: Slot, on_click: rui.Action) rui.Node {
    const row = slot.row;
    return rui.Column(scope, .{
        .spacing = 4,
        .alignment = .leading,
        .visible = row.field(.visible),
        .max_width = rui.infinity,
    }, .{
        rui.Column(scope, .{ .height = 10, .visible = row.field(.heading_gap) }, .{}),
        rui.Row(scope, .{ .padding_h = 12, .visible = row.field(.show_heading) }, .{
            rui.Text(scope, .{
                .text = row.field(.heading),
                .size = 11,
                .weight = .medium,
                .color = .secondary,
                .line_limit = 1,
            }),
        }),
        rui.Button(scope, .{
            .style = .plain,
            .on_click = on_click,
            .accessibility_label = row.field(.title),
            .background = row.field(.surface),
            .corner_radius = 10,
            .content_shape_rect = true,
            .height = row.field(.height),
            .max_width = rui.infinity,
        }, .{
            rui.Row(scope, .{
                .spacing = 12,
                .alignment = .center,
                .padding_h = 12,
                .height = row.field(.height),
                .max_width = rui.infinity,
            }, .{
                rui.Icon(scope, .{ .icon = row.field(.symbol), .size = 15, .color = .secondary, .width = 24, .height = 24 }),
                rui.Column(scope, .{ .spacing = 2, .alignment = .leading, .max_width = rui.infinity }, .{
                    rui.Text(scope, .{ .text = row.field(.title), .size = 14, .weight = .medium, .line_limit = 1 }),
                    rui.Text(scope, .{
                        .text = row.field(.subtitle),
                        .size = 12,
                        .color = .secondary,
                        .line_limit = 1,
                        .visible = row.field(.tall),
                    }),
                }),
                iconKeycap(scope, "return", row.field(.show_enter)),
                rui.Row(scope, .{ .spacing = 4, .alignment = .center, .visible = row.field(.show_shortcuts) }, .{
                    shortcutKeycap(scope, slot.keys[0]),
                    shortcutKeycap(scope, slot.keys[1]),
                    shortcutKeycap(scope, slot.keys[2]),
                    shortcutKeycap(scope, slot.keys[3]),
                }),
            }),
        }),
    });
}

fn buildFooter(scope: *rui.Scope, footer: rui.Record(Footer), background: rui.Action, primary: rui.Action) rui.Node {
    return rui.Row(scope, .{
        .spacing = 12,
        .alignment = .center,
        .padding_h = 16,
        .height = 64,
        .max_width = rui.infinity,
    }, .{
        rui.Row(scope, .{ .spacing = 18, .alignment = .center }, .{
            rui.Row(scope, .{ .spacing = 4, .alignment = .center }, .{
                iconKeycap(scope, "arrow.up", true),
                iconKeycap(scope, "arrow.down", true),
                hint(scope, "Select"),
            }),
            rui.Row(scope, .{ .spacing = 6, .alignment = .center, .visible = footer.field(.has_address) }, .{
                iconKeycap(scope, "arrow.right.to.line", true),
                hint(scope, "Complete"),
            }),
        }),
        rui.Spacer(scope),
        rui.Row(scope, .{
            .spacing = 8,
            .alignment = .center,
            .padding_h = 6,
            .padding_v = 4,
            .height = 44,
            .background = theme.glass,
            .corner_radius = 22,
            .border_color = rui.Color.primary.opacity(0.12),
        }, .{
            rui.Button(scope, .{
                .style = .plain,
                .on_click = background,
                .accessibility_label = "Open in Background Tab",
                .visible = footer.field(.has_address),
                .height = 36,
                .padding_h = 12,
            }, .{
                rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
                    hint(scope, "Background Tab"),
                    rui.Row(scope, .{ .spacing = 4, .alignment = .center }, .{
                        textKeycap(scope, "⌘"),
                        iconKeycap(scope, "return", true),
                    }),
                }),
            }),
            rui.Button(scope, .{
                .style = .plain,
                .on_click = primary,
                .enabled = footer.field(.enabled),
                .opacity = footer.field(.opacity),
                .accessibility_label = footer.field(.title),
                .height = 36,
                .padding_h = 12,
            }, .{
                rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
                    rui.Text(scope, .{ .text = footer.field(.title), .size = 13, .weight = .medium }),
                    iconKeycap(scope, "return", true),
                }),
            }),
        }),
    });
}

pub const View = struct {
    host: rui_host.Host,
    slots: [capacity]Slot,
    footer: rui.Record(Footer),
    /// A zero-height node above the first row, then one node per slot.
    rows: [capacity + 1]rui.Node,
    background: rui.Action,
    primary: rui.Action,
    count: usize = 0,
    selected: ?usize = null,
    footer_state: ?FooterState = null,

    /// `rowClicked` is `fn (context, index: usize) void`; the other two are `fn (context) void`.
    pub fn init(
        allocator: std.mem.Allocator,
        context: anytype,
        comptime rowClicked: anytype,
        comptime backgroundClicked: anytype,
        comptime primaryClicked: anytype,
    ) View {
        const RowClick = struct {
            context: @TypeOf(context),
            index: usize,

            fn call(self: @This()) void {
                rowClicked(self.context, self.index);
            }
        };
        const runtime = rui.Runtime.create(allocator);
        const scope = runtime.rootScope();
        const footer = rui.Record(Footer).init(scope, .{});
        const background = scope.action(context, backgroundClicked);
        const primary = scope.action(context, primaryClicked);

        var slots: [capacity]Slot = undefined;
        var rows: [capacity + 1]rui.Node = undefined;
        rows[0] = rui.Column(scope, .{ .height = 0 }, .{});
        for (&slots, 0..) |*slot, index| {
            slot.row = .init(scope, .{});
            for (&slot.keys) |*key| key.* = .init(scope, .{});
            rows[index + 1] = buildRow(scope, slot.*, scope.action(RowClick{ .context = context, .index = index }, RowClick.call));
        }

        runtime.setRoot(rui.Column(scope, .{
            .spacing = 0,
            .alignment = .leading,
            .max_width = rui.infinity,
            .max_height = rui.infinity,
        }, .{
            rui.Scroll(scope, .{
                .axis = .vertical,
                .padding_h = 8,
                .max_width = rui.infinity,
                .max_height = rui.infinity,
            }, .{
                rui.Row(scope, .{ .spacing = 0, .alignment = .leading, .max_width = rui.infinity }, .{
                    rui.Column(scope, .{ .spacing = 2, .alignment = .leading, .padding_v = 12, .max_width = rui.infinity }, &rows),
                    rui.Column(scope, .{ .width = gutter_width, .height = 1 }, .{}),
                }),
            }),
            buildFooter(scope, footer, background, primary),
        }));

        return .{
            .host = .init(runtime),
            .slots = slots,
            .footer = footer,
            .rows = rows,
            .background = background,
            .primary = primary,
        };
    }

    pub fn deinit(self: *View) void {
        self.host.deinit();
    }

    pub fn view(self: *const View) o.Id {
        return self.host.view();
    }

    pub fn setFrame(self: *const View, frame: o.Rect) void {
        self.host.setFrame(frame);
    }

    pub fn update(self: *View, entries: []const Entry, selected: usize, footer: FooterState) void {
        std.debug.assert(entries.len <= capacity);
        const runtime = self.host.runtime;
        runtime.beginBatch();
        defer runtime.endBatch();
        for (self.slots[0..@max(entries.len, self.count)], 0..) |slot, index| {
            if (index >= entries.len) {
                slot.row.field(.visible).set(false);
                continue;
            }
            const entry = entries[index];
            const starts_section = index == 0 or entries[index - 1].section != entry.section;
            var glyphs = (std.unicode.Utf8View.init(if (entry.tall) "" else entry.subtitle) catch std.unicode.Utf8View.initUnchecked("")).iterator();
            for (slot.keys) |key| {
                const glyph = glyphs.nextCodepointSlice() orelse "";
                key.set(.{ .visible = glyph.len > 0, .enter = std.mem.eql(u8, glyph, "↵"), .text = glyph });
            }
            slot.row.set(.{
                .visible = true,
                .heading = entry.section.heading(),
                .show_heading = starts_section,
                .heading_gap = starts_section and index != 0,
                .tall = entry.tall,
                .height = if (entry.tall) 54 else 40,
                .surface = if (index == selected) theme.selection else .clear,
                .symbol = entry.symbol,
                .title = entry.title,
                .subtitle = entry.subtitle,
                .show_enter = index == selected and entry.tall,
                .show_shortcuts = slot.keys[0].field(.visible).get(),
            });
        }
        self.count = entries.len;
        self.selected = if (selected < entries.len) selected else null;
        self.updateFooter(footer);
    }

    pub fn updateFooter(self: *View, footer: FooterState) void {
        self.footer.set(.{
            .title = if (footer.service) |service| service.prompt() else footer.action.title(),
            .has_address = footer.has_address,
            .enabled = footer.enabled,
            .opacity = if (footer.enabled) 1.0 else 0.4,
        });
        self.footer_state = footer;
    }

    pub fn select(self: *View, index: usize) void {
        if (index >= self.count) return;
        const runtime = self.host.runtime;
        runtime.beginBatch();
        defer runtime.endBatch();
        if (self.selected) |previous| self.markSelected(previous, false);
        self.markSelected(index, true);
        self.selected = index;
        runtime.reveal(self.rows[index + 1]);
    }

    fn markSelected(self: *const View, index: usize, selected: bool) void {
        const row = self.slots[index].row;
        row.field(.surface).set(if (selected) theme.selection else .clear);
        row.field(.show_enter).set(selected and row.field(.tall).get());
    }

    pub fn resetScroll(self: *View) void {
        self.host.runtime.reveal(self.rows[0]);
    }

    pub fn primaryTitle(self: *const View) []const u8 {
        return self.footer.field(.title).get();
    }

    pub fn hasAddress(self: *const View) bool {
        return self.footer.field(.has_address).get();
    }

    pub fn triggerPrimary(self: *View) void {
        self.host.runtime.dispatch(self.primary.id, "");
    }

    pub fn triggerBackground(self: *View) void {
        self.host.runtime.dispatch(self.background.id, "");
    }
};

test "filtering reuses the pooled rui rows and clicks reach the row under the label" {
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
    var palette_view = View.init(std.testing.allocator, &context, Context.clickRow, Context.clickBackground, Context.clickPrimary);
    defer palette_view.deinit();

    const runtime = palette_view.host.runtime;
    const built = runtime.next_id;
    const ns_view = palette_view.view();
    const last = palette_view.slots[capacity - 1].row;

    var entries: [capacity]Entry = @splat(.{
        .title = "History",
        .subtitle = "https://example.test",
        .symbol = "clock",
        .section = .history,
        .tall = true,
    });
    entries[capacity - 1].title = "Last";
    palette_view.update(&entries, 0, .{ .action = .open, .has_address = true, .enabled = true });
    try std.testing.expectEqualStrings("Open", palette_view.primaryTitle());
    try std.testing.expect(palette_view.hasAddress());
    try std.testing.expect(palette_view.slots[0].row.field(.show_heading).get() and !last.field(.show_heading).get());

    palette_view.select(capacity - 1);
    try std.testing.expectEqual(theme.selection, last.field(.surface).get());
    try std.testing.expectEqual(rui.Color.clear, palette_view.slots[0].row.field(.surface).get());
    try std.testing.expect(last.field(.show_enter).get());

    entries[0] = .{ .title = "Settings", .subtitle = "⌘,", .symbol = "gearshape", .section = .commands, .tall = false };
    palette_view.update(entries[0..1], 0, .{ .action = .run_command, .has_address = false, .enabled = true });
    const first = palette_view.slots[0];
    try std.testing.expectEqualStrings("Settings", first.row.field(.title).get());
    try std.testing.expectEqualStrings("Run Command", palette_view.primaryTitle());
    try std.testing.expect(!palette_view.hasAddress());
    try std.testing.expect(!last.field(.visible).get());
    try std.testing.expect(first.row.field(.show_shortcuts).get() and !first.row.field(.show_enter).get());
    try std.testing.expectEqualStrings(",", first.keys[1].field(.text).get());
    try std.testing.expect(!first.keys[2].field(.visible).get());
    try std.testing.expect(!palette_view.host.click("Last"));

    entries[0].subtitle = "⌥⌘↵";
    palette_view.update(entries[0..1], 0, .{ .action = .run_command, .has_address = false, .enabled = true });
    try std.testing.expect(first.keys[2].field(.visible).get() and first.keys[2].field(.enter).get());
    try std.testing.expect(!first.keys[3].field(.visible).get());

    palette_view.update(&.{}, 0, .{ .action = .open, .has_address = false, .enabled = false });
    try std.testing.expect(!first.row.field(.visible).get());
    try std.testing.expect(!palette_view.footer.field(.enabled).get());
    try std.testing.expect(!palette_view.host.click("Open"));

    entries[0] = entries[1];
    palette_view.update(&entries, 0, .{ .action = .open, .has_address = true, .enabled = true });
    try std.testing.expectEqual(built, runtime.next_id);
    try std.testing.expectEqual(ns_view, palette_view.view());
    try std.testing.expectEqual(@as(usize, 0), runtime.takeUpdates().len);

    try std.testing.expect(palette_view.host.click("Last"));
    try std.testing.expect(palette_view.host.click("Open in Background Tab"));
    try std.testing.expect(palette_view.host.click("Open"));
    try std.testing.expectEqual(@as(?usize, capacity - 1), context.clicked);
    try std.testing.expectEqual(@as(usize, 1), context.background_clicks);
    try std.testing.expectEqual(@as(usize, 1), context.primary_clicks);
}
