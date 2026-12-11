//! Trails: in vertical tabs, a tab opened from another sits indented under it,
//! and a tab with such children can fold them away.
//!
//! The tree follows the tab order, not only the stored sources: a tab sits under
//! its source only while it comes right after the source's trail. Anywhere else
//! it is drawn at the top level, so the indentation never claims a parent that
//! is not directly above.
const std = @import("std");

/// How far each level of a trail is indented.
pub const indent: f64 = 16;
/// Deeper levels line up with this one, so a row keeps room for its title.
pub const max_indented_depth: usize = 6;

pub fn indentation(depth: usize) f64 {
    return @as(f64, @floatFromInt(@min(depth, max_indented_depth))) * indent;
}

pub const Input = struct {
    id: []const u8,
    /// The tab this one was opened from, when there is one.
    source: ?[]const u8 = null,
    collapsed: bool = false,
};

pub const Node = struct {
    depth: usize = 0,
    parent: ?usize = null,
    /// Some tab sits under this one, shown or folded away.
    children: bool = false,
    /// A trail above this tab is folded.
    hidden: bool = false,
};

/// Without a build every tab is a visible top-level row.
pub const Trails = struct {
    nodes: std.ArrayList(Node) = .empty,

    pub fn deinit(self: *Trails, allocator: std.mem.Allocator) void {
        self.nodes.deinit(allocator);
    }

    pub fn clear(self: *Trails) void {
        self.nodes.clearRetainingCapacity();
    }

    pub fn build(self: *Trails, allocator: std.mem.Allocator, inputs: []const Input) !void {
        self.clear();
        try self.nodes.resize(allocator, inputs.len);
        // The open trails above the current tab, outermost first.
        var stack: std.ArrayList(usize) = .empty;
        defer stack.deinit(allocator);
        try stack.ensureTotalCapacity(allocator, inputs.len);
        for (inputs, 0..) |input, i| {
            var parent: ?usize = null;
            if (input.source) |source| {
                while (stack.items.len > 0) : (_ = stack.pop()) {
                    const above = stack.items[stack.items.len - 1];
                    if (std.mem.eql(u8, inputs[above].id, source)) {
                        parent = above;
                        break;
                    }
                }
            } else stack.clearRetainingCapacity();
            self.nodes.items[i] = if (parent) |p| .{
                .depth = self.nodes.items[p].depth + 1,
                .parent = p,
                .hidden = self.nodes.items[p].hidden or inputs[p].collapsed,
            } else .{};
            if (parent) |p| self.nodes.items[p].children = true;
            stack.appendAssumeCapacity(i);
        }
    }

    pub fn node(self: Trails, index: usize) Node {
        return if (index < self.nodes.items.len) self.nodes.items[index] else .{};
    }

    /// Whether ancestor's trail holds the tab at index.
    pub fn holds(self: Trails, ancestor: usize, index: usize) bool {
        var current = self.node(index).parent;
        while (current) |p| : (current = self.node(p).parent) if (p == ancestor) return true;
        return false;
    }

    /// The tab indices of the rows on screen, in order. The caller frees it.
    pub fn rows(self: Trails, allocator: std.mem.Allocator, count: usize) ![]usize {
        var result: std.ArrayList(usize) = .empty;
        errdefer result.deinit(allocator);
        try result.ensureTotalCapacity(allocator, count);
        for (0..count) |i| if (!self.node(i).hidden) result.appendAssumeCapacity(i);
        return result.toOwnedSlice(allocator);
    }

    /// The trail a tab dropped at a row boundary joins: that of the row below
    /// the boundary, as its sibling. Below the last row it is the top level.
    /// The dragged tab's own children move up to its place when it leaves, so
    /// landing among them keeps the dragged tab's parent.
    pub fn dropParent(self: Trails, rows_: []const usize, slot: usize, dragged: ?usize) ?usize {
        if (slot >= rows_.len) return null;
        const parent = self.node(rows_[slot]).parent orelse return null;
        return if (parent == dragged) self.node(parent).parent else parent;
    }
};

fn expectNodes(trails: Trails, expected: []const Node) !void {
    try std.testing.expectEqual(expected.len, trails.nodes.items.len);
    for (expected, trails.nodes.items) |want, got| try std.testing.expectEqual(want, got);
}

test "trails nest each tab under the source right above it and fold hidden trails" {
    const allocator = std.testing.allocator;
    var trails: Trails = .{};
    defer trails.deinit(allocator);
    try trails.build(allocator, &.{
        .{ .id = "a" },
        .{ .id = "b", .source = "a", .collapsed = true },
        .{ .id = "c", .source = "b" },
        .{ .id = "d", .source = "c" },
        .{ .id = "e", .source = "a" },
        .{ .id = "f" },
        // Its source is above, but another trail came in between.
        .{ .id = "g", .source = "a" },
        .{ .id = "h", .source = "missing" },
    });
    try expectNodes(trails, &.{
        .{ .children = true },
        .{ .depth = 1, .parent = 0, .children = true },
        .{ .depth = 2, .parent = 1, .children = true, .hidden = true },
        .{ .depth = 3, .parent = 2, .hidden = true },
        .{ .depth = 1, .parent = 0 },
        .{},
        .{},
        .{},
    });
    try std.testing.expect(trails.holds(0, 3) and trails.holds(1, 3) and !trails.holds(4, 3) and !trails.holds(3, 3));
    const rows = try trails.rows(allocator, 8);
    defer allocator.free(rows);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1, 4, 5, 6, 7 }, rows);
    // Unbuilt trails leave every tab a visible top-level row.
    trails.clear();
    try std.testing.expectEqual(Node{}, trails.node(3));
    const all = try trails.rows(allocator, 3);
    defer allocator.free(all);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1, 2 }, all);
}

test "a dropped tab joins the trail of the row below it" {
    const allocator = std.testing.allocator;
    var trails: Trails = .{};
    defer trails.deinit(allocator);
    try trails.build(allocator, &.{
        .{ .id = "a" },
        .{ .id = "b", .source = "a" },
        .{ .id = "c", .source = "b" },
        .{ .id = "d", .source = "a" },
        .{ .id = "e" },
    });
    const rows = try trails.rows(allocator, 5);
    defer allocator.free(rows);
    try std.testing.expectEqual(@as(?usize, null), trails.dropParent(rows, 0, null));
    try std.testing.expectEqual(@as(?usize, 0), trails.dropParent(rows, 1, null));
    try std.testing.expectEqual(@as(?usize, 1), trails.dropParent(rows, 2, null));
    try std.testing.expectEqual(@as(?usize, 0), trails.dropParent(rows, 3, null));
    try std.testing.expectEqual(@as(?usize, null), trails.dropParent(rows, 4, null));
    try std.testing.expectEqual(@as(?usize, null), trails.dropParent(rows, 5, null));
    // Landing among its own children, b keeps a as its parent.
    try std.testing.expectEqual(@as(?usize, 0), trails.dropParent(rows, 2, 1));
}

test "indentation stops growing past the deepest indented level" {
    try std.testing.expectEqual(@as(f64, 0), indentation(0));
    try std.testing.expectEqual(indent * 2, indentation(2));
    try std.testing.expectEqual(indentation(max_indented_depth), indentation(max_indented_depth + 5));
}
