//! Persistent AppKit equivalents of PaletteKeycap and the Swift palette footer.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" var NSFontAttributeName: o.Id;

fn node(parent: ui.View, decorative: bool) ui.View {
    const value = n.view(if (decorative) "BroderDecoration" else "BroderView", .{});
    n.add(ui.native.id(parent), value);
    o.release(value);
    return ui.native.view(value);
}
fn place(view: ui.View, rect: o.Rect) void {
    if (!std.meta.eql(view.frame(), rect)) view.setFrame(rect);
}
pub fn secondary(label: ui.Label) void {
    // Match SwiftUI ink.opacity(0.65). AppKit's vibrant semantic text colors
    // can ignore colorWithAlphaComponent, so apply opacity to the control.
    label.setColor(.primary);
    o.send(ui.native.id(label), "setAlphaValue:", void, .{@as(f64, 0.65)});
}
pub fn secondaryImage(image: ui.Image) void {
    o.send(ui.native.id(image), "setContentTintColor:", void, .{n.color("labelColor")});
    o.send(ui.native.id(image), "setAlphaValue:", void, .{@as(f64, 0.65)});
}
fn textWidth(label: ui.Label) f64 {
    // Measure glyphs directly: NSTextField's fitting size adds cell padding.
    const font = o.send(ui.native.id(label), "font", o.Id, .{});
    const attributes = o.send(o.cls("NSDictionary"), "dictionaryWithObject:forKey:", o.Id, .{ font, NSFontAttributeName });
    const text = o.send(ui.native.id(label), "stringValue", o.Id, .{});
    return @ceil(o.send(text, "sizeWithAttributes:", o.Size, .{attributes}).width);
}

pub const Keycap = struct {
    pub const Symbol = enum { up, down, complete, enter };
    pub const Content = union(enum) { text: []const u8, symbol: Symbol };
    root: ui.View,
    label: ui.Label,
    image: ui.Image,
    width: f64 = 22,
    symbol: ?Symbol = null,
    initialized: bool = false,

    pub fn init(parent: ui.View, content: Content) Keycap {
        const root = node(parent, true);
        n.background(ui.native.id(root), n.alpha(n.color("labelColor"), 0.05), 5);
        n.border(ui.native.id(root), 0.16);
        const label = ui.label(root, .{ .font_size = 11, .weight = .medium, .monospaced = true, .alignment = .center });
        secondary(label);
        const image = ui.image(root, .{ .symbol = "return", .point_size = 11 });
        const configuration = o.send(o.cls("NSImageSymbolConfiguration"), "configurationWithPointSize:weight:", o.Id, .{ @as(f64, 11), @as(f64, 0.23) });
        o.send(ui.native.id(image), "setSymbolConfiguration:", void, .{configuration});
        secondaryImage(image);
        for ([_]o.Id{ ui.native.id(root), ui.native.id(label), ui.native.id(image) }) |control| o.send(control, "setAccessibilityElement:", void, .{false});
        var result = Keycap{ .root = root, .label = label, .image = image };
        result.update(content);
        return result;
    }
    pub fn view(self: Keycap) ui.View {
        return self.root;
    }
    pub fn update(self: *Keycap, content: Content) void {
        switch (content) {
            .text => |text| {
                if (self.initialized and self.symbol == null and std.mem.eql(u8, self.label.text(), text)) return;
                self.label.setText(text);
                self.label.view().setHidden(false);
                self.image.view().setHidden(true);
                self.symbol = null;
                self.width = @max(22, textWidth(self.label) + 10);
            },
            .symbol => |symbol| {
                if (self.initialized and self.symbol == symbol) return;
                self.image.setSymbol(switch (symbol) {
                    .up => "arrow.up",
                    .down => "arrow.down",
                    .complete => "arrow.right.to.line",
                    .enter => "return",
                });
                self.label.view().setHidden(true);
                self.image.view().setHidden(false);
                self.symbol = symbol;
                self.width = 22;
            },
        }
        self.initialized = true;
        place(self.root, o.rect(self.root.frame().origin.x, self.root.frame().origin.y, self.width, 22));
        place(self.label.view(), o.rect(0, 3, self.width, 16));
        place(self.image.view(), o.rect(0, 0, self.width, 22));
    }
    pub fn position(self: Keycap, x: f64, y: f64) void {
        place(self.root, o.rect(x, y, self.width, 22));
    }
};

pub const Shortcut = struct {
    root: ui.View,
    keys: [4]Keycap,
    count: usize = 0,
    width: f64 = 0,
    pub fn init(parent: ui.View) Shortcut {
        const root = node(parent, true);
        var result = Shortcut{ .root = root, .keys = undefined };
        for (&result.keys) |*key| {
            key.* = Keycap.init(root, .{ .text = "" });
            key.view().setHidden(true);
        }
        return result;
    }
    pub fn update(self: *Shortcut, text: []const u8) void {
        var iterator = (std.unicode.Utf8View.init(text) catch unreachable).iterator();
        var count: usize = 0;
        var x: f64 = 0;
        while (iterator.nextCodepointSlice()) |bytes| {
            // Current command shortcuts have at most three keys; retain a spare.
            if (count == self.keys.len) break;
            const key = &self.keys[count];
            key.update(if (std.mem.eql(u8, bytes, "↵")) .{ .symbol = .enter } else .{ .text = bytes });
            if (count >= self.count) key.view().setHidden(false);
            key.position(x, 0);
            x += key.width + 4;
            count += 1;
        }
        if (count < self.count) for (self.keys[count..self.count]) |key| key.view().setHidden(true);
        self.count = count;
        self.width = @max(0, x - 4);
    }
    pub fn position(self: Shortcut, x: f64, y: f64) void {
        place(self.root, o.rect(x, y, self.width, 22));
    }
};

