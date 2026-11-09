//! WebKit owns window.open parsing (including popup=no and noopener). Keep
//! native placement separate from the browsing context/configuration it creates.
const std = @import("std");
const o = @import("objc.zig");

// Browser chrome needs more room than WebCore's generic 100x100 minimum.
pub const minimum_viewport = o.Size{ .width = 240, .height = 160 };
const default_viewport = o.Size{ .width = 600, .height = 600 };

fn finite(value: ?f64) ?f64 {
    const number_ = value orelse return null;
    return if (std.math.isFinite(number_)) number_ else null;
}

pub fn validBounds(rect: o.Rect) bool {
    return std.math.isFinite(rect.origin.x) and std.math.isFinite(rect.origin.y) and
        std.math.isFinite(rect.size.width) and std.math.isFinite(rect.size.height) and
        rect.size.width > 0 and rect.size.height > 0 and
        std.math.isFinite(rect.origin.x + rect.size.width) and std.math.isFinite(rect.origin.y + rect.size.height);
}

pub fn minimumSize(visible: o.Rect, chrome: o.Size) o.Size {
    return .{ .width = @min(minimum_viewport.width + chrome.width, visible.size.width), .height = @min(minimum_viewport.height + chrome.height, visible.size.height) };
}

pub fn wantsPopup(features: o.Id) bool {
    if (o.send(features, "respondsToSelector:", bool, .{o.sel("_wantsPopup")}))
        return o.send(features, "_wantsPopup", bool, .{});
    // Older engines expose only the legacy optional features. A missing value
    // differs from an explicitly hidden toolbar or a coordinate of zero.
    inline for (.{ "menuBarVisibility", "statusBarVisibility", "toolbarsVisibility", "allowsResizing" }) |name| {
        const value = o.send(features, name, o.Id, .{});
        if (value != null and !o.send(value, "boolValue", bool, .{})) return true;
    }
    inline for (.{ "x", "y", "width", "height" }) |name|
        if (number(features, name) != null) return true;
    return false;
}

fn number(features: o.Id, comptime name: [:0]const u8) ?f64 {
    const value = o.send(features, name, o.Id, .{}) orelse return null;
    const result = o.send(value, "doubleValue", f64, .{});
    return finite(result);
}

pub const Geometry = struct {
    x: ?f64 = null,
    y: ?f64 = null,
    width: ?f64 = null,
    height: ?f64 = null,

    pub fn read(features: o.Id) Geometry {
        return .{ .x = number(features, "x"), .y = number(features, "y"), .width = number(features, "width"), .height = number(features, "height") };
    }

    /// Width/height describe the page viewport; x/y describe the outer window
    /// in web screen coordinates (top-left of the primary display).
    pub fn frame(self: Geometry, parent: o.Rect, visible: o.Rect, primary_top: f64, chrome: o.Size) ?o.Rect {
        if (!validBounds(visible) or !std.math.isFinite(primary_top) or
            !std.math.isFinite(chrome.width) or !std.math.isFinite(chrome.height) or chrome.width < 0 or chrome.height < 0) return null;
        // Bound dimensions before adding chrome, and y before converting its
        // coordinate system. Even finite f64 extremes must never overflow.
        const size = o.Size{
            .width = dimension(self.width, default_viewport.width, minimum_viewport.width, visible.size.width, chrome.width),
            .height = dimension(self.height, default_viewport.height, minimum_viewport.height, visible.size.height, chrome.height),
        };
        const anchor = if (validBounds(parent)) parent else visible;
        const x = finite(self.x) orelse (anchor.origin.x + (anchor.size.width - size.width) / 2);
        const top = if (finite(self.y)) |requested| std.math.clamp(requested, primary_top - visible.origin.y - visible.size.height, primary_top - visible.origin.y - size.height) else null;
        const y = if (top) |value| primary_top - value - size.height else anchor.origin.y + (anchor.size.height - size.height) / 2;
        return constrain(o.rect(x, y, size.width, size.height), visible, visible, minimumSize(visible, chrome));
    }
};

fn dimension(requested: ?f64, default: f64, minimum: f64, available: f64, chrome: f64) f64 {
    const value = finite(requested) orelse default;
    const maximum = @max(0, available - chrome);
    // Zero means no requested size in window.open. Negative sizes are clamped
    // to the minimum, like WebCore's window-rectangle adjustment.
    return @min(available, std.math.clamp(if (value == 0) default else value, @min(minimum, maximum), maximum) + chrome);
}

