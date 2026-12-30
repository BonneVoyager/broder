//! Explicit frame layout: call arrange again after changing bounds or state.
const std = @import("std");
const ui = @import("ui.zig");
const n = @import("ui_native.zig");
const o = @import("objc.zig");
pub const Insets = struct { top: f64 = 0, right: f64 = 0, bottom: f64 = 0, left: f64 = 0 };
pub const Length = union(enum) { fixed: f64, flex: f64 };
pub const CrossAlignment = enum { start, center, end, stretch };
pub const Child = struct { view: ui.View, length: Length, cross: ?f64 = null };
pub const Options = struct { frame: ui.Rect = .{}, gap: f64 = 0, padding: Insets = .{}, alignment: CrossAlignment = .stretch };
const Axis = enum { horizontal, vertical };
pub const LayoutError = error{ InvalidGeometry, InsufficientSpace };
fn valid(value: f64) bool {
    return std.math.isFinite(value) and value >= 0;
}
fn checkInsets(insets: Insets) LayoutError!void {
    inline for (.{ "top", "right", "bottom", "left" }) |field| if (!valid(@field(insets, field))) return error.InvalidGeometry;
}
fn node(parent: ui.View, frame: ui.Rect) ui.View {
    ui.register();
    const value = n.view("OrigamiView", frame);
    n.add(ui.native.id(parent), value);
    o.release(value);
    return ui.native.view(value);
}
pub const Stack = struct {
    node: ui.View,
    axis: Axis,
    options: Options,
    pub fn view(self: Stack) ui.View {
        return self.node;
    }
    pub fn arrange(self: Stack, children: []const Child) LayoutError!void {
        const bounds = self.node.bounds();
        const p = self.options.padding;
        try checkInsets(p);
        if (!valid(self.options.gap) or !valid(bounds.size.width) or !valid(bounds.size.height)) return error.InvalidGeometry;
        const horizontal = self.axis == .horizontal;
        const major = if (horizontal) bounds.size.width - p.left - p.right else bounds.size.height - p.top - p.bottom;
        const minor = if (horizontal) bounds.size.height - p.top - p.bottom else bounds.size.width - p.left - p.right;
        var occupied: f64 = if (children.len == 0) 0 else @as(f64, @floatFromInt(children.len - 1)) * self.options.gap;
        var weight: f64 = 0;
        // Validate the whole update before mutating a single native frame.
        for (children) |child| {
            switch (child.length) {
                .fixed => |size| {
                    if (!valid(size)) return error.InvalidGeometry;
                    occupied += size;
                },
                .flex => |size| {
                    if (!valid(size) or size == 0) return error.InvalidGeometry;
                    weight += size;
                },
            }
            if (child.cross) |size| {
                if (!valid(size)) return error.InvalidGeometry;
                if (size > minor) return error.InsufficientSpace;
            }
        }
        if (!std.math.isFinite(occupied) or !std.math.isFinite(weight)) return error.InvalidGeometry;
        if (major < occupied or minor < 0) return error.InsufficientSpace;
        var cursor = if (horizontal) p.left else p.top;
        for (children) |child| {
            const size = switch (child.length) {
                .fixed => |x| x,
                .flex => |x| (major - occupied) * x / weight,
            };
            const cross = if (self.options.alignment == .stretch) minor else child.cross orelse minor;
            const offset = (if (horizontal) p.top else p.left) + switch (self.options.alignment) {
                .start, .stretch => @as(f64, 0),
                .center => (minor - cross) / 2,
                .end => minor - cross,
            };
            n.add(ui.native.id(self.node), ui.native.id(child.view));
            child.view.setFrame(if (horizontal) o.rect(cursor, offset, size, cross) else o.rect(offset, cursor, cross, size));
            cursor += size + self.options.gap;
        }
    }
};
pub fn row(parent: ui.View, options: Options) Stack {
    return .{ .node = node(parent, options.frame), .axis = .horizontal, .options = options };
}
pub fn column(parent: ui.View, options: Options) Stack {
    return .{ .node = node(parent, options.frame), .axis = .vertical, .options = options };
}
pub const OverlayChild = struct { view: ui.View, inset: Insets = .{} };
pub const Overlay = struct {
    node: ui.View,
    pub fn view(self: Overlay) ui.View {
        return self.node;
    }
    pub fn arrange(self: Overlay, children: []const OverlayChild) LayoutError!void {
        const size = self.node.bounds().size;
        if (!valid(size.width) or !valid(size.height)) return error.InvalidGeometry;
        for (children) |child| {
            try checkInsets(child.inset);
            if (size.width < child.inset.left + child.inset.right or size.height < child.inset.top + child.inset.bottom) return error.InsufficientSpace;
        }
        for (children) |child| {
            n.add(ui.native.id(self.node), ui.native.id(child.view));
            child.view.setFrame(o.rect(child.inset.left, child.inset.top, size.width - child.inset.left - child.inset.right, size.height - child.inset.top - child.inset.bottom));
        }
    }
};
pub fn overlay(parent: ui.View, options: struct { frame: ui.Rect = .{} }) Overlay {
    return .{ .node = node(parent, options.frame) };
}
