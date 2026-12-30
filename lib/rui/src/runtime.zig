//! Glitch-free reactive runtime: typed signals, derived computations, owning
//! scopes, batched transactions, and the command stream native renderers consume.
//! Allocation failure panics, so nothing here returns an error.
const std = @import("std");
const protocol = @import("protocol.zig");

const NodeId = protocol.NodeId;
const SignalId = protocol.SignalId;
const ActionId = protocol.ActionId;
const Value = protocol.Value;
const Bytes = protocol.Bytes;

pub fn oom() noreturn {
    @panic("rui: out of memory");
}

const ComputationId = enum(u64) { none = 0, _ };

const SignalRecord = struct {
    value: Value,
    version: u64 = 1,
    owner: ComputationId = .none,
    subscribers: std.ArrayList(ComputationId) = .empty,
};

const Source = struct {
    signal: SignalId,
    version: u64,
};

const ComputationRecord = struct {
    output: SignalId,
    state: enum { clean, dirty, evaluating } = .dirty,
    initialized: bool = false,
    sources: std.ArrayList(Source) = .empty,
    context: *anyopaque,
    evaluate: *const fn (*anyopaque, std.mem.Allocator) Value,
};

const ActionRecord = struct {
    context: *anyopaque,
    invoke: *const fn (*anyopaque, []const u8) void,
};

/// Writable reactive value. A string or `Bytes` read stays valid until the next `set`.
pub fn Signal(comptime T: type) type {
    comptime checkValueType(T);
    return struct {
        runtime: *Runtime,
        id: SignalId,

        pub fn get(self: @This()) T {
            return unwrap(T, self.runtime.read(self.id, true));
        }

        /// Reads without subscribing the computation that is running.
        pub fn peek(self: @This()) T {
            return unwrap(T, self.runtime.read(self.id, false));
        }

        pub fn set(self: @This(), value: T) void {
            self.runtime.write(self.id, wrap(T, value));
        }
    };
}

/// Read-only reactive value derived from other signals.
pub fn Computed(comptime T: type) type {
    comptime checkValueType(T);
    return struct {
        runtime: *Runtime,
        id: SignalId,

        pub fn get(self: @This()) T {
            return unwrap(T, self.runtime.read(self.id, true));
        }
    };
}

/// One signal per field of the plain struct `T`: set the whole state at once,
/// bind single fields in a view.
pub fn Record(comptime T: type) type {
    const names = std.meta.fieldNames(T);
    return struct {
        runtime: *Runtime,
        ids: [names.len]SignalId,

        pub fn init(scope: *Scope, initial: T) @This() {
            var self: @This() = .{ .runtime = scope.runtime, .ids = undefined };
            inline for (names, 0..) |name, index| self.ids[index] = scope.signal(@FieldType(T, name), @field(initial, name)).id;
            return self;
        }

        pub fn field(self: @This(), comptime name: std.meta.FieldEnum(T)) Signal(@FieldType(T, @tagName(name))) {
            return .{ .runtime = self.runtime, .id = self.ids[@backingInt(name)] };
        }

        pub fn set(self: @This(), value: T) void {
            self.runtime.beginBatch();
            defer self.runtime.endBatch();
            inline for (names, 0..) |name, index| self.runtime.write(self.ids[index], wrap(@FieldType(T, name), @field(value, name)));
        }
    };
}

pub const Action = struct {
    id: ActionId,
};

pub const Node = struct {
    id: NodeId,
};

