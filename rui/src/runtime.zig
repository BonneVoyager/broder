//! Glitch-free reactive runtime with typed signals, derived computations, scopes,
//! batched transactions, and a binary command stream for native renderers.
const std = @import("std");
const protocol = @import("protocol.zig");

pub const NodeId = protocol.NodeId;
pub const SignalId = protocol.SignalId;
pub const ActionId = protocol.ActionId;
pub const NodeKind = protocol.NodeKind;
pub const Prop = protocol.Prop;
pub const Event = protocol.Event;
pub const Value = protocol.Value;
pub const ValueType = protocol.ValueType;

pub const Bytes = struct {
    data: []const u8 = &.{},
};

const ComputationId = enum(u64) {
    none = 0,
    _,
};

const CompState = enum {
    clean,
    dirty,
    evaluating,
};

const SignalRecord = struct {
    value: Value,
    version: u64 = 1,
    owner_comp: ComputationId = .none,
    subscribers: std.ArrayList(ComputationId) = .empty,
    alive: bool = true,
};

const SourceDep = struct {
    signal: SignalId,
    version: u64,
};

const ComputationRecord = struct {
    output_signal: SignalId,
    state: CompState = .clean,
    initialized: bool = false,
    sources: std.ArrayList(SourceDep) = .empty,
    context: *anyopaque,
    evaluate: *const fn (*anyopaque, *Runtime, std.mem.Allocator) std.mem.Allocator.Error!Value,
    destroy: ?*const fn (*anyopaque, std.mem.Allocator) void = null,
    alive: bool = true,
};

const ActionRecord = struct {
    context: *anyopaque,
    invoke: *const fn (*anyopaque, []const u8) void,
    destroy: ?*const fn (*anyopaque, std.mem.Allocator) void = null,
    alive: bool = true,
};

const NodeRecord = struct {
    kind: NodeKind,
    parent: NodeId = .none,
    alive: bool = true,
};

const UserCleanup = struct {
    ptr: *anyopaque,
    deinit_fn: *const fn (*anyopaque, std.mem.Allocator) void,
};

pub fn Binding(comptime T: type) type {
    validateSignalType(T);
    return struct {
        pub const ValueT = T;
        signal: SignalId,
    };
}

pub fn Signal(comptime T: type) type {
    validateSignalType(T);
    return struct {
        pub const ValueT = T;
        runtime: *Runtime,
        id: SignalId,

        const Self = @This();

        pub fn get(self: Self) T {
            return unwrapValue(T, self.runtime.readSignal(self.id, true));
        }

        pub fn peek(self: Self) T {
            return unwrapValue(T, self.runtime.readSignal(self.id, false));
        }

        pub fn set(self: Self, value: T) std.mem.Allocator.Error!void {
            try self.runtime.writeSignal(self.id, wrapValue(T, value));
        }

        pub fn bind(self: Self) Binding(T) {
            return .{ .signal = self.id };
        }
    };
}

pub fn Computed(comptime T: type) type {
    validateSignalType(T);
    return struct {
        pub const ValueT = T;
        runtime: *Runtime,
        signal_id: SignalId,
        comp_id: ComputationId,

        const Self = @This();

        pub fn get(self: Self) T {
            return unwrapValue(T, self.runtime.readSignal(self.signal_id, true));
        }

        pub fn peek(self: Self) T {
            return unwrapValue(T, self.runtime.readSignal(self.signal_id, false));
        }

        pub fn bind(self: Self) Binding(T) {
            return .{ .signal = self.signal_id };
        }
    };
}

pub const Action = struct {
    id: ActionId,
};

pub const Node = struct {
    id: NodeId,
};

