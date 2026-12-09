//! Horizontal tabs share the width; vertical tabs use fixed-height scrollable rows.
const std = @import("std");

pub const inset: f64 = 2;
pub const max_width: f64 = 234;
pub const button_width: f64 = 28;
pub const sidebar_width: f64 = 242;
pub const row_height: f64 = 30;

pub const Layout = struct {
    count: usize,
    width: f64,
    /// Zero between horizontal tabs: only the selected tab draws a capsule, so
    /// the others need no gutter to tell them apart.
    gap: f64,
    vertical: bool = false,

    pub fn initVertical(available: f64, count: usize) Layout {
        return .{ .count = count, .width = @min(max_width, @max(0, available - inset * 2)), .gap = 5, .vertical = true };
    }

    pub fn start(self: Layout) f64 {
        return if (self.vertical) 5 else inset;
    }

    pub fn length(self: Layout) f64 {
        return if (self.vertical) row_height else self.width;
    }

    pub fn documentHeight(self: Layout, viewport: f64) f64 {
        return if (self.vertical) @max(viewport, self.buttonX() + row_height + 5) else viewport;
    }

    pub fn init(available: f64, count: usize) Layout {
        const space = @max(0, available - inset * 2 - button_width - 5);
        const n: f64 = @floatFromInt(@max(1, count));
        // Even very crowded strips fit: no arbitrary minimum tab width may force
        // a tab outside the viewport.
        return .{ .count = count, .width = @min(max_width, space / n), .gap = 0 };
    }

    /// Position along the strip's primary axis (y for vertical tabs).
    pub fn x(self: Layout, index: usize) f64 {
        return self.start() + @as(f64, @floatFromInt(index)) * (self.length() + self.gap);
    }

    pub fn buttonX(self: Layout) f64 {
        return if (self.count == 0) self.start() else self.x(self.count - 1) + self.length() + 5;
    }

    /// External drops divide each cell at its midpoint.
    pub fn insertionSlot(self: Layout, pointer: f64) usize {
        if (self.count == 0 or !std.math.isFinite(pointer) or pointer < self.start() + self.length() / 2) return 0;
        const slot = @floor((pointer - self.start() - self.length() / 2) / @max(0.001, self.length() + self.gap)) + 1;
        return @intFromFloat(@min(slot, @as(f64, @floatFromInt(self.count))));
    }

    /// Swap at neighboring bounds; hold the last order inside the gutters
    /// between vertical rows.
    pub fn reorderSlot(self: Layout, pointer: f64, source: usize, current: usize) usize {
        if (self.count == 0) return 0;
        const destination = if (!std.math.isFinite(pointer)) current else if (pointer <= self.start()) 0 else if (pointer >= self.x(self.count - 1) + self.length()) self.count - 1 else destination: {
            const target: usize = @intFromFloat(@floor((pointer - self.start()) / @max(0.001, self.length() + self.gap)));
            if (pointer > self.x(target) + self.length()) break :destination current;
            break :destination target;
        };
        return destination + @intFromBool(destination > source);
    }
};

test "vertical tabs retain readable rows with scrollable overflow and axis aware drops" {
    for ([_]f64{ 180, sidebar_width }) |available| {
        for ([_]usize{ 0, 1, 24, 1000 }) |count| {
            const layout = Layout.initVertical(available, count);
            try std.testing.expect(layout.width <= available - inset * 2);
            try std.testing.expect(layout.documentHeight(400) >= 400);
            try std.testing.expect(layout.buttonX() + row_height <= layout.documentHeight(400));
            for (0..count) |i| {
                try std.testing.expectEqual(@as(f64, 5) + @as(f64, @floatFromInt(i)) * 35, layout.x(i));
                const middle = layout.x(i) + row_height / 2;
                try std.testing.expectEqual(i, layout.insertionSlot(middle - 0.01));
                try std.testing.expectEqual(i + 1, layout.insertionSlot(middle + 0.01));
            }
        }
    }
    const layout = Layout.initVertical(sidebar_width, 8);
    try std.testing.expectEqual(@as(usize, 0), layout.reorderSlot(layout.x(1) - 0.1, 0, 0));
    try std.testing.expectEqual(@as(usize, 2), layout.reorderSlot(layout.x(1), 0, 0));
    try std.testing.expectEqual(@as(usize, 2), layout.reorderSlot(layout.x(0) + row_height + 0.1, 0, 1));
    try std.testing.expectEqual(@as(usize, 8), layout.reorderSlot(10000, 0, 0));
    try std.testing.expectEqual(@as(usize, 0), layout.insertionSlot(std.math.nan(f64)));
}

pub fn reorderedIndex(index: usize, source: usize, slot: usize) usize {
    const destination = if (slot > source) slot - 1 else slot;
    if (index == source) return destination;
    if (source < index and index <= destination) return index - 1;
    if (destination <= index and index < source) return index + 1;
    return index;
}

test "equal tab widths fit every tab and New Tab across window sizes and counts" {
    for ([_]f64{ 180, 586, 1086, 1900 }) |available| {
        for ([_]usize{ 0, 1, 2, 4, 8, 12, 24, 100, 1000 }) |count| {
            const layout = Layout.init(available, count);
            try std.testing.expect(layout.width >= 0 and layout.width <= max_width);
            try std.testing.expect(layout.buttonX() + button_width <= available - inset + 0.000001);
            for (0..count) |i| {
                try std.testing.expect(layout.x(i) >= inset);
                try std.testing.expect(layout.x(i) + layout.width < layout.buttonX());
                const middle = layout.x(i) + layout.width / 2;
                try std.testing.expectEqual(i, layout.insertionSlot(middle - 0.00001));
                try std.testing.expectEqual(i + 1, layout.insertionSlot(middle + 0.00001));
            }
        }
    }
    try std.testing.expectEqual(max_width, Layout.init(1086, 2).width);
    try std.testing.expect(Layout.init(586, 12).width < Layout.init(1086, 12).width);
}

test "compressed tab reorder bounds preserve stable preview slots" {
    for ([_]f64{ 586, 1086, 1900 }) |available| {
        const layout = Layout.init(available, 8);
        // Adjacent tabs hand over where the next one begins, whatever the current order.
        for ([_]usize{ 0, 1 }) |current| {
            try std.testing.expectEqual(@as(usize, 0), layout.reorderSlot(layout.x(1) - 0.1, 0, current));
            try std.testing.expectEqual(@as(usize, 2), layout.reorderSlot(layout.x(1) + 0.1, 0, current));
        }
        try std.testing.expectEqual(@as(usize, 8), layout.reorderSlot(10000, 0, 0));
        try std.testing.expectEqual(@as(usize, 0), layout.reorderSlot(-100, 7, 7));
    }
    for ([_]usize{ 1, 2 }) |slot| for (0..5) |i| try std.testing.expectEqual(i, reorderedIndex(i, 1, slot));
    const right = [_]usize{ 0, 3, 1, 2, 4 };
    const left = [_]usize{ 1, 2, 3, 0, 4 };
    for (0..5) |i| {
        try std.testing.expectEqual(right[i], reorderedIndex(i, 1, 4));
        try std.testing.expectEqual(left[i], reorderedIndex(i, 3, 0));
    }
}
