//! A bounded set of reusable native cells. Filtering changes data, not the view tree.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
const chrome = @import("palette_chrome.zig");
/// A web search, the configured agent, and an address for ambiguous hosts.
pub const suggestions = 3;
pub const capacity = @import("store.zig").Store.search_matches + suggestions;
pub const Section = enum { tabs, navigation, web, history, commands, agent, bookmarks };
const sections = @typeInfo(Section).@"enum".field_names.len;
pub const Entry = struct { title: []const u8, subtitle: []const u8, symbol: []const u8, section: Section, tall: bool };
const Row = struct {
    button: ui.Button,
    icon: ui.Image,
    title: ui.Label,
    detail: ui.Label,
    enter: chrome.Keycap,
    shortcut: chrome.Shortcut,
    symbol: o.Id = null,
    frame: ?o.Rect = null,
    tall: ?bool = null,
    selected: bool = false,
    visible: bool = false,

    fn select(self: *Row, selected: bool) void {
        if (self.selected == selected) return;
        self.selected = selected;
        n.background(ui.native.id(self.button), if (selected) n.alpha(n.color("labelColor"), 0.10) else n.color("clearColor"), 10);
        self.enter.view().setHidden(!selected or !(self.tall orelse false));
    }
    fn update(self: *Row, entry: Entry, rect: o.Rect, selected: bool) void {
        if (!self.visible) {
            self.button.view().setHidden(false);
            self.visible = true;
        }
        if (!std.mem.eql(u8, self.title.text(), entry.title)) {
            self.title.setText(entry.title);
            self.button.setAccessibilityLabel(entry.title);
        }
        const detail_changed = !std.mem.eql(u8, self.detail.text(), entry.subtitle);
        if (detail_changed) self.detail.setText(entry.subtitle);
        if (!std.mem.eql(u8, o.text(self.symbol), entry.symbol)) {
            o.release(self.symbol);
            self.symbol = o.retain(o.string(entry.symbol));
            self.icon.setSymbol(entry.symbol);
        }
        const shape_changed = self.tall == null or self.tall.? != entry.tall;
        if (shape_changed) {
            self.detail.view().setHidden(!entry.tall);
            self.shortcut.root.setHidden(entry.tall);
            self.tall = entry.tall;
        }
        if (!entry.tall and (detail_changed or shape_changed)) self.shortcut.update(entry.subtitle);
        const size_changed = if (self.frame) |frame| !std.meta.eql(frame.size, rect.size) else true;
        if (self.frame == null or !std.meta.eql(self.frame.?, rect)) {
            self.button.view().setFrame(rect);
            self.frame = rect;
        }
        if (size_changed or shape_changed or (!entry.tall and detail_changed)) {
            const width = rect.size.width;
            const trailing = if (entry.tall) 22 else self.shortcut.width;
            self.icon.view().setFrame(o.rect(12, (rect.size.height - 24) / 2, 24, 24));
            self.title.view().setFrame(o.rect(48, if (entry.tall) 7 else 10, width - 68 - trailing, 20));
            self.detail.view().setFrame(o.rect(48, 30, width - 90, 17));
            self.enter.position(width - 34, (rect.size.height - 22) / 2);
            self.shortcut.position(width - 12 - self.shortcut.width, (rect.size.height - 22) / 2);
            self.enter.view().setHidden(!selected or !entry.tall);
        }
        self.select(selected);
    }
};
const Heading = struct { label: ui.Label, frame: ?o.Rect = null, visible: bool = false };
pub const Rows = struct {
    document: ui.View,
    rows: [capacity]Row,
    headings: [sections]Heading,
    count: usize = 0,
    selected: ?usize = null,
    document_size: o.Size = .{},

    pub fn init(scope: *ui.Scope, document: ui.View, context: anytype, comptime clicked: anytype) Rows {
        var self = Rows{ .document = document, .rows = undefined, .headings = undefined };
        for (&self.rows, 0..) |*row, i| {
            const button = scope.button(document, .{ .tag = @as(isize, @intCast(i)), .on_click = ui.onClick(context, clicked) });
            button.view().setHidden(true);
            row.* = .{
                .button = button,
                .icon = ui.image(button.view(), .{ .symbol = "magnifyingglass", .point_size = 15 }),
                .title = ui.label(button.view(), .{ .font_size = 14, .weight = .medium }),
                .detail = ui.label(button.view(), .{ .font_size = 12, .color = .secondary }),
                .enter = chrome.Keycap.init(button.view(), .{ .symbol = .enter }),
                .shortcut = chrome.Shortcut.init(button.view()),
            };
            chrome.secondary(row.detail);
            chrome.secondaryImage(row.icon);
            row.enter.view().setHidden(true);
        }
        for (&self.headings, [_][]const u8{ "Open Tabs", "Navigation", "Search Web", "History", "Commands", "Ask Agent", "Bookmarks" }) |*heading, title| {
            heading.* = .{ .label = ui.label(document, .{ .text = title, .font_size = 11, .weight = .medium, .color = .secondary }) };
            chrome.secondary(heading.label);
            heading.label.view().setHidden(true);
        }
        return self;
    }
    pub fn deinit(self: *Rows) void {
        for (self.rows) |row| o.release(row.symbol);
    }
    pub fn update(self: *Rows, entries: []const Entry, selected: usize, width: f64, viewport_height: f64) void {
        std.debug.assert(entries.len <= capacity);
        var y: f64 = 12;
        var previous: ?Section = null;
        var used: [sections]bool = @splat(false);
        for (entries, 0..) |entry, i| {
            if (previous != entry.section) {
                if (i != 0) y += 12;
                const index = @backingInt(entry.section);
                const heading = &self.headings[index];
                const rect = o.rect(12, y, width - 24, 17);
                if (!heading.visible) {
                    heading.label.view().setHidden(false);
                    heading.visible = true;
                }
                if (heading.frame == null or !std.meta.eql(heading.frame.?, rect)) {
                    heading.label.view().setFrame(rect);
                    heading.frame = rect;
                }
                used[index] = true;
                y += 21;
                previous = entry.section;
            }
            const height: f64 = if (entry.tall) 54 else 40;
            self.rows[i].update(entry, o.rect(0, y, width, height), i == selected);
            y += height + 2;
        }
        for (&self.headings, used) |*heading, visible| if (heading.visible and !visible) {
            heading.label.view().setHidden(true);
            heading.visible = false;
        };
        if (entries.len < self.count) for (self.rows[entries.len..self.count]) |*row| {
            row.button.view().setHidden(true);
            row.visible = false;
            row.select(false);
        };
        self.count = entries.len;
        self.selected = if (selected < entries.len) selected else null;
        const size = o.Size{ .width = width, .height = @max(y + 12, viewport_height) };
        if (!std.meta.eql(size, self.document_size)) {
            self.document.setFrame(.{ .size = size });
            self.document_size = size;
        }
    }
    /// Arrow keys touch only the old/new highlight and scroll the selected cell into view.
    pub fn select(self: *Rows, index: usize) void {
        if (index >= self.count or self.selected == index) return;
        if (self.selected) |previous| self.rows[previous].select(false);
        self.rows[index].select(true);
        self.selected = index;
        _ = o.send(ui.native.id(self.document), "scrollRectToVisible:", bool, .{self.rows[index].frame.?});
    }
};