pub const Scope = struct {
    runtime: *Runtime,
    parent: ?*Scope = null,
    children: std.ArrayList(*Scope) = .empty,
    signals: std.ArrayList(SignalId) = .empty,
    computations: std.ArrayList(ComputationId) = .empty,
    actions: std.ArrayList(ActionId) = .empty,
    nodes: std.ArrayList(NodeId) = .empty,
    cleanups: std.ArrayList(UserCleanup) = .empty,
    disposed: bool = false,

    pub fn child(self: *Scope) std.mem.Allocator.Error!*Scope {
        std.debug.assert(!self.disposed);
        const sub = try self.runtime.allocator.create(Scope);
        sub.* = .{ .runtime = self.runtime, .parent = self };
        try self.children.append(self.runtime.allocator, sub);
        return sub;
    }

    pub fn dispose(self: *Scope) void {
        if (self.disposed) return;
        self.disposed = true;
        const alloc = self.runtime.allocator;

        if (self.parent) |parent| {
            if (!parent.disposed) {
                for (parent.children.items, 0..) |entry, idx| {
                    if (entry == self) {
                        _ = parent.children.swapRemove(idx);
                        break;
                    }
                }
            }
        }

        // Dispose children bottom-up before tearing down parent-owned resources.
        while (self.children.items.len > 0) {
            const sub = self.children.pop().?;
            sub.parent = null;
            sub.dispose();
            alloc.destroy(sub);
        }
        self.children.deinit(alloc);

        for (self.cleanups.items) |c| c.deinit_fn(c.ptr, alloc);
        self.cleanups.deinit(alloc);

        for (self.computations.items) |id| self.runtime.destroyComputation(id);
        self.computations.deinit(alloc);

        for (self.actions.items) |id| self.runtime.destroyAction(id);
        self.actions.deinit(alloc);

        for (self.nodes.items) |id| self.runtime.destroyNode(id);
        self.nodes.deinit(alloc);

        for (self.signals.items) |id| self.runtime.destroySignal(id);
        self.signals.deinit(alloc);
    }

    pub fn onDispose(self: *Scope, ptr: *anyopaque, deinit_fn: *const fn (*anyopaque, std.mem.Allocator) void) std.mem.Allocator.Error!void {
        try self.cleanups.append(self.runtime.allocator, .{ .ptr = ptr, .deinit_fn = deinit_fn });
    }

    pub fn signal(self: *Scope, comptime T: type, initial: T) std.mem.Allocator.Error!Signal(T) {
        validateSignalType(T);
        const id = try self.runtime.createSignal(wrapValue(T, initial));
        try self.signals.append(self.runtime.allocator, id);
        return .{ .runtime = self.runtime, .id = id };
    }

    /// Creates a derived reactive value. `compute_fn` may have signature:
    /// - `fn (Context) T`
    /// - `fn (Context, std.mem.Allocator) T`
    /// - `fn (Context, std.mem.Allocator) std.mem.Allocator.Error!T`
    pub fn computed(self: *Scope, comptime T: type, context: anytype, comptime compute_fn: anytype) std.mem.Allocator.Error!Computed(T) {
        validateSignalType(T);
        const Ctx = @TypeOf(context);
        const FnInfo = @typeInfo(@TypeOf(compute_fn)).@"fn";
        const Box = struct {
            ctx: Ctx,

            fn eval(raw: *anyopaque, _: *Runtime, scratch: std.mem.Allocator) std.mem.Allocator.Error!Value {
                const box: *@This() = @ptrCast(@alignCast(raw));
                const out: T = switch (FnInfo.param_types.len) {
                    1 => compute_fn(box.ctx),
                    2 => blk: {
                        const Ret = FnInfo.return_type.?;
                        if (@typeInfo(Ret) == .error_union) {
                            break :blk try compute_fn(box.ctx, scratch);
                        }
                        break :blk compute_fn(box.ctx, scratch);
                    },
                    else => @compileError("computed function must accept (context) or (context, allocator)"),
                };
                return wrapValue(T, out);
            }

            fn destroy(raw: *anyopaque, alloc: std.mem.Allocator) void {
                alloc.destroy(@as(*@This(), @ptrCast(@alignCast(raw))));
            }
        };

        const box = try self.runtime.allocator.create(Box);
        box.* = .{ .ctx = context };
        errdefer self.runtime.allocator.destroy(box);

        const pair = try self.runtime.createComputation(defaultValue(T), box, Box.eval, Box.destroy);
        try self.signals.append(self.runtime.allocator, pair.signal_id);
        try self.computations.append(self.runtime.allocator, pair.comp_id);
        return .{ .runtime = self.runtime, .signal_id = pair.signal_id, .comp_id = pair.comp_id };
    }

    /// Registers a typed action callback. `callback` may accept `(Context)` or `(Context, []const u8)`.
    pub fn action(self: *Scope, context: anytype, comptime callback: anytype) std.mem.Allocator.Error!Action {
        const Ctx = @TypeOf(context);
        const FnInfo = @typeInfo(@TypeOf(callback)).@"fn";
        const Box = struct {
            ctx: Ctx,

            fn invoke(raw: *anyopaque, payload: []const u8) void {
                const box: *@This() = @ptrCast(@alignCast(raw));
                switch (FnInfo.param_types.len) {
                    1 => callback(box.ctx),
                    2 => callback(box.ctx, payload),
                    else => @compileError("action callback must accept (context) or (context, payload)"),
                }
            }

            fn destroy(raw: *anyopaque, alloc: std.mem.Allocator) void {
                alloc.destroy(@as(*@This(), @ptrCast(@alignCast(raw))));
            }
        };

        const box = try self.runtime.allocator.create(Box);
        box.* = .{ .ctx = context };
        errdefer self.runtime.allocator.destroy(box);

        const id = try self.runtime.createAction(box, Box.invoke, Box.destroy);
        try self.actions.append(self.runtime.allocator, id);
        return .{ .id = id };
    }

    pub fn createNode(self: *Scope, kind: NodeKind) std.mem.Allocator.Error!Node {
        const id = try self.runtime.createNode(kind);
        try self.nodes.append(self.runtime.allocator, id);
        return .{ .id = id };
    }
};

