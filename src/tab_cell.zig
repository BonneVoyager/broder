//! One persistent cell per tab. Only changed properties reach AppKit.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" fn broder_ui_hover_swap(o.Id, o.Id, o.Id) void;
extern "c" fn broder_tab_drag_move(o.Id, f64, bool) void;
extern "c" fn getenv([*:0]const u8) ?[*:0]const u8;

pub const SelectionStyle = enum { soft, classic, contrast, filled, underline, outline };

fn configuredStyle() SelectionStyle {
    const value = getenv("BRODER_TAB_STYLE") orelse return .classic;
    return std.meta.stringToEnum(SelectionStyle, std.mem.span(value)) orelse .classic;
}

fn gray(white: f64) o.Id {
    return o.send(o.cls("NSColor"), "colorWithCalibratedWhite:alpha:", o.Id, .{ white, @as(f64, 1) });
}

fn softSurface(root: ui.View) o.Id {
    const appearance = o.send(ui.native.id(root), "effectiveAppearance", o.Id, .{});
    const names = [_]o.Id{ o.string("NSAppearanceNameDarkAqua"), o.string("NSAppearanceNameAqua") };
    const matches = o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &names, @as(usize, names.len) });
    const dark = std.mem.eql(u8, o.text(o.send(appearance, "bestMatchFromAppearancesWithNames:", o.Id, .{matches})), "NSAppearanceNameDarkAqua");
    // A small chrome tint softens the neutral gray while keeping it opaque over scrolling tabs.
    return o.send(gray(if (dark) 0.76 else 0.88), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, 0.06), n.color("windowBackgroundColor") });
}

fn blue() o.Id {
    return o.send(o.cls("NSColor"), "colorWithCalibratedRed:green:blue:alpha:", o.Id, .{ @as(f64, 0.12), @as(f64, 0.40), @as(f64, 0.86), @as(f64, 1) });
}

fn accent() o.Id {
    return n.color("systemBlueColor");
}
pub const width: f64 = 234;
pub const stride: f64 = 239;
pub const inset: f64 = 2;

pub fn naturalX(index: usize) f64 {
    return inset + @as(f64, @floatFromInt(index)) * stride;
}

pub fn selectedBackground(root: ui.View, style: ?SelectionStyle) o.Id {
    const selection = style orelse configuredStyle();
    return switch (selection) {
        .soft => softSurface(root),
        .classic, .underline, .outline => n.alpha(o.send(n.color("windowBackgroundColor"), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, if (selection == .classic) 0.20 else 0.18), n.color("labelColor") }), 1),
        .contrast => gray(0.96),
        .filled => blue(),
    };
}