/// Owner of signals, computations, actions, nodes and memory. Disposing a
/// scope destroys what it owns, newest first, after its child scopes.
pub const Scope = struct {
    runtime: *Runtime,
    parent: ?*Scope = null,
    children: std.ArrayList(*Scope) = .empty,
    owned: std.ArrayList(Owned) = .empty,

    const Owned = union(enum) {
        signal: SignalId,
        computation: ComputationId,
        action: ActionId,
        node: NodeId,
        cleanup: struct {
            ptr: *anyopaque,
            call: *const fn (*anyopaque, std.mem.Allocator) void,
        },
    };

    pub fn child(self: *Scope) *Scope {
        const allocator = self.runtime.allocator;
        const sub = allocator.create(Scope) catch oom();
        sub.* = .{ .runtime = self.runtime, .parent = self };
        self.children.append(allocator, sub) catch oom();
        return sub;
    }

    /// Disposes a scope made by `child`.
    pub fn dispose(self: *Scope) void {
        const siblings = &self.parent.?.children;
        for (siblings.items, 0..) |sibling, index| {
            if (sibling != self) continue;
            _ = siblings.swapRemove(index);
            break;
        }
        self.release();
        self.runtime.allocator.destroy(self);
    }

    fn release(self: *Scope) void {
        const runtime = self.runtime;
        const allocator = runtime.allocator;
        for (self.children.items) |sub| {
            sub.release();
            allocator.destroy(sub);
        }
        self.children.deinit(allocator);
        while (self.owned.pop()) |entry| switch (entry) {
            .signal => |id| runtime.destroySignal(id),
            .computation => |id| runtime.destroyComputation(id),
            .action => |id| _ = runtime.actions.remove(id),
            .node => |id| runtime.emit(.{ .destroy_node = id }),
            .cleanup => |cleanup| cleanup.call(cleanup.ptr, allocator),
        };
        self.owned.deinit(allocator);
    }

    fn own(self: *Scope, entry: Owned) void {
        self.owned.append(self.runtime.allocator, entry) catch oom();
    }

    /// Allocates a `T` that lives exactly as long as the scope.
    pub fn create(self: *Scope, comptime T: type) *T {
        const Thunk = struct {
            fn destroy(raw: *anyopaque, allocator: std.mem.Allocator) void {
                allocator.destroy(@as(*T, @ptrCast(@alignCast(raw))));
            }
        };
        const ptr = self.runtime.allocator.create(T) catch oom();
        self.own(.{ .cleanup = .{ .ptr = ptr, .call = Thunk.destroy } });
        return ptr;
    }

    pub fn onDispose(self: *Scope, context: anytype, comptime func: fn (@TypeOf(context)) void) void {
        const Thunk = struct {
            fn call(raw: *anyopaque, _: std.mem.Allocator) void {
                func(@ptrCast(@alignCast(raw)));
            }
        };
        self.own(.{ .cleanup = .{ .ptr = context, .call = Thunk.call } });
    }

    pub fn signal(self: *Scope, comptime T: type, initial: T) Signal(T) {
        const id = self.runtime.createSignal(wrap(T, initial), .none);
        self.own(.{ .signal = id });
        return .{ .runtime = self.runtime, .id = id };
    }

    /// `compute` is `fn (context) T` or `fn (context, arena) T`, and may return
    /// `Allocator.Error!T`. A result allocated from `arena` is copied by the runtime.
    pub fn computed(self: *Scope, comptime T: type, context: anytype, comptime compute: anytype) Computed(T) {
        const Box = struct {
            context: @TypeOf(context),

            fn evaluate(raw: *anyopaque, arena: std.mem.Allocator) Value {
                const box: *@This() = @ptrCast(@alignCast(raw));
                const result = if (@typeInfo(@TypeOf(compute)).@"fn".param_types.len == 1) compute(box.context) else compute(box.context, arena);
                if (@typeInfo(@TypeOf(result)) != .error_union) return wrap(T, result);
                return wrap(T, result catch |err| switch (err) {
                    error.OutOfMemory => oom(),
                });
            }
        };
        const runtime = self.runtime;
        const box = self.create(Box);
        box.* = .{ .context = context };
        const computation: ComputationId = @fromBackingInt(runtime.nextId());
        const output = runtime.createSignal(.{ .bool = false }, computation);
        runtime.computations.put(runtime.allocator, computation, .{ .output = output, .context = box, .evaluate = Box.evaluate }) catch oom();
        self.own(.{ .signal = output });
        self.own(.{ .computation = computation });
        runtime.evaluate(computation);
        runtime.emit(.{ .create_signal = .{ .id = output, .value = runtime.signals.get(output).?.value } });
        return .{ .runtime = runtime, .id = output };
    }

    /// `callback` is `fn (context) void` or `fn (context, payload: []const u8) void`.
    pub fn action(self: *Scope, context: anytype, comptime callback: anytype) Action {
        const Box = struct {
            context: @TypeOf(context),

            fn invoke(raw: *anyopaque, payload: []const u8) void {
                const box: *@This() = @ptrCast(@alignCast(raw));
                if (@typeInfo(@TypeOf(callback)).@"fn".param_types.len == 1) callback(box.context) else callback(box.context, payload);
            }
        };
        const runtime = self.runtime;
        const box = self.create(Box);
        box.* = .{ .context = context };
        const id: ActionId = @fromBackingInt(runtime.nextId());
        runtime.actions.put(runtime.allocator, id, .{ .context = box, .invoke = Box.invoke }) catch oom();
        self.own(.{ .action = id });
        return .{ .id = id };
    }

    pub fn node(self: *Scope, kind: protocol.NodeKind) Node {
        const id: NodeId = @fromBackingInt(self.runtime.nextId());
        self.runtime.emit(.{ .create_node = .{ .id = id, .kind = kind } });
        self.own(.{ .node = id });
        return .{ .id = id };
    }
};