pub const Runtime = struct {
    allocator: std.mem.Allocator,
    encoder: protocol.Encoder,
    root_scope: Scope,
    root_node: NodeId = .none,

    next_signal_id: u64 = 1,
    next_comp_id: u64 = 1,
    next_action_id: u64 = 1,
    next_node_id: u64 = 1,

    signals: std.AutoHashMapUnmanaged(SignalId, SignalRecord) = .empty,
    computations: std.AutoHashMapUnmanaged(ComputationId, ComputationRecord) = .empty,
    actions: std.AutoHashMapUnmanaged(ActionId, ActionRecord) = .empty,
    nodes: std.AutoHashMapUnmanaged(NodeId, NodeRecord) = .empty,

    tracking_stack: std.ArrayList(ComputationId) = .empty,
    dirty_queue: std.ArrayList(ComputationId) = .empty,
    batch_depth: u32 = 0,
    dispatch_depth: u32 = 0,
    flushing: bool = false,
    pending_destroy: bool = false,

    user_cleanup: ?UserCleanup = null,

    pub fn create(allocator: std.mem.Allocator) std.mem.Allocator.Error!*Runtime {
        const self = try allocator.create(Runtime);
        self.* = .{
            .allocator = allocator,
            .encoder = protocol.Encoder.init(allocator),
            .root_scope = .{ .runtime = self },
        };
        return self;
    }

    pub fn destroy(self: *Runtime) void {
        if (self.dispatch_depth > 0) {
            self.pending_destroy = true;
            return;
        }
        self.destroyNow();
    }

    fn destroyNow(self: *Runtime) void {
        const alloc = self.allocator;
        self.root_scope.dispose();
        if (self.user_cleanup) |cleanup| {
            cleanup.deinit_fn(cleanup.ptr, alloc);
            self.user_cleanup = null;
        }
        var sig_it = self.signals.valueIterator();
        while (sig_it.next()) |sig| {
            freeOwnedValue(alloc, sig.value);
            sig.subscribers.deinit(alloc);
        }
        self.signals.deinit(alloc);

        var comp_it = self.computations.valueIterator();
        while (comp_it.next()) |comp| {
            comp.sources.deinit(alloc);
            if (comp.alive) {
                if (comp.destroy) |d| d(comp.context, alloc);
            }
        }
        self.computations.deinit(alloc);

        var act_it = self.actions.valueIterator();
        while (act_it.next()) |act| {
            if (act.alive) {
                if (act.destroy) |d| d(act.context, alloc);
            }
        }
        self.actions.deinit(alloc);

        self.nodes.deinit(alloc);
        self.tracking_stack.deinit(alloc);
        self.dirty_queue.deinit(alloc);
        self.encoder.deinit();
        alloc.destroy(self);
    }

    pub fn rootScope(self: *Runtime) *Scope {
        return &self.root_scope;
    }

    pub fn attachOwner(self: *Runtime, ptr: *anyopaque, deinit_fn: *const fn (*anyopaque, std.mem.Allocator) void) void {
        self.user_cleanup = .{ .ptr = ptr, .deinit_fn = deinit_fn };
    }

    pub fn setRoot(self: *Runtime, node: Node) std.mem.Allocator.Error!void {
        self.root_node = node.id;
        try self.encoder.writeSetRoot(node.id);
    }

    pub fn root(self: *const Runtime) NodeId {
        return self.root_node;
    }

    pub fn pendingUpdates(self: *const Runtime) []const u8 {
        return self.encoder.bytes();
    }

    pub fn drainUpdates(self: *Runtime, out: []u8) usize {
        const pending = self.encoder.bytes();
        if (pending.len == 0) return 0;
        if (out.len < pending.len) return 0;
        @memcpy(out[0..pending.len], pending);
        self.encoder.clear();
        return pending.len;
    }

    pub fn clearPendingUpdates(self: *Runtime) void {
        self.encoder.clear();
    }

    pub fn beginBatch(self: *Runtime) void {
        self.batch_depth += 1;
    }

    pub fn endBatch(self: *Runtime) std.mem.Allocator.Error!void {
        std.debug.assert(self.batch_depth > 0);
        self.batch_depth -= 1;
        if (self.batch_depth == 0) {
            try self.flush();
        }
    }

    pub fn batch(self: *Runtime, context: anytype, comptime func: anytype) std.mem.Allocator.Error!void {
        self.beginBatch();
        const Ret = @typeInfo(@TypeOf(func)).@"fn".return_type.?;
        if (@typeInfo(Ret) == .error_union) {
            func(context) catch |err| {
                self.batch_depth -= 1;
                return err;
            };
        } else {
            func(context);
        }
        try self.endBatch();
    }

    pub fn dispatch(self: *Runtime, id: ActionId, payload: []const u8) void {
        if (self.pending_destroy) return;
        const act = self.actions.get(id) orelse return;
        if (!act.alive) return;
        self.dispatch_depth += 1;
        self.beginBatch();
        act.invoke(act.context, payload);
        self.dispatch_depth -= 1;
        if (self.pending_destroy) {
            if (self.dispatch_depth == 0) self.destroyNow();
            return;
        }
        self.endBatch() catch {};
    }

    pub fn setProp(self: *Runtime, node: NodeId, prop: Prop, value: Value) std.mem.Allocator.Error!void {
        try self.encoder.writeSetProp(node, prop, value);
    }

    pub fn bindProp(self: *Runtime, node: NodeId, prop: Prop, signal: SignalId) std.mem.Allocator.Error!void {
        try self.encoder.writeBindProp(node, prop, signal);
    }

    pub fn setAction(self: *Runtime, node: NodeId, event: Event, action: ActionId) std.mem.Allocator.Error!void {
        try self.encoder.writeSetAction(node, event, action);
    }

    pub fn insertChild(self: *Runtime, parent: NodeId, child: NodeId, index: u32) std.mem.Allocator.Error!void {
        if (self.nodes.getPtr(child)) |rec| rec.parent = parent;
        try self.encoder.writeInsertChild(parent, child, index);
    }

    pub fn removeChild(self: *Runtime, parent: NodeId, child: NodeId) std.mem.Allocator.Error!void {
        if (self.nodes.getPtr(child)) |rec| {
            if (rec.parent == parent) rec.parent = .none;
        }
        try self.encoder.writeRemoveChild(parent, child);
    }

    pub fn setIfBranches(self: *Runtime, node: NodeId, then_branch: NodeId, else_branch: NodeId) std.mem.Allocator.Error!void {
        if (self.nodes.getPtr(then_branch)) |rec| rec.parent = node;
        if (self.nodes.getPtr(else_branch)) |rec| rec.parent = node;
        try self.encoder.writeSetIfBranches(node, then_branch, else_branch);
    }

    pub fn setSignalExternal(self: *Runtime, id: SignalId, value: Value) std.mem.Allocator.Error!void {
        const sig = self.signals.get(id) orelse return;
        if (!sig.alive or sig.owner_comp != .none) return;
        if (std.meta.activeTag(sig.value) != std.meta.activeTag(value)) return;
        try self.writeSignal(id, value);
    }

    pub fn releaseNode(self: *Runtime, id: NodeId) void {
        self.destroyNode(id);
    }

    fn createSignal(self: *Runtime, initial: Value) std.mem.Allocator.Error!SignalId {
        const id: SignalId = @enumFromInt(self.next_signal_id);
        self.next_signal_id += 1;
        const owned = try cloneValue(self.allocator, initial);
        errdefer freeOwnedValue(self.allocator, owned);

        try self.signals.put(self.allocator, id, .{ .value = owned });
        try self.encoder.writeCreateSignal(id, owned);
        return id;
    }

    fn createComputation(
        self: *Runtime,
        placeholder: Value,
        context: *anyopaque,
        evaluate: *const fn (*anyopaque, *Runtime, std.mem.Allocator) std.mem.Allocator.Error!Value,
        destroy_fn: ?*const fn (*anyopaque, std.mem.Allocator) void,
    ) std.mem.Allocator.Error!struct { signal_id: SignalId, comp_id: ComputationId } {
        const sig_id: SignalId = @enumFromInt(self.next_signal_id);
        self.next_signal_id += 1;
        const comp_id: ComputationId = @enumFromInt(self.next_comp_id);
        self.next_comp_id += 1;

        const owned = try cloneValue(self.allocator, placeholder);
        errdefer freeOwnedValue(self.allocator, owned);

        try self.signals.put(self.allocator, sig_id, .{
            .value = owned,
            .owner_comp = comp_id,
        });
        try self.computations.put(self.allocator, comp_id, .{
            .output_signal = sig_id,
            .state = .dirty,
            .context = context,
            .evaluate = evaluate,
            .destroy = destroy_fn,
        });

        try self.evaluateComputation(comp_id, false);
        const initial_val = self.signals.get(sig_id).?.value;
        try self.encoder.writeCreateSignal(sig_id, initial_val);
        return .{ .signal_id = sig_id, .comp_id = comp_id };
    }

    fn createAction(
        self: *Runtime,
        context: *anyopaque,
        invoke: *const fn (*anyopaque, []const u8) void,
        destroy_fn: ?*const fn (*anyopaque, std.mem.Allocator) void,
    ) std.mem.Allocator.Error!ActionId {
        const id: ActionId = @enumFromInt(self.next_action_id);
        self.next_action_id += 1;
        try self.actions.put(self.allocator, id, .{
            .context = context,
            .invoke = invoke,
            .destroy = destroy_fn,
        });
        return id;
    }

    fn createNode(self: *Runtime, kind: NodeKind) std.mem.Allocator.Error!NodeId {
        const id: NodeId = @enumFromInt(self.next_node_id);
        self.next_node_id += 1;
        try self.nodes.put(self.allocator, id, .{ .kind = kind });
        try self.encoder.writeCreateNode(id, kind);
        return id;
    }

    fn readSignal(self: *Runtime, id: SignalId, track: bool) Value {
        if (self.signals.get(id)) |sig| {
            if (sig.owner_comp != .none) {
                if (self.computations.get(sig.owner_comp)) |comp| {
                    if (comp.alive and comp.state == .dirty) {
                        self.evaluateComputation(sig.owner_comp, true) catch {};
                    }
                }
            }
        }
        const sig = self.signals.getPtr(id) orelse @panic("Attempted to read destroyed signal");
        if (track and self.tracking_stack.items.len > 0) {
            const active = self.tracking_stack.items[self.tracking_stack.items.len - 1];
            self.recordDependency(active, id, sig.version) catch {};
        }
        return sig.value;
    }

    fn recordDependency(self: *Runtime, comp_id: ComputationId, sig_id: SignalId, version: u64) std.mem.Allocator.Error!void {
        const comp = self.computations.getPtr(comp_id) orelse return;
        for (comp.sources.items) |dep| {
            if (dep.signal == sig_id) return;
        }
        try comp.sources.append(self.allocator, .{ .signal = sig_id, .version = version });
        if (self.signals.getPtr(sig_id)) |sig| {
            for (sig.subscribers.items) |sub| {
                if (sub == comp_id) return;
            }
            try sig.subscribers.append(self.allocator, comp_id);
        }
    }

    fn writeSignal(self: *Runtime, id: SignalId, new_val: Value) std.mem.Allocator.Error!void {
        const sig = self.signals.getPtr(id) orelse return;
        if (!sig.alive) return;
        if (sig.value.eql(new_val)) return;

        const owned = try cloneValue(self.allocator, new_val);
        freeOwnedValue(self.allocator, sig.value);
        sig.value = owned;
        sig.version += 1;
        try self.encoder.writeSetSignal(id, owned);

        try self.markDependentsDirty(id);
        if (self.batch_depth == 0 and !self.flushing) {
            try self.flush();
        }
    }

    fn markDependentsDirty(self: *Runtime, sig_id: SignalId) std.mem.Allocator.Error!void {
        const sig = self.signals.get(sig_id) orelse return;
        for (sig.subscribers.items) |comp_id| {
            const comp = self.computations.getPtr(comp_id) orelse continue;
            if (!comp.alive or comp.state == .dirty) continue;
            comp.state = .dirty;
            try self.dirty_queue.append(self.allocator, comp_id);
            try self.markDependentsDirty(comp.output_signal);
        }
    }

    fn flush(self: *Runtime) std.mem.Allocator.Error!void {
        if (self.flushing) return;
        self.flushing = true;
        defer self.flushing = false;

        var i: usize = 0;
        while (i < self.dirty_queue.items.len) : (i += 1) {
            const comp_id = self.dirty_queue.items[i];
            const comp = self.computations.get(comp_id) orelse continue;
            if (!comp.alive or comp.state != .dirty) continue;
            try self.evaluateComputation(comp_id, true);
        }
        self.dirty_queue.clearRetainingCapacity();
    }

    fn evaluateComputation(self: *Runtime, comp_id: ComputationId, emit_update: bool) std.mem.Allocator.Error!void {
        const comp_init = self.computations.getPtr(comp_id) orelse return;
        if (!comp_init.alive) return;
        if (comp_init.state == .evaluating) @panic("Cycle detected in reactive computed graph");

        // Skip re-execution if every recorded upstream dependency kept its exact version.
        if (comp_init.initialized) {
            var any_changed = false;
            var idx: usize = 0;
            while (idx < self.computations.get(comp_id).?.sources.items.len) : (idx += 1) {
                const dep = self.computations.get(comp_id).?.sources.items[idx];
                if (self.signals.get(dep.signal)) |src_sig| {
                    if (src_sig.owner_comp != .none) {
                        if (self.computations.get(src_sig.owner_comp)) |src_comp| {
                            if (src_comp.alive and src_comp.state == .dirty) {
                                try self.evaluateComputation(src_sig.owner_comp, emit_update);
                            }
                        }
                    }
                    if (self.signals.get(dep.signal)) |fresh| {
                        if (!fresh.alive or fresh.version != dep.version) {
                            any_changed = true;
                        }
                    }
                } else {
                    any_changed = true;
                }
            }
            if (!any_changed) {
                self.computations.getPtr(comp_id).?.state = .clean;
                return;
            }
        }

        // Detach stale subscriptions before re-evaluating so conditional branches stay minimal.
        self.clearComputationSources(comp_id);

        const comp = self.computations.getPtr(comp_id).?;
        comp.state = .evaluating;
        const eval_fn = comp.evaluate;
        const ctx = comp.context;
        const output_signal = comp.output_signal;

        try self.tracking_stack.append(self.allocator, comp_id);
        var scratch = std.heap.ArenaAllocator.init(self.allocator);
        defer scratch.deinit();

        const result = eval_fn(ctx, self, scratch.allocator()) catch |err| {
            _ = self.tracking_stack.pop();
            if (self.computations.getPtr(comp_id)) |c| c.state = .dirty;
            return err;
        };
        _ = self.tracking_stack.pop();

        const comp_after = self.computations.getPtr(comp_id).?;
        const was_initialized = comp_after.initialized;
        comp_after.initialized = true;
        comp_after.state = .clean;

        const out_sig = self.signals.getPtr(output_signal).?;
        if (!was_initialized or !out_sig.value.eql(result)) {
            const owned = try cloneValue(self.allocator, result);
            freeOwnedValue(self.allocator, out_sig.value);
            out_sig.value = owned;
            if (was_initialized) {
                out_sig.version += 1;
                if (emit_update) {
                    try self.encoder.writeSetSignal(output_signal, owned);
                }
            }
        }
    }

    fn clearComputationSources(self: *Runtime, comp_id: ComputationId) void {
        const comp = self.computations.getPtr(comp_id) orelse return;
        for (comp.sources.items) |dep| {
            if (self.signals.getPtr(dep.signal)) |sig| {
                var i: usize = 0;
                while (i < sig.subscribers.items.len) {
                    if (sig.subscribers.items[i] == comp_id) {
                        _ = sig.subscribers.swapRemove(i);
                    } else {
                        i += 1;
                    }
                }
            }
        }
        comp.sources.clearRetainingCapacity();
    }

    fn destroyComputation(self: *Runtime, id: ComputationId) void {
        self.clearComputationSources(id);
        const comp = self.computations.getPtr(id) orelse return;
        if (!comp.alive) return;
        comp.alive = false;
        if (comp.destroy) |d| d(comp.context, self.allocator);
    }

    fn destroyAction(self: *Runtime, id: ActionId) void {
        const act = self.actions.getPtr(id) orelse return;
        if (!act.alive) return;
        act.alive = false;
        if (act.destroy) |d| d(act.context, self.allocator);
    }

    fn destroySignal(self: *Runtime, id: SignalId) void {
        const sig = self.signals.getPtr(id) orelse return;
        if (!sig.alive) return;
        sig.alive = false;
        self.encoder.writeDestroySignal(id) catch {};
    }

    fn destroyNode(self: *Runtime, id: NodeId) void {
        const node = self.nodes.getPtr(id) orelse return;
        if (!node.alive) return;
        node.alive = false;
        if (self.root_node == id) self.root_node = .none;
        self.encoder.writeDestroyNode(id) catch {};
    }
};

