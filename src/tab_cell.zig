//! One persistent cell per tab. Only changed properties reach AppKit.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" fn broder_ui_hover_swap(o.Id, o.Id, o.Id) void;
pub const width: f64 = 234;
pub const stride: f64 = 239;
pub const inset: f64 = 2;

pub fn naturalX(index: usize) f64 {
    return inset + @as(f64, @floatFromInt(index)) * stride;
}

pub const Cell = struct {
    root: ui.View,
    button: ui.Button,
    close: ui.Button,
    icon: ui.Image,
    title: ui.Label,
    selected: ?bool = null,
    sticky: bool = false,
    image: o.Id = null, // Borrowed from the NSImageView, which owns it.
    index: ?usize = null,
    pub fn init(scope: *ui.Scope, parent: ui.View, context: anytype, comptime select: anytype, comptime close: anytype, symbol: []const u8) Cell {
        const root = ui.native.view(n.view("BroderUIHoverHost", o.rect(0, 5, 234, 30)));
        n.add(ui.native.id(parent), ui.native.id(root));
        o.release(ui.native.id(root));
        const button = scope.button(root, .{ .frame = o.rect(0, 0, 234, 30), .on_click = ui.onClick(context, select), .alignment = .left });
        const icon = ui.image(button.view(), .{ .symbol = symbol, .frame = o.rect(10, 7, 16, 16) });
        const close_button = scope.button(root, .{ .frame = o.rect(8, 0, 20, 30), .on_click = ui.onClick(context, close), .accessibility_label = "Close Tab" });
        _ = ui.image(close_button.view(), .{ .symbol = "xmark", .point_size = 11, .frame = o.rect(3, 7, 14, 16) });
        const title = ui.label(button.view(), .{ .frame = o.rect(34, 7, 190, 18), .font_size = 13 });
        broder_ui_hover_swap(ui.native.id(root), ui.native.id(icon), ui.native.id(close_button));
        return .{ .root = root, .button = button, .close = close_button, .icon = icon, .title = title };
    }
    pub fn remove(self: *Cell) void {
        self.root.remove();
    }
    pub fn layout(self: *Cell, viewport: o.Rect) void {
        const natural = naturalX(self.index orelse return);
        const x = if (self.selected orelse false)
            std.math.clamp(natural, viewport.origin.x + inset, @max(viewport.origin.x + inset, viewport.origin.x + viewport.size.width - width - inset))
        else
            natural;
        const frame = o.rect(x, 5, width, 30);
        if (!std.meta.eql(self.root.frame(), frame)) self.root.setFrame(frame);
        self.sticky = (self.selected orelse false) and x != natural;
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
            // An opaque selected surface hides the titles and icons scrolling below it.
            const background = if (selected)
                n.alpha(o.send(n.color("windowBackgroundColor"), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, 0.10), n.color("labelColor") }), 1)
            else
                n.alpha(n.color("labelColor"), 0.035);
            n.background(ui.native.id(self.root), background, 6);
            n.border(ui.native.id(self.root), if (selected) 0.14 else 0.06);
        }
        if (self.image != image) {
            if (image) |value| o.send(ui.native.id(self.icon), "setImage:", void, .{value}) else self.icon.setSymbol(symbol);
            self.image = image;
        }
    }
};