pub const Runtime = struct {
    allocator: std.mem.Allocator,
    encoder: protocol.Encoder,
    root_scope: Scope,
    /// Signals, computations, actions and nodes draw their ids from one counter.
    next_id: u64 = 1,
    signals: std.AutoHashMapUnmanaged(SignalId, SignalRecord) = .empty,
    computations: std.AutoHashMapUnmanaged(ComputationId, ComputationRecord) = .empty,
    actions: std.AutoHashMapUnmanaged(ActionId, ActionRecord) = .empty,
    tracking: std.ArrayList(ComputationId) = .empty,
    dirty: std.ArrayList(ComputationId) = .empty,
    batch_depth: u32 = 0,
    dispatch_depth: u32 = 0,
    destroy_pending: bool = false,
    on_commit: ?Commit = null,

    /// Called after a transaction leaves commands for the renderer to take.
    const Commit = struct {
        context: ?*anyopaque,
        call: *const fn (?*anyopaque) callconv(.c) void,
    };

    pub fn create(allocator: std.mem.Allocator) *Runtime {
        const self = allocator.create(Runtime) catch oom();
        self.* = .{
            .allocator = allocator,
            .encoder = .{ .allocator = allocator },
            .root_scope = .{ .runtime = self },
        };
        return self;
    }

    /// Safe to call from an action: teardown then waits for the dispatch to return.
    pub fn destroy(self: *Runtime) void {
        if (self.dispatch_depth > 0) {
            self.destroy_pending = true;
            return;
        }
        const allocator = self.allocator;
        self.on_commit = null;
        self.root_scope.release();
        self.signals.deinit(allocator);
        self.computations.deinit(allocator);
        self.actions.deinit(allocator);
        self.tracking.deinit(allocator);
        self.dirty.deinit(allocator);
        self.encoder.deinit();
        allocator.destroy(self);
    }

    pub fn rootScope(self: *Runtime) *Scope {
        return &self.root_scope;
    }

    pub fn setRoot(self: *Runtime, node: Node) void {
        self.emit(.{ .set_root = node.id });
    }

    /// Scrolls the nearest `Scroll` around `node` until the node is on screen.
    pub fn reveal(self: *Runtime, node: Node) void {
        self.emit(.{ .reveal = node.id });
    }

    /// Commands the renderer has not applied yet; readable until the next write.
    pub fn takeUpdates(self: *Runtime) []const u8 {
        return self.encoder.take();
    }

    pub fn beginBatch(self: *Runtime) void {
        self.batch_depth += 1;
    }

    pub fn endBatch(self: *Runtime) void {
        if (self.batch_depth == 1) {
            var index: usize = 0;
            while (index < self.dirty.items.len) : (index += 1) self.evaluate(self.dirty.items[index]);
            self.dirty.clearRetainingCapacity();
        }
        self.batch_depth -= 1;
        self.commit();
    }

    pub fn emit(self: *Runtime, command: protocol.Command) void {
        self.encoder.write(command);
        self.commit();
    }

    fn commit(self: *Runtime) void {
        if (self.batch_depth != 0 or self.encoder.pending().len == 0) return;
        if (self.on_commit) |on_commit| on_commit.call(on_commit.context);
    }

    pub fn dispatch(self: *Runtime, id: ActionId, payload: []const u8) void {
        if (self.destroy_pending) return;
        const record = self.actions.get(id) orelse return;
        self.dispatch_depth += 1;
        self.beginBatch();
        record.invoke(record.context, payload);
        self.dispatch_depth -= 1;
        if (!self.destroy_pending) return self.endBatch();
        if (self.dispatch_depth == 0) self.destroy();
    }

    /// A write from the renderer: ignored for computed signals and wrong value types.
    pub fn setExternal(self: *Runtime, id: SignalId, value: Value) void {
        const record = self.signals.get(id) orelse return;
        if (record.owner != .none or std.meta.activeTag(record.value) != std.meta.activeTag(value)) return;
        self.write(id, value);
    }

    fn nextId(self: *Runtime) u64 {
        defer self.next_id += 1;
        return self.next_id;
    }

    fn createSignal(self: *Runtime, initial: Value, owner: ComputationId) SignalId {
        const id: SignalId = @fromBackingInt(self.nextId());
        const value = clone(self.allocator, initial);
        self.signals.put(self.allocator, id, .{ .value = value, .owner = owner }) catch oom();
        if (owner == .none) self.emit(.{ .create_signal = .{ .id = id, .value = value } });
        return id;
    }

    fn read(self: *Runtime, id: SignalId, track: bool) Value {
        const owner = (self.signals.get(id) orelse @panic("rui: read of a destroyed signal")).owner;
        if (owner != .none) self.evaluate(owner);
        const record = self.signals.getPtr(id).?;
        if (track and self.tracking.items.len > 0) {
            const reader = self.tracking.items[self.tracking.items.len - 1];
            if (self.computations.getPtr(reader)) |computation| subscribe: {
                for (computation.sources.items) |source| {
                    if (source.signal == id) break :subscribe;
                }
                computation.sources.append(self.allocator, .{ .signal = id, .version = record.version }) catch oom();
                record.subscribers.append(self.allocator, reader) catch oom();
            }
        }
        return record.value;
    }

    fn write(self: *Runtime, id: SignalId, value: Value) void {
        const record = self.signals.getPtr(id) orelse return;
        if (record.value.eql(value)) return;
        const owned = clone(self.allocator, value);
        free(self.allocator, record.value);
        record.value = owned;
        record.version += 1;
        self.beginBatch();
        self.emit(.{ .set_signal = .{ .id = id, .value = owned } });
        self.markDirty(id);
        self.endBatch();
    }

    fn markDirty(self: *Runtime, id: SignalId) void {
        const record = self.signals.get(id) orelse return;
        for (record.subscribers.items) |subscriber| {
            const computation = self.computations.getPtr(subscriber) orelse continue;
            if (computation.state == .dirty) continue;
            computation.state = .dirty;
            self.dirty.append(self.allocator, subscriber) catch oom();
            self.markDirty(computation.output);
        }
    }

    fn evaluate(self: *Runtime, id: ComputationId) void {
        const before = self.computations.getPtr(id) orelse return;
        switch (before.state) {
            .clean => return,
            .evaluating => @panic("rui: cycle in computed signals"),
            .dirty => {},
        }
        if (before.initialized and !self.sourcesChanged(id)) {
            self.computations.getPtr(id).?.state = .clean;
            return;
        }
        // Dropping the old subscriptions keeps a conditional computation off the branch it left.
        self.unsubscribe(id);
        const running = self.computations.getPtr(id).?;
        running.state = .evaluating;
        const context = running.context;
        const run = running.evaluate;

        self.tracking.append(self.allocator, id) catch oom();
        var arena = std.heap.ArenaAllocator.init(self.allocator);
        defer arena.deinit();
        const result = run(context, arena.allocator());
        _ = self.tracking.pop();

        const after = self.computations.getPtr(id) orelse return;
        const first = !after.initialized;
        after.initialized = true;
        after.state = .clean;
        const output = self.signals.getPtr(after.output) orelse return;
        if (!first and output.value.eql(result)) return;
        const owned = clone(self.allocator, result);
        free(self.allocator, output.value);
        output.value = owned;
        if (first) return;
        output.version += 1;
        self.emit(.{ .set_signal = .{ .id = after.output, .value = owned } });
    }

    fn sourcesChanged(self: *Runtime, id: ComputationId) bool {
        var index: usize = 0;
        while (self.computations.getPtr(id)) |computation| : (index += 1) {
            if (index == computation.sources.items.len) return false;
            const source = computation.sources.items[index];
            const owner = (self.signals.get(source.signal) orelse return true).owner;
            if (owner != .none) self.evaluate(owner);
            if ((self.signals.get(source.signal) orelse return true).version != source.version) return true;
        }
        return true;
    }

    fn unsubscribe(self: *Runtime, id: ComputationId) void {
        const computation = self.computations.getPtr(id) orelse return;
        for (computation.sources.items) |source| {
            const record = self.signals.getPtr(source.signal) orelse continue;
            for (record.subscribers.items, 0..) |subscriber, index| {
                if (subscriber != id) continue;
                _ = record.subscribers.swapRemove(index);
                break;
            }
        }
        computation.sources.clearRetainingCapacity();
    }

    fn destroySignal(self: *Runtime, id: SignalId) void {
        var entry = self.signals.fetchRemove(id) orelse return;
        free(self.allocator, entry.value.value);
        entry.value.subscribers.deinit(self.allocator);
        self.emit(.{ .destroy_signal = id });
    }

    fn destroyComputation(self: *Runtime, id: ComputationId) void {
        self.unsubscribe(id);
        var entry = self.computations.fetchRemove(id) orelse return;
        entry.value.sources.deinit(self.allocator);
    }
};