test "filtering reuses bounded native rows and dispatches current slot after shrinking and growing" {
    const pool = o.pool();
    defer o.release(pool);
    _ = o.send(o.cls("NSApplication"), "sharedApplication", o.Id, .{});
    var scope = ui.Scope.init();
    defer scope.deinit();
    const document = n.view("BroderView", o.rect(0, 0, 734, 350));
    defer o.release(document);
    const Context = struct {
        clicked: ?usize = null,
        fn click(self: *@This(), button: ui.Button) void {
            self.clicked = @intCast(button.tag());
        }
    };
    var context = Context{};
    var rows = Rows.init(&scope, ui.native.view(document), &context, Context.click);
    defer rows.deinit();
    var entries: [capacity]Entry = @splat(.{ .title = "History", .subtitle = "https://example.test", .symbol = "clock", .section = .history, .tall = true });
    rows.update(&entries, 0, 734, 350);
    const first = rows.rows[0].button;
    const last = rows.rows[capacity - 1].button;
    const children = o.send(document, "subviews", o.Id, .{});
    const count = o.send(children, "count", usize, .{});
    rows.select(capacity - 1);
    try std.testing.expect(rows.rows[capacity - 1].selected and !rows.rows[0].selected);
    entries[0] = .{ .title = "Settings", .subtitle = "⌘,", .symbol = "gearshape", .section = .commands, .tall = false };
    rows.update(entries[0..1], 0, 600, 350);
    try std.testing.expectEqualStrings("Settings", rows.rows[0].title.text());
    try std.testing.expect(o.send(ui.native.id(last), "isHidden", bool, .{}));
    try std.testing.expectEqual(@as(f64, 40), first.view().frame().size.height);
    try std.testing.expectEqual(@as(usize, 2), rows.rows[0].shortcut.count);
    const first_key = rows.rows[0].shortcut.keys[0].root;
    entries[0].subtitle = "⌥⌘L";
    rows.update(entries[0..1], 0, 600, 350);
    try std.testing.expectEqual(@as(usize, 3), rows.rows[0].shortcut.count);
    try std.testing.expectEqual(first_key, rows.rows[0].shortcut.keys[0].root);
    // Decorative keycaps never intercept their owning button's click target.
    try std.testing.expect(o.send(ui.native.id(first_key), "hitTest:", o.Id, .{o.Point{ .x = 5, .y = 5 }}) == null);
    rows.update(&.{}, 0, 600, 350);
    try std.testing.expect(o.send(ui.native.id(first), "isHidden", bool, .{}));
    entries[0] = entries[1];
    rows.update(&entries, 0, 734, 350);
    try std.testing.expectEqual(first, rows.rows[0].button);
    try std.testing.expectEqual(last, rows.rows[capacity - 1].button);
    try std.testing.expectEqual(count, o.send(o.send(document, "subviews", o.Id, .{}), "count", usize, .{}));
    last.click();
    try std.testing.expectEqual(@as(?usize, capacity - 1), context.clicked);
}