/// Native boundary for restored/adjusted rectangles. Follow WebCore's
/// LocalDOMWindow::adjustWindowRect policy: retain valid fallback components,
/// clamp dimensions to the UI minimum and screen maximum, then clamp position.
/// https://github.com/WebKit/WebKit/blob/main/Source/WebCore/page/LocalDOMWindow.cpp
pub fn constrain(frame: o.Rect, fallback: o.Rect, visible: o.Rect, minimum: o.Size) ?o.Rect {
    if (!validBounds(visible) or !std.math.isFinite(minimum.width) or !std.math.isFinite(minimum.height) or minimum.width <= 0 or minimum.height <= 0) return null;
    const base = if (validBounds(fallback)) fallback else visible;
    const width = std.math.clamp(finite(frame.size.width) orelse base.size.width, @min(minimum.width, visible.size.width), visible.size.width);
    const height = std.math.clamp(finite(frame.size.height) orelse base.size.height, @min(minimum.height, visible.size.height), visible.size.height);
    return o.rect(
        std.math.clamp(finite(frame.origin.x) orelse base.origin.x, visible.origin.x, visible.origin.x + visible.size.width - width),
        std.math.clamp(finite(frame.origin.y) orelse base.origin.y, visible.origin.y, visible.origin.y + visible.size.height - height),
        width,
        height,
    );
}

test "popup geometry uses viewport dimensions and keeps windows on screen" {
    const visible = o.rect(0, 40, 1440, 830);
    const parent = o.rect(100, 100, 1000, 700);
    const chrome = o.Size{ .width = 10, .height = 46 };
    const positioned = (Geometry{ .x = 120, .y = 80, .width = 420, .height = 300 }).frame(parent, visible, 900, chrome).?;
    try std.testing.expectEqual(o.rect(120, 474, 430, 346), positioned);
    const oversized = (Geometry{ .x = -9000, .y = 9000, .width = 9000, .height = 9000 }).frame(parent, visible, 900, chrome).?;
    try std.testing.expectEqual(visible, oversized);
    const tiny = (Geometry{ .x = 0, .y = 0, .width = 1, .height = 1 }).frame(parent, visible, 900, chrome).?;
    try std.testing.expectEqual(o.rect(0, 664, 250, 206), tiny);
    const secondary = (Geometry{ .x = -1200, .y = 100, .width = 420, .height = 300 }).frame(parent, o.rect(-1440, 0, 1440, 900), 900, chrome).?;
    try std.testing.expectEqual(o.rect(-1200, 454, 430, 346), secondary);
    const defaults = (Geometry{ .width = 0, .height = std.math.nan(f64) }).frame(parent, visible, 900, chrome).?;
    try std.testing.expectEqual(o.Size{ .width = 610, .height = 646 }, defaults.size);
}

test "popup bounds reject invalid displays and contain adversarial numbers" {
    const visible = o.rect(-1440, 40, 1440, 830);
    const parent = o.rect(-1200, 100, 1000, 700);
    const chrome = o.Size{ .width = 10, .height = 46 };
    const minimum = minimumSize(visible, chrome);
    const fallback = (Geometry{}).frame(parent, visible, 900, chrome).?;
    const values = [_]f64{ std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64), std.math.floatMax(f64), -std.math.floatMax(f64), -1, 0, 0.01, 1, 1000000000 };
    for (values) |coordinate| for (values) |size| {
        const opened = (Geometry{ .x = coordinate, .y = coordinate, .width = size, .height = size }).frame(parent, visible, 900, chrome).?;
        const restored = constrain(o.rect(coordinate, coordinate, size, size), fallback, visible, minimum).?;
        for ([_]o.Rect{ opened, restored }) |result| {
            try std.testing.expect(validBounds(result));
            try std.testing.expect(result.size.width >= minimum.width and result.size.height >= minimum.height);
            try std.testing.expect(result.origin.x >= visible.origin.x and result.origin.y >= visible.origin.y);
            try std.testing.expect(result.origin.x + result.size.width <= visible.origin.x + visible.size.width);
            try std.testing.expect(result.origin.y + result.size.height <= visible.origin.y + visible.size.height);
            try std.testing.expectEqual(result, constrain(result, fallback, visible, minimum).?);
        }
    };
    try std.testing.expectEqual(fallback, constrain(o.rect(std.math.nan(f64), std.math.inf(f64), std.math.nan(f64), -std.math.inf(f64)), fallback, visible, minimum).?);
    try std.testing.expectEqual(minimum, (Geometry{ .width = -1, .height = -10 }).frame(parent, visible, 900, chrome).?.size);
    const small_screen = o.rect(0, 0, 180, 120);
    try std.testing.expectEqual(small_screen, (Geometry{ .width = 1, .height = 1 }).frame(parent, small_screen, 120, chrome).?);
    try std.testing.expectEqual(small_screen, constrain(o.rect(-999, 999, 0, -1), fallback, small_screen, minimum).?);
    for ([_]o.Rect{ .{}, o.rect(0, 0, -1, 300), o.rect(std.math.nan(f64), 0, 1000, 800), o.rect(0, 0, std.math.inf(f64), 800) }) |invalid| {
        try std.testing.expect((Geometry{}).frame(parent, invalid, 900, chrome) == null);
        try std.testing.expect(constrain(parent, fallback, invalid, minimum) == null);
    }
}