fn checkValueType(comptime T: type) void {
    if (T == bool or T == i64 or T == f64 or T == []const u8 or T == Bytes or T == protocol.Color) return;
    if (@typeInfo(T) == .@"enum" and @typeInfo(T).@"enum".tag_type == i64) return;
    @compileError("a signal holds bool, i64, f64, []const u8, Bytes, Color or an enum(i64); got " ++ @typeName(T));
}

pub fn wrap(comptime T: type, value: T) Value {
    return switch (T) {
        bool => .{ .bool = value },
        i64 => .{ .i64 = value },
        f64 => .{ .f64 = value },
        []const u8 => .{ .string = value },
        Bytes => .{ .bytes = value.data },
        protocol.Color => .{ .color = value },
        else => .{ .i64 = @backingInt(value) },
    };
}

fn unwrap(comptime T: type, value: Value) T {
    return switch (T) {
        bool => value.bool,
        i64 => value.i64,
        f64 => value.f64,
        []const u8 => value.string,
        Bytes => .{ .data = value.bytes },
        protocol.Color => value.color,
        else => @fromBackingInt(value.i64),
    };
}

fn clone(allocator: std.mem.Allocator, value: Value) Value {
    return switch (value) {
        .string => |text| .{ .string = allocator.dupe(u8, text) catch oom() },
        .bytes => |data| .{ .bytes = allocator.dupe(u8, data) catch oom() },
        else => value,
    };
}

fn free(allocator: std.mem.Allocator, value: Value) void {
    switch (value) {
        .string, .bytes => |data| allocator.free(data),
        else => {},
    }
}