pub const Footer = struct {
    pub const Action = enum {
        open,
        switch_tab,
        run_command,
        search_web,
        ask_agent,
        open_new_tab,
        fn title(self: Action) []const u8 {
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
    pub const State = struct { service: ?@import("omnibox/bang.zig").Service = null, action: Action = .open, has_address: bool = false, enabled: bool = false };
    root: ui.View,
    complete: ui.View,
    capsule: ui.View,
    background: ui.Button,
    primary: ui.Button,
    primary_label: ui.Label,
    primary_key: Keycap,
    primary_width: f64 = 0,
    background_width: f64,
    state: ?State = null,
    width: f64 = -1,

    pub fn init(scope: *ui.Scope, parent: ui.View, context: anytype, comptime backgroundClick: anytype, comptime primaryClick: anytype) Footer {
        const up = Keycap.init(parent, .{ .symbol = .up });
        up.position(0, 21);
        const down = Keycap.init(parent, .{ .symbol = .down });
        down.position(26, 21);
        const select = ui.label(parent, .{ .text = "Select", .font_size = 13 });
        secondary(select);
        const select_width = textWidth(select);
        place(select.view(), o.rect(52, 23, select_width + 4, 18));
        const complete = node(parent, true);
        place(complete, o.rect(54 + select_width + 18, 21, 100, 22));
        _ = Keycap.init(complete, .{ .symbol = .complete });
        const complete_label = ui.label(complete, .{ .text = "Complete", .font_size = 13, .frame = o.rect(26, 2, 70, 18) });
        secondary(complete_label);
        const capsule = node(parent, false);
        n.background(ui.native.id(capsule), n.color("clearColor"), 22);
        n.border(ui.native.id(capsule), 0.12);
        const layer = o.send(ui.native.id(capsule), "layer", o.Id, .{});
        o.send(layer, "setMasksToBounds:", void, .{true});
        const material = n.material(ui.native.id(capsule), .{}, 13, true);
        o.send(material, "setAutoresizingMask:", void, .{@as(usize, 18)});
        const tint = node(capsule, true);
        n.background(ui.native.id(tint), n.alpha(n.color("labelColor"), 0.05), 0);
        o.send(ui.native.id(tint), "setAutoresizingMask:", void, .{@as(usize, 18)});
        const background = scope.button(capsule, .{ .accessibility_label = "Open in Background Tab", .on_click = ui.onClick(context, backgroundClick) });
        const background_label = ui.label(background.view(), .{ .text = "Background Tab", .font_size = 13 });
        secondary(background_label);
        const background_text_width = textWidth(background_label);
        place(background_label.view(), o.rect(12, 10, background_text_width + 4, 18));
        var shortcut = Shortcut.init(background.view());
        shortcut.update("⌘↵");
        shortcut.position(14 + background_text_width + 10, 7);
        const primary = scope.button(capsule, .{ .on_click = ui.onClick(context, primaryClick) });
        const label = ui.label(primary.view(), .{ .font_size = 13, .weight = .medium });
        return .{
            .root = parent,
            .complete = complete,
            .capsule = capsule,
            .background = background,
            .primary = primary,
            .primary_label = label,
            .primary_key = Keycap.init(primary.view(), .{ .symbol = .enter }),
            .background_width = 28 + background_text_width + 10 + shortcut.width,
        };
    }
    pub fn update(self: *Footer, state: State, width: f64) void {
        const changed = self.state == null or !std.meta.eql(self.state.?, state);
        if (!changed and self.width == width) return;
        if (self.state == null or self.state.?.action != state.action or self.state.?.service != state.service) {
            const title = if (state.service) |service| service.prompt() else state.action.title();
            self.primary_label.setText(title);
            self.primary.setAccessibilityLabel(title);
            const text_width = textWidth(self.primary_label);
            self.primary_width = 28 + text_width + 8 + 22;
            place(self.primary_label.view(), o.rect(12, 10, text_width + 4, 18));
            self.primary_key.position(14 + text_width + 8, 7);
        }
        if (self.state == null or self.state.?.has_address != state.has_address) {
            self.complete.setHidden(!state.has_address);
            self.background.view().setHidden(!state.has_address);
        }
        if (self.state == null or self.state.?.enabled != state.enabled) {
            self.primary.setEnabled(state.enabled);
            o.send(ui.native.id(self.primary), "setAlphaValue:", void, .{@as(f64, if (state.enabled) 1 else 0.4)});
        }
        const preceding: f64 = if (state.has_address) self.background_width + 12 else 0;
        const group_width = 12 + preceding + self.primary_width;
        place(self.capsule, o.rect(width - group_width, 10, group_width, 44));
        place(self.background.view(), o.rect(6, 4, self.background_width, 36));
        place(self.primary.view(), o.rect(6 + preceding, 4, self.primary_width, 36));
        self.state = state;
        self.width = width;
    }
};
