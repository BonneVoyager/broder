//! Native AppKit helpers for the command palette's search input header.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" var NSFontAttributeName: o.Id;

fn node(parent: ui.View, decorative: bool) ui.View {
    const value = n.view(if (decorative) "OrigamiDecoration" else "OrigamiView", .{});
    n.add(ui.native.id(parent), value);
    o.release(value);
    return ui.native.view(value);
}

fn place(view: ui.View, rect: o.Rect) void {
    if (!std.meta.eql(view.frame(), rect)) view.setFrame(rect);
}

/// The same grey as the palette rows below, which `rui` draws with AppKit's label colours.
pub fn secondaryImage(image: ui.Image) void {
    o.send(ui.native.id(image), "setContentTintColor:", void, .{n.color("secondaryLabelColor")});
}

fn textWidth(label: ui.Label) f64 {
    const font = o.send(ui.native.id(label), "font", o.Id, .{});
    const attributes = o.send(o.cls("NSDictionary"), "dictionaryWithObject:forKey:", o.Id, .{ font, NSFontAttributeName });
    const text = o.send(ui.native.id(label), "stringValue", o.Id, .{});
    return @ceil(o.send(text, "sizeWithAttributes:", o.Size, .{attributes}).width);
}

pub const Keycap = struct {
    pub const Content = union(enum) { text: []const u8 };
    root: ui.View,
    label: ui.Label,
    width: f64 = 22,

    pub fn init(parent: ui.View, content: Content) Keycap {
        const root = node(parent, true);
        n.background(ui.native.id(root), n.alpha(n.color("labelColor"), 0.05), 5);
        n.border(ui.native.id(root), 0.16);
        const label = ui.label(root, .{ .font_size = 11, .weight = .medium, .monospaced = true, .alignment = .center, .color = .secondary });
        for ([_]o.Id{ ui.native.id(root), ui.native.id(label) }) |control| {
            o.send(control, "setAccessibilityElement:", void, .{false});
        }
        label.setText(content.text);
        const width = @max(22, textWidth(label) + 10);
        place(root, o.rect(0, 0, width, 22));
        place(label.view(), o.rect(0, 3, width, 16));
        return .{ .root = root, .label = label, .width = width };
    }
};