fn validateSignalType(comptime T: type) void {
    if (T != bool and T != i64 and T != f64 and T != []const u8 and T != Bytes) {
        @compileError("Signal/Computed type must be bool, i64, f64, []const u8, or Bytes; got " ++ @typeName(T));
    }
}

fn defaultValue(comptime T: type) Value {
    return switch (T) {
        bool => .{ .bool = false },
        i64 => .{ .i64 = 0 },
        f64 => .{ .f64 = 0 },
        []const u8 => .{ .string = "" },
        Bytes => .{ .bytes = &.{} },
        else => unreachable,
    };
}

pub fn wrapValue(comptime T: type, v: T) Value {
    return switch (T) {
        bool => .{ .bool = v },
        i64 => .{ .i64 = v },
        f64 => .{ .f64 = v },
        []const u8 => .{ .string = v },
        Bytes => .{ .bytes = v.data },
        else => @compileError("Unsupported value type: " ++ @typeName(T)),
    };
}

fn unwrapValue(comptime T: type, v: Value) T {
    return switch (T) {
        bool => v.bool,
        i64 => v.i64,
        f64 => v.f64,
        []const u8 => v.string,
        Bytes => .{ .data = v.bytes },
        else => unreachable,
    };
}

fn cloneValue(allocator: std.mem.Allocator, value: Value) std.mem.Allocator.Error!Value {
    return switch (value) {
        .string => |s| .{ .string = try allocator.dupe(u8, s) },
        .bytes => |b| .{ .bytes = try allocator.dupe(u8, b) },
        else => value,
    };
}

fn freeOwnedValue(allocator: std.mem.Allocator, value: Value) void {
    switch (value) {
        .string, .bytes => |s| allocator.free(s),
        else => {},
    }
}
