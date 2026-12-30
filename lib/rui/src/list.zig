//! Keyed reactive collection. Every row is a `Record` in its own scope, so a
//! row's signals, actions and nodes appear on insert and are destroyed on removal.
const std = @import("std");
const protocol = @import("protocol.zig");
const rt = @import("runtime.zig");

pub fn List(comptime T: type) type {
    return struct {
        state: *State,

        const Self = @This();

        const Row = struct {
            key: u64,
            scope: *rt.Scope,
            record: rt.Record(T),
            node: protocol.NodeId = .none,
        };

        const View = struct {
            container: protocol.NodeId,
            context: *anyopaque,
            render: *const fn (*anyopaque, *rt.Scope, u64, rt.Record(T)) rt.Node,
        };

        const State = struct {
            scope: *rt.Scope,
            rows: std.ArrayList(Row) = .empty,
            count: rt.Signal(i64),
            next_key: u64 = 1,
            view: ?View = null,

            fn deinit(self: *State) void {
                self.rows.deinit(self.scope.runtime.allocator);
            }

            fn mount(self: *State, row: *Row, index: usize) void {
                const view = self.view orelse return;
                row.node = view.render(view.context, row.scope, row.key, row.record).id;
                self.scope.runtime.emit(.{ .insert_child = .{ .parent = view.container, .child = row.node, .index = @intCast(index) } });
            }
        };

        /// The list lives as long as `scope`.
        pub fn init(scope: *rt.Scope) Self {
            const state = scope.create(State);
            state.* = .{ .scope = scope, .count = scope.signal(i64, 0) };
            scope.onDispose(state, State.deinit);
            return .{ .state = state };
        }

        /// A computation that reads the count re-runs when rows are added or removed.
        pub fn count(self: Self) usize {
            return @intCast(self.state.count.get());
        }

        pub fn at(self: Self, index: usize) rt.Record(T) {
            return self.state.rows.items[index].record;
        }

        pub fn append(self: Self, value: T) u64 {
            return self.insert(self.state.rows.items.len, value);
        }

        /// Returns the new row's key, which stays the same wherever the row moves.
        pub fn insert(self: Self, index: usize, value: T) u64 {
            const state = self.state;
            const runtime = state.scope.runtime;
            runtime.beginBatch();
            defer runtime.endBatch();
            const scope = state.scope.child();
            var row: Row = .{ .key = state.next_key, .scope = scope, .record = .init(scope, value) };
            state.next_key += 1;
            state.mount(&row, index);
            state.rows.insert(runtime.allocator, index, row) catch rt.oom();
            state.count.set(@intCast(state.rows.items.len));
            return row.key;
        }

        pub fn remove(self: Self, key: u64) void {
            for (self.state.rows.items, 0..) |row, index| {
                if (row.key == key) return self.removeAt(index);
            }
        }

        pub fn removeAt(self: Self, index: usize) void {
            const state = self.state;
            const runtime = state.scope.runtime;
            runtime.beginBatch();
            defer runtime.endBatch();
            const row = state.rows.orderedRemove(index);
            if (state.view) |view| runtime.emit(.{ .remove_child = .{ .parent = view.container, .child = row.node } });
            row.scope.dispose();
            state.count.set(@intCast(state.rows.items.len));
        }

        /// Makes the list equal to `items`, in order. A row whose `key` field
        /// matches an item keeps its identity and only has its changed fields set.
        pub fn reconcile(self: Self, items: []const T, comptime key: std.meta.FieldEnum(T)) void {
            const state = self.state;
            const runtime = state.scope.runtime;
            const Key = @FieldType(T, @tagName(key));
            runtime.beginBatch();
            defer runtime.endBatch();
            for (items, 0..) |item, index| {
                const wanted = rt.wrap(Key, @field(item, @tagName(key)));
                const from = for (state.rows.items[index..], index..) |row, candidate| {
                    if (rt.wrap(Key, row.record.field(key).peek()).eql(wanted)) break candidate;
                } else {
                    _ = self.insert(index, item);
                    continue;
                };
                if (from != index) {
                    const row = state.rows.orderedRemove(from);
                    state.rows.insertAssumeCapacity(index, row);
                    if (state.view) |view| {
                        runtime.emit(.{ .remove_child = .{ .parent = view.container, .child = row.node } });
                        runtime.emit(.{ .insert_child = .{ .parent = view.container, .child = row.node, .index = @intCast(index) } });
                    }
                }
                state.rows.items[index].record.set(item);
            }
            while (state.rows.items.len > items.len) self.removeAt(state.rows.items.len - 1);
        }

        /// Backs `ForEach`: renders every row, now and as rows arrive, under one
        /// `for_each` node. `render` is `fn (context, row_scope, key, record) Node`.
        pub fn attach(self: Self, scope: *rt.Scope, context: anytype, comptime render: anytype) rt.Node {
            const Box = struct {
                context: @TypeOf(context),

                fn call(raw: *anyopaque, row_scope: *rt.Scope, key: u64, record: rt.Record(T)) rt.Node {
                    const box: *@This() = @ptrCast(@alignCast(raw));
                    return render(box.context, row_scope, key, record);
                }
            };
            const state = self.state;
            std.debug.assert(state.view == null);
            const box = scope.create(Box);
            box.* = .{ .context = context };
            const container = scope.node(.for_each);
            state.view = .{ .container = container.id, .context = box, .render = Box.call };
            for (state.rows.items, 0..) |*row, index| state.mount(row, index);
            return container;
        }
    };
}
