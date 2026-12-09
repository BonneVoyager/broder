//! Tab capsule, selection, hover, close and drag presentation.
//! Only changed properties reach AppKit.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" fn broder_ui_hover_swap(o.Id, o.Id, o.Id) void;
const motion = @import("tab_animation.zig");
const strip = @import("tab_strip.zig");
const page_contents = @import("page_contents.zig");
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
    const dark = n.isDark(ui.native.id(root));
    // A small chrome tint softens the neutral gray.
    return o.send(gray(if (dark) 0.76 else 0.88), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, 0.06), n.color("windowBackgroundColor") });
}

fn blue() o.Id {
    return o.send(o.cls("NSColor"), "colorWithCalibratedRed:green:blue:alpha:", o.Id, .{ @as(f64, 0.12), @as(f64, 0.40), @as(f64, 0.86), @as(f64, 1) });
}

fn accent() o.Id {
    return n.color("systemBlueColor");
}
pub const inset = strip.inset;
pub const glyph_size = page_contents.glyph_size;
pub const icon_size = page_contents.icon_size;
pub const loading_scale = page_contents.loading_scale;
pub const opening_width: f64 = 40;

pub fn selectedBackground(root: ui.View, style: ?SelectionStyle) o.Id {
    const selection = style orelse configuredStyle();
    return switch (selection) {
        .soft => softSurface(root),
        .classic, .underline, .outline => n.alpha(o.send(n.color("windowBackgroundColor"), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, if (selection == .classic) 0.20 else 0.18), n.color("labelColor") }), 1),
        .contrast => gray(0.96),
        .filled => blue(),
    };
}

/// Quiet glass for a control that shows a capsule only under the pointer.
pub fn hoverBackdrop(parent: ui.View) o.Id {
    const glass = n.glassBackdrop(ui.native.id(parent), n.bounds(ui.native.id(parent)), 15);
    o.send(glass, "setAlphaValue:", void, .{@as(f64, 0.25)});
    return glass;
}

