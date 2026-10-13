//! Fade only the scrolling background tabs; the selected cell stays above the mask.
const std = @import("std");
const o = @import("objc.zig");
const n = @import("ui_native.zig");

pub const fade_width: f64 = 24;
pub const sticky_gap: f64 = 4;
pub const Edge = struct { position: f64, fade: f64 };

/// The midpoint of each cell divides its before/after drop targets.
pub fn insertionSlot(x: f64, count: usize) usize {
    const cell = @import("tab_cell.zig");
    if (!std.math.isFinite(x) or x < cell.inset + cell.width / 2) return 0;
    const slot = @floor((x - cell.inset - cell.width / 2) / cell.stride) + 1;
    return @intFromFloat(@min(slot, @as(f64, @floatFromInt(count))));
}

test "tab insertion uses cell midpoints and clamps both ends" {
    const cell = @import("tab_cell.zig");
    try std.testing.expectEqual(@as(usize, 0), insertionSlot(-100, 4));
    for (0..4) |i| {
        const middle = cell.naturalX(i) + cell.width / 2;
        try std.testing.expectEqual(i, insertionSlot(middle - 1, 4));
        try std.testing.expectEqual(i + 1, insertionSlot(middle, 4));
    }
    try std.testing.expectEqual(@as(usize, 4), insertionSlot(10000, 4));
    try std.testing.expectEqual(@as(usize, 0), insertionSlot(10000, 0));
}

pub const Fades = struct {
    layer: o.Id, // Borrowed from the background view's layer mask.
    previous: ?Geometry = null,

    const Geometry = struct { frame: o.Rect, left: f64, right: f64 };

    pub fn init(background: o.Id) Fades {
        o.send(background, "setWantsLayer:", void, .{true});
        const layer = o.new("CAGradientLayer");
        defer o.release(layer);
        o.send(layer, "setStartPoint:", void, .{o.Point{ .x = 0, .y = 0.5 }});
        o.send(layer, "setEndPoint:", void, .{o.Point{ .x = 1, .y = 0.5 }});
        o.send(o.send(background, "layer", o.Id, .{}), "setMask:", void, .{layer});
        return .{ .layer = layer };
    }

    pub fn update(self: *Fades, viewport: o.Rect, document_width: f64, sticky_left: ?Edge, sticky_right: ?Edge) void {
        const start = if (sticky_left) |edge| edge.position else viewport.origin.x;
        const end = if (sticky_right) |edge| edge.position else viewport.origin.x + viewport.size.width;
        const width = @max(0, end - start);
        const geometry = Geometry{
            .frame = o.rect(start, 0, width, viewport.size.height),
            .left = @min(width / 2, if (sticky_left) |edge| edge.fade else @min(fade_width, @max(0, viewport.origin.x))),
            .right = @min(width / 2, if (sticky_right) |edge| edge.fade else @min(fade_width, @max(0, document_width - end))),
        };
        if (self.previous) |previous| if (std.meta.eql(previous, geometry)) return;
        const stops_changed = if (self.previous) |previous| previous.frame.size.width != width or previous.left != geometry.left or previous.right != geometry.right else true;
        self.previous = geometry;

        // Bounds changes track the scroll synchronously, without implicit layer animations.
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        o.send(self.layer, "setFrame:", void, .{geometry.frame});
        if (!stops_changed) return;
        const solid = o.send(n.color("blackColor"), "CGColor", o.Id, .{});
        const clear = o.send(n.color("clearColor"), "CGColor", o.Id, .{});
        const colors = [_]o.Id{ if (geometry.left > 0) clear else solid, solid, solid, if (geometry.right > 0) clear else solid };
        const locations = [_]o.Id{
            number(0),
            number(geometry.left / @max(1, width)),
            number(1 - geometry.right / @max(1, width)),
            number(1),
        };
        o.send(self.layer, "setColors:", void, .{array(&colors)});
        o.send(self.layer, "setLocations:", void, .{array(&locations)});
    }
};

fn number(value: f64) o.Id {
    return o.send(o.cls("NSNumber"), "numberWithDouble:", o.Id, .{value});
}

fn array(values: []const o.Id) o.Id {
    return o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ values.ptr, values.len });
}
