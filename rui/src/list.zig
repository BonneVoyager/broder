//! Keyed reactive collection with stable per-item scopes and incremental ForEach updates.
const std = @import("std");
const rt = @import("runtime.zig");

pub fn List(comptime Item: type) type {
    return struct {
        pub const Entry = struct {
            key: u64,
            value: Item,
        };

        const RenderedItem = struct {
            key: u64,
            scope: *rt.Scope,
            node: rt.NodeId,
        };

        const Observer = struct {
            list: ?*Self,
            parent_scope: *rt.Scope,
            container: rt.NodeId,
            rendered: std.ArrayList(RenderedItem) = .empty,
            context: *anyopaque,
            render_fn: *const fn (*anyopaque, *rt.Scope, u64, *Item) std.mem.Allocator.Error!rt.Node,
            destroy_ctx: ?*const fn (*anyopaque, std.mem.Allocator) void = null,

            fn renderAt(self: *Observer, index: usize, entry: *Entry) std.mem.Allocator.Error!void {
                const item_scope = try self.parent_scope.child();
                errdefer {
                    item_scope.dispose();
                    self.parent_scope.runtime.allocator.destroy(item_scope);
                }
                const item_node = try self.render_fn(self.context, item_scope, entry.key, &entry.value);
                try self.rendered.insert(self.parent_scope.runtime.allocator, index, .{
                    .key = entry.key,
                    .scope = item_scope,
                    .node = item_node.id,
                });
                try self.parent_scope.runtime.insertChild(self.container, item_node.id, @intCast(index));
            }

            fn removeAt(self: *Observer, index: usize) void {
                const removed = self.rendered.orderedRemove(index);
                self.parent_scope.runtime.removeChild(self.container, removed.node) catch {};
                removed.scope.dispose();
                self.parent_scope.runtime.allocator.destroy(removed.scope);
            }

            fn clearAll(self: *Observer) void {
                while (self.rendered.items.len > 0) {
                    self.removeAt(self.rendered.items.len - 1);
                }
            }

            fn disposeFromScope(raw: *anyopaque, alloc: std.mem.Allocator) void {
                const self: *Observer = @ptrCast(@alignCast(raw));
                if (self.list) |list| {
                    for (list.observers.items, 0..) |obs, idx| {
                        if (obs == self) {
                            _ = list.observers.swapRemove(idx);
                            break;
                        }
                    }
                }
                // Child scopes are disposed by parent_scope.dispose(); only free our tracking list.
                self.rendered.deinit(alloc);
                if (self.destroy_ctx) |d| d(self.context, alloc);
                alloc.destroy(self);
            }
        };

        const Self = @This();

        runtime: *rt.Runtime,
        entries: std.ArrayList(Entry) = .empty,
        observers: std.ArrayList(*Observer) = .empty,
        count_signal: rt.Signal(i64),
        version_signal: rt.Signal(i64),
        next_key: u64 = 1,

        pub fn init(scope: *rt.Scope) std.mem.Allocator.Error!Self {
            return .{
                .runtime = scope.runtime,
                .count_signal = try scope.signal(i64, 0),
                .version_signal = try scope.signal(i64, 0),
            };
        }

        pub fn deinit(self: *Self) void {
            for (self.observers.items) |obs| obs.list = null;
            self.entries.deinit(self.runtime.allocator);
            self.observers.deinit(self.runtime.allocator);
        }

        pub fn len(self: *const Self) usize {
            _ = self.count_signal.get();
            return self.entries.items.len;
        }

        pub fn count(self: *const Self) i64 {
            return self.count_signal.get();
        }

        pub fn countSignal(self: *const Self) rt.Signal(i64) {
            return self.count_signal;
        }

        pub fn items(self: *const Self) []const Entry {
            _ = self.version_signal.get();
            return self.entries.items;
        }

        pub fn itemsMut(self: *Self) []Entry {
            return self.entries.items;
        }

        pub fn findByKey(self: *Self, key: u64) ?*Item {
            for (self.entries.items) |*entry| {
                if (entry.key == key) return &entry.value;
            }
            return null;
        }

        pub fn append(self: *Self, item: Item) std.mem.Allocator.Error!u64 {
            return self.insert(self.entries.items.len, item);
        }

        pub fn insert(self: *Self, index: usize, item: Item) std.mem.Allocator.Error!u64 {
            const key = self.next_key;
            self.next_key += 1;
            try self.entries.insert(self.runtime.allocator, index, .{ .key = key, .value = item });

            self.runtime.beginBatch();
            errdefer self.runtime.endBatch() catch {};

            const entry_ptr = &self.entries.items[index];
            for (self.observers.items) |obs| {
                try obs.renderAt(index, entry_ptr);
            }
            try self.bumpSignals();
            try self.runtime.endBatch();
            return key;
        }

        pub fn removeAt(self: *Self, index: usize) ?Item {
            if (index >= self.entries.items.len) return null;
            const removed = self.entries.orderedRemove(index);

            self.runtime.beginBatch();
            for (self.observers.items) |obs| {
                obs.removeAt(index);
            }
            self.bumpSignals() catch {};
            self.runtime.endBatch() catch {};
            return removed.value;
        }

        pub fn removeByKey(self: *Self, key: u64) ?Item {
            for (self.entries.items, 0..) |entry, idx| {
                if (entry.key == key) return self.removeAt(idx);
            }
            return null;
        }

        pub fn clear(self: *Self) void {
            if (self.entries.items.len == 0) return;
            self.runtime.beginBatch();
            for (self.observers.items) |obs| {
                obs.clearAll();
            }
            self.entries.clearRetainingCapacity();
            self.bumpSignals() catch {};
            self.runtime.endBatch() catch {};
        }

        pub fn attachForEach(
            self: *Self,
            scope: *rt.Scope,
            context: anytype,
            comptime render_fn: anytype,
        ) std.mem.Allocator.Error!rt.Node {
            const Ctx = @TypeOf(context);
            const Box = struct {
                ctx: Ctx,

                fn render(raw: *anyopaque, item_scope: *rt.Scope, key: u64, item: *Item) std.mem.Allocator.Error!rt.Node {
                    const box: *@This() = @ptrCast(@alignCast(raw));
                    return render_fn(box.ctx, item_scope, key, item);
                }

                fn destroy(raw: *anyopaque, alloc: std.mem.Allocator) void {
                    alloc.destroy(@as(*@This(), @ptrCast(@alignCast(raw))));
                }
            };

            const container = try scope.createNode(.for_each);
            const box = try self.runtime.allocator.create(Box);
            box.* = .{ .ctx = context };
            errdefer self.runtime.allocator.destroy(box);

            const obs = try self.runtime.allocator.create(Observer);
            obs.* = .{
                .list = self,
                .parent_scope = scope,
                .container = container.id,
                .context = box,
                .render_fn = Box.render,
                .destroy_ctx = Box.destroy,
            };
            errdefer self.runtime.allocator.destroy(obs);

            try self.observers.append(self.runtime.allocator, obs);
            try scope.onDispose(obs, Observer.disposeFromScope);

            for (self.entries.items, 0..) |*entry, idx| {
                try obs.renderAt(idx, entry);
            }
            return container;
        }

        fn bumpSignals(self: *Self) std.mem.Allocator.Error!void {
            try self.count_signal.set(@intCast(self.entries.items.len));
            try self.version_signal.set(self.version_signal.peek() + 1);
        }
    };
}