pub const Cell = struct {
    root: ui.View,
    glass: o.Id,
    button: ui.Button,
    close: ui.Button,
    contents: page_contents.Contents,
    indicator: o.Id,
    style: SelectionStyle,
    selected: ?bool = null,
    laid_out: bool = false,
    opening: bool = false,
    index: ?usize = null,
    drag_index: ?usize = null,
    pub fn init(scope: *ui.Scope, parent: ui.View, context: anytype, comptime select: anytype, comptime close: anytype, symbol: []const u8) Cell {
        const style = configuredStyle();
        const root = ui.native.view(n.view("BroderUIHoverHost", o.rect(0, 5, 234, 30)));
        n.add(ui.native.id(parent), ui.native.id(root));
        o.release(ui.native.id(root));
        const glass = if (style == .classic) n.glassBackdrop(ui.native.id(root), n.bounds(ui.native.id(root)), 15) else null;
        const button = ui.native.button(scope, root, "BroderTabButton", .{ .frame = o.rect(0, 0, 234, 30), .on_click = ui.onClick(context, select), .alignment = .left });
        o.send(ui.native.id(button), "setGlass:", void, .{glass});
        const close_button = scope.button(root, .{ .frame = o.rect(10, 0, 20, 30), .on_click = ui.onClick(context, close), .accessibility_label = "Close Tab" });
        _ = ui.image(close_button.view(), .{ .symbol = "xmark", .point_size = 11, .frame = o.rect(3, 7, 14, 16) });
        const contents = page_contents.Contents.init(button.view(), symbol);
        o.send(ui.native.id(root), "setWantsLayer:", void, .{true});
        o.send(o.send(ui.native.id(root), "layer", o.Id, .{}), "setMasksToBounds:", void, .{true});
        const indicator = o.new("CALayer");
        o.send(indicator, "setFrame:", void, .{o.rect(8, 27, 218, 3)});
        o.send(indicator, "setCornerRadius:", void, .{@as(f64, 1.5)});
        o.send(indicator, "setHidden:", void, .{true});
        o.send(o.send(ui.native.id(root), "layer", o.Id, .{}), "addSublayer:", void, .{indicator});
        o.release(indicator);
        broder_ui_hover_swap(ui.native.id(root), ui.native.id(contents.glyph), ui.native.id(close_button));
        return .{ .root = root, .glass = glass, .button = button, .close = close_button, .contents = contents, .indicator = indicator, .style = style };
    }
    pub fn setStyle(self: *Cell, style: SelectionStyle) void {
        if (style != .classic) {
            o.send(ui.native.id(self.root), "setBackdrop:", void, .{@as(o.Id, null)});
            n.remove(self.glass);
            self.glass = null;
        } else if (self.glass == null) {
            self.glass = n.glassBackdrop(ui.native.id(self.root), n.bounds(ui.native.id(self.root)), 15);
            if (self.glass != null) o.send(ui.native.id(self.root), "addSubview:positioned:relativeTo:", void, .{ self.glass, @as(isize, -1), ui.native.id(self.button) });
        }
        o.send(ui.native.id(self.button), "setGlass:", void, .{self.glass});
        self.style = style;
        if (self.selected) |selected| self.applySelection(selected);
    }

    fn applySelection(self: *Cell, selected: bool) void {
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        const glass = self.glass != null and self.style == .classic;
        // Only the selected tab has a capsule. The others are bare favicon and
        // title, with a quieter capsule while the pointer is over them. Hiding
        // glass is not enough: AppKit still draws a hidden glass view into
        // cached displays, so it leaves the view tree instead.
        o.send(ui.native.id(self.root), "setBackdrop:", void, .{if (glass and !selected) self.glass else null});
        o.send(self.glass, "setAlphaValue:", void, .{@as(f64, if (selected) 1 else 0.25)});
        if (glass and selected and o.send(self.glass, "superview", o.Id, .{}) == null) {
            n.frame(self.glass, n.bounds(ui.native.id(self.root)));
            o.send(ui.native.id(self.root), "addSubview:positioned:relativeTo:", void, .{ self.glass, @as(isize, -1), ui.native.id(self.button) });
        }
        const background = if (selected and !glass) selectedBackground(self.root, self.style) else n.color("clearColor");
        n.background(ui.native.id(self.root), background, if (self.style == .classic) 15 else if (self.style == .soft) 9 else 6);
        n.border(ui.native.id(self.root), if (selected and !glass) 0.14 else 0);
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
        self.contents.setAppearance(foreground, accent(), if (selected and self.style != .classic and self.style != .soft) 0.23 else 0);
        // The hover close glyph follows the selected foreground too.
        const close_icon = o.send(o.send(ui.native.id(self.close), "subviews", o.Id, .{}), "firstObject", o.Id, .{});
        o.send(close_icon, "setContentTintColor:", void, .{foreground});
    }
    pub fn remove(self: *Cell) void {
        self.root.remove();
    }
    pub fn layout(self: *Cell, geometry: strip.Layout, animate: bool) void {
        const position = geometry.x(self.drag_index orelse self.index orelse return);
        const target = o.rect(if (geometry.vertical) strip.inset else position, if (geometry.vertical) position else 5, geometry.width, 30);
        self.layoutFrame(target, animate);
    }
    pub fn layoutFrame(self: *Cell, target: o.Rect, animate: bool) void {
        const width = target.size.width;
        const fresh = !self.laid_out;
        self.laid_out = true;
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        self.button.view().setFrame(o.rect(0, 0, width, 30));
        self.layoutContents(width);
        o.send(self.indicator, "setFrame:", void, .{o.rect(8, 27, @max(0, width - 16), 3)});
        const mask_frame = o.rect(0, 0, self.contents.title.view().frame().size.width + 40, 18);
        if (fresh and self.opening and motion.enabled()) {
            self.root.setFrame(o.rect(target.origin.x, target.origin.y, @min(opening_width, width), 30));
            motion.scalar(o.send(ui.native.id(self.contents.glyph), "layer", o.Id, .{}), "opacity", "broder.tab-appear", 0, 1, 0.12, 0);
            motion.scalar(self.contents.title_mask, "bounds.size.width", "broder.tab-title-reveal", 0, mask_frame.size.width, 0.30, 0.12);
            motion.scalar(o.send(ui.native.id(self.contents.title), "layer", o.Id, .{}), "opacity", "broder.tab-title-fade", 0, 1, 0.20, 0.12);
        }
        if (fresh or !std.meta.eql(self.root.frame(), target)) motion.frame(ui.native.id(self.root), target, animate or (fresh and self.opening));
        self.opening = false;
    }

    fn layoutContents(self: *Cell, width: f64) void {
        self.contents.layout(width);
        self.layoutClose();
    }
    pub fn layoutClose(self: *Cell) void {
        const width = self.button.view().frame().size.width;
        const glyph = self.contents.glyph.frame();
        const paired = width < 56 and (self.contents.marked() or self.contents.popup_blocked);
        const close_width = if (paired) @min(20, glyph.size.width) else @min(20, width * 0.6);
        self.close.view().setFrame(o.rect(@max(0, glyph.origin.x + (glyph.size.width - close_width) / 2), 0, close_width, 30));
    }
    pub fn setPlayingAudio(self: *Cell, playing: bool) void {
        self.contents.setPlayingAudio(playing);
        self.layoutClose();
    }
    pub fn setLoading(self: *Cell, loading: bool) void {
        self.contents.setLoading(loading);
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
        const title_changed = !std.mem.eql(u8, self.contents.title.text(), title);
        const image_changed = self.contents.image != image;
        self.contents.update(title, image, symbol);
        if (title_changed) {
            const label = o.send(o.string("Close "), "stringByAppendingString:", o.Id, .{o.string(title)});
            o.send(ui.native.id(self.close), "setAccessibilityLabel:", void, .{label});
        }
        if (self.selected != selected or image_changed) {
            self.selected = selected;
            self.applySelection(selected);
        }
        self.layoutClose();
    }
};
