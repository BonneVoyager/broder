//! AppKit controls and geometry. No Swift or SwiftUI runtime is linked.
const o = @import("objc.zig");
pub const Id = o.Id;
pub const Rect = o.Rect;
pub const send = o.send;
pub const str = o.string;
pub fn frame(target: Id, value: Rect) void {
    send(target, "setFrame:", void, .{value});
}
pub fn bounds(target: Id) Rect {
    return send(target, "bounds", Rect, .{});
}
pub fn add(parent: Id, child: Id) void {
    send(parent, "addSubview:", void, .{child});
}
pub fn addBelow(parent: Id, child: Id, sibling: Id) void {
    send(parent, "addSubview:positioned:relativeTo:", void, .{ child, @as(isize, -1), sibling });
}
pub fn remove(target: Id) void {
    send(target, "removeFromSuperview", void, .{});
}
pub fn clear(target: Id) void {
    const children = send(send(target, "subviews", Id, .{}), "copy", Id, .{});
    defer o.release(children);
    const count = send(children, "count", usize, .{});
    for (0..count) |i| remove(send(children, "objectAtIndex:", Id, .{i}));
}
pub fn view(class: [*:0]const u8, rect: Rect) Id {
    return send(send(o.cls(class), "alloc", Id, .{}), "initWithFrame:", Id, .{rect});
}
pub fn color(comptime name: [*:0]const u8) Id {
    return send(o.cls("NSColor"), name, Id, .{});
}
pub fn isDark(view_: Id) bool {
    const appearance = send(view_, "effectiveAppearance", Id, .{});
    const names = [_]Id{ str("NSAppearanceNameDarkAqua"), str("NSAppearanceNameAqua") };
    const matches = send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &names, @as(usize, names.len) });
    return send(send(appearance, "bestMatchFromAppearancesWithNames:", Id, .{matches}), "isEqualToString:", bool, .{names[0]});
}
pub fn alpha(value: Id, opacity: f64) Id {
    return send(value, "colorWithAlphaComponent:", Id, .{opacity});
}
pub fn background(view_: Id, value: Id, radius: f64) void {
    send(view_, "setWantsLayer:", void, .{true});
    const layer = send(view_, "layer", Id, .{});
    send(layer, "setBackgroundColor:", void, .{send(value, "CGColor", Id, .{})});
    send(layer, "setCornerRadius:", void, .{radius});
}
pub fn border(view_: Id, opacity: f64) void {
    const layer = send(view_, "layer", Id, .{});
    send(layer, "setBorderColor:", void, .{send(alpha(color("labelColor"), opacity), "CGColor", Id, .{})});
    send(layer, "setBorderWidth:", void, .{@as(f64, 1)});
}
pub fn label(parent: Id, text: []const u8, rect: Rect, size: f64, secondary: bool) Id {
    const value = send(o.cls("NSTextField"), "labelWithString:", Id, .{str(text)});
    frame(value, rect);
    send(value, "setFont:", void, .{send(o.cls("NSFont"), "systemFontOfSize:", Id, .{size})});
    send(value, "setTextColor:", void, .{if (secondary) color("secondaryLabelColor") else color("labelColor")});
    send(value, "setLineBreakMode:", void, .{@as(usize, 4)});
    add(parent, value);
    return value;
}
pub fn icon(parent: Id, name: []const u8, rect: Rect) Id {
    const image = send(o.cls("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:", Id, .{ str(name), @as(Id, null) });
    const value = send(o.cls("NSImageView"), "imageViewWithImage:", Id, .{image});
    frame(value, rect);
    add(parent, value);
    return value;
}
pub fn field(parent: Id, placeholder: []const u8, rect: Rect, delegate: Id) Id {
    const value = view("NSTextField", rect);
    send(value, "setDelegate:", void, .{delegate});
    send(value, "setPlaceholderString:", void, .{str(placeholder)});
    send(value, "setAccessibilityLabel:", void, .{str(placeholder)});
    send(value, "setFocusRingType:", void, .{@as(usize, 1)});
    send(value, "setUsesSingleLineMode:", void, .{true});
    send(value, "setLineBreakMode:", void, .{@as(usize, 2)});
    // Single-line clipping alone does not make the field editor follow the
    // insertion point when an address is wider than the input.
    send(send(value, "cell", Id, .{}), "setScrollable:", void, .{true});
    add(parent, value);
    o.release(value);
    return value;
}
pub fn scroll(parent: Id, rect: Rect, document: Id, vertical: bool) Id {
    const value = view("NSScrollView", rect);
    send(value, "setDrawsBackground:", void, .{false});
    send(value, "setAutomaticallyAdjustsContentInsets:", void, .{false});
    send(value, "setHasVerticalScroller:", void, .{vertical});
    send(value, "setDocumentView:", void, .{document});
    add(parent, value);
    o.release(value);
    return value;
}
pub fn material(parent: Id, rect: Rect, material_: isize, within: bool) Id {
    const value = view("NSVisualEffectView", rect);
    send(value, "setMaterial:", void, .{material_});
    send(value, "setBlendingMode:", void, .{@as(isize, if (within) 1 else 0)});
    send(value, "setState:", void, .{@as(isize, if (within) 1 else 0)});
    addBelow(parent, value, null);
    o.release(value);
    return value;
}
/// Decorative glass stays behind sibling controls and never intercepts input.
/// Older macOS versions keep the caller's visual-effect or color fallback.
pub fn glassBackdrop(parent: Id, rect: Rect, radius: f64) Id {
    if (o.objc_getClass("OrigamiGlassBackdrop") == null) return null;
    const value = view("OrigamiGlassBackdrop", rect);
    send(value, "setStyle:", void, .{@as(isize, 0)});
    send(value, "setCornerRadius:", void, .{radius});
    send(value, "setAutoresizingMask:", void, .{@as(usize, 18)});
    addBelow(parent, value, null);
    o.release(value);
    return value;
}