pub const Cell = struct {
    root: ui.View,
    button: ui.Button,
    close: ui.Button,
    icon: ui.Image,
    title: ui.Label,
    indicator: o.Id, // Borrowed from the root's layer; never participates in hit testing.
    style: SelectionStyle,
    selected: ?bool = null,
    sticky: bool = false,
    image: o.Id = null, // Borrowed from the NSImageView, which owns it.
    index: ?usize = null,
    drag_index: ?usize = null,
    pub fn init(scope: *ui.Scope, parent: ui.View, context: anytype, comptime select: anytype, comptime close: anytype, symbol: []const u8) Cell {
        const root = ui.native.view(n.view("BroderUIHoverHost", o.rect(0, 5, 234, 30)));
        n.add(ui.native.id(parent), ui.native.id(root));
        o.release(ui.native.id(root));
        const button = ui.native.button(scope, root, "BroderTabButton", .{ .frame = o.rect(0, 0, 234, 30), .on_click = ui.onClick(context, select), .alignment = .left });
        const icon = ui.image(button.view(), .{ .symbol = symbol, .frame = o.rect(10, 7, 16, 16) });
        const close_button = scope.button(root, .{ .frame = o.rect(8, 0, 20, 30), .on_click = ui.onClick(context, close), .accessibility_label = "Close Tab" });
        _ = ui.image(close_button.view(), .{ .symbol = "xmark", .point_size = 11, .frame = o.rect(3, 7, 14, 16) });
        const title = ui.label(button.view(), .{ .frame = o.rect(34, 7, 190, 18), .font_size = 13 });
        o.send(ui.native.id(root), "setWantsLayer:", void, .{true});
        const indicator = o.new("CALayer");
        o.send(indicator, "setFrame:", void, .{o.rect(8, 27, 218, 3)});
        o.send(indicator, "setCornerRadius:", void, .{@as(f64, 1.5)});
        o.send(indicator, "setHidden:", void, .{true});
        o.send(o.send(ui.native.id(root), "layer", o.Id, .{}), "addSublayer:", void, .{indicator});
        o.release(indicator);
        broder_ui_hover_swap(ui.native.id(root), ui.native.id(icon), ui.native.id(close_button));
        return .{ .root = root, .button = button, .close = close_button, .icon = icon, .title = title, .indicator = indicator, .style = configuredStyle() };
    }
    pub fn setStyle(self: *Cell, style: SelectionStyle) void {
        self.style = style;
        if (self.selected) |selected| self.applySelection(selected);
    }

    fn applySelection(self: *Cell, selected: bool) void {
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        // Every selected surface is opaque, including when it sticks over other tabs.
        // The default lifts the original gray surface against the unfilled inactive tabs.
        const background = if (selected) selectedBackground(self.root, self.style) else n.color("clearColor");
        n.background(ui.native.id(self.root), background, if (self.style == .soft) 9 else 6);
        n.border(ui.native.id(self.root), if (selected) 0.14 else 0);
        const layer = o.send(ui.native.id(self.root), "layer", o.Id, .{});
        if (!selected) o.send(layer, "setBorderWidth:", void, .{@as(f64, 0)});
        if (selected and self.style == .soft) {
            o.send(layer, "setBorderColor:", void, .{o.send(n.alpha(n.color("whiteColor"), 0.55), "CGColor", o.Id, .{})});
        }
        if (selected and self.style == .outline) {
            o.send(layer, "setBorderColor:", void, .{o.send(accent(), "CGColor", o.Id, .{})});
            o.send(layer, "setBorderWidth:", void, .{@as(f64, 2)});
        }
        o.send(self.indicator, "setBackgroundColor:", void, .{o.send(accent(), "CGColor", o.Id, .{})});
        o.send(self.indicator, "setHidden:", void, .{!(selected and self.style == .underline)});
        const foreground = if (self.style == .classic) n.color("labelColor") else if (!selected) n.color("secondaryLabelColor") else switch (self.style) {
            .soft => gray(0.12),
            .contrast => n.color("blackColor"),
            .filled => n.color("whiteColor"),
            else => n.color("labelColor"),
        };
        o.send(ui.native.id(self.title), "setTextColor:", void, .{foreground});
        o.send(ui.native.id(self.icon), "setContentTintColor:", void, .{foreground});
        // The hover close glyph follows the selected foreground too.
        const close_icon = o.send(o.send(ui.native.id(self.close), "subviews", o.Id, .{}), "firstObject", o.Id, .{});
        o.send(close_icon, "setContentTintColor:", void, .{foreground});
        o.send(ui.native.id(self.title), "setFont:", void, .{o.send(o.cls("NSFont"), "systemFontOfSize:weight:", o.Id, .{ @as(f64, 13), @as(f64, if (selected and self.style != .classic and self.style != .soft) 0.23 else 0) })});
    }
    pub fn remove(self: *Cell) void {
        self.root.remove();
    }
    pub fn layout(self: *Cell, viewport: o.Rect) void {
        self.layoutDragging(viewport, false);
    }
    pub fn layoutDragging(self: *Cell, viewport: o.Rect, dragging: bool) void {
        self.layoutReordering(viewport, dragging, false);
    }
    pub fn layoutReordering(self: *Cell, viewport: o.Rect, dragging: bool, animate: bool) void {
        const natural = naturalX(self.drag_index orelse self.index orelse return);
        const x = if (!dragging and (self.selected orelse false))
            std.math.clamp(natural, viewport.origin.x + inset, @max(viewport.origin.x + inset, viewport.origin.x + viewport.size.width - width - inset))
        else
            natural;
        const frame = o.rect(x, 5, width, 30);
        if (!std.meta.eql(self.root.frame(), frame)) broder_tab_drag_move(ui.native.id(self.root), x, animate);
        self.sticky = !dragging and (self.selected orelse false) and x != natural;
    }
    pub fn update(self: *Cell, index: usize, title: []const u8, selected: bool, image: o.Id, symbol: []const u8) void {
        if (self.index != index) {
            self.index = index;
            o.send(ui.native.id(self.button), "setTag:", void, .{@as(isize, @intCast(index))});
            o.send(ui.native.id(self.close), "setTag:", void, .{@as(isize, @intCast(index))});
            const menu = o.send(ui.native.id(self.button), "menu", o.Id, .{});
            const items = o.send(menu, "itemArray", o.Id, .{});
            for (0..o.send(items, "count", usize, .{})) |i| o.send(o.send(items, "objectAtIndex:", o.Id, .{i}), "setTag:", void, .{@as(isize, @intCast(index))});
        }
        if (!std.mem.eql(u8, self.title.text(), title)) {
            self.title.setText(title);
            self.button.setAccessibilityLabel(title);
            o.send(ui.native.id(self.button), "setToolTip:", void, .{o.string(title)});
            const label = o.send(o.string("Close "), "stringByAppendingString:", o.Id, .{o.string(title)});
            o.send(ui.native.id(self.close), "setAccessibilityLabel:", void, .{label});
        }
        if (self.selected != selected) {
            self.selected = selected;
            self.applySelection(selected);
        }
        if (self.image != image) {
            if (image) |value| o.send(ui.native.id(self.icon), "setImage:", void, .{value}) else self.icon.setSymbol(symbol);
            self.image = image;
        }
    }
};
