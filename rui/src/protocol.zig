//! Versioned binary command protocol shared across Zig, SwiftUI, Jetpack Compose, and Web backends.
const std = @import("std");

pub const version: u32 = 3;

pub const NodeId = enum(u64) {
    none = 0,
    _,
};

pub const SignalId = enum(u64) {
    none = 0,
    _,
};

pub const ActionId = enum(u64) {
    none = 0,
    _,
};

pub const Op = enum(u8) {
    create_signal = 1,
    set_signal = 2,
    destroy_signal = 3,
    create_node = 4,
    destroy_node = 5,
    set_prop = 6,
    bind_prop = 7,
    set_action = 8,
    insert_child = 9,
    remove_child = 10,
    set_if_branches = 11,
    set_root = 12,
};

pub const ValueType = enum(u8) {
    bool = 1,
    i64 = 2,
    f64 = 3,
    string = 4,
    bytes = 5,
};

pub const NodeKind = enum(u8) {
    column = 1,
    row = 2,
    stack = 3,
    text = 4,
    button = 5,
    text_field = 6,
    toggle = 7,
    spacer = 8,
    if_node = 9,
    for_each = 10,
    scroll = 11,
    lazy_column = 12,
    lazy_row = 13,
    grid = 14,
    card = 15,
    section = 16,
    divider = 17,
    icon = 18,
    label = 19,
    badge = 20,
    progress = 21,
    link = 22,
    secure_field = 23,
    text_editor = 24,
    slider = 25,
    stepper = 26,
    picker = 27,
    picker_option = 28,
    image = 29,
    context_menu = 30,
    menu_item = 31,
};

pub const Prop = enum(u8) {
    text = 1,
    placeholder = 2,
    enabled = 3,
    checked = 4,
    condition = 5,
    spacing = 6,
    padding = 7,
    font_size = 8,
    alignment = 9,
    color = 10,
    font_weight = 11,
    visible = 12,
    icon = 13,
    tooltip = 14,
    accessibility_label = 15,
    url = 16,
    monospaced = 17,
    selectable = 18,
    line_limit = 19,
    indeterminate = 20,
    fraction = 21,
    value_f64 = 22,
    min_f64 = 23,
    max_f64 = 24,
    step_f64 = 25,
    value_i64 = 26,
    min_i64 = 27,
    max_i64 = 28,
    tag = 29,
    expanded = 30,
    axis = 31,
    columns = 32,
    control_style = 33,
    background = 34,
    corner_radius = 35,
    border_opacity = 36,
    opacity = 37,
    width = 38,
    height = 39,
    min_width = 40,
    max_width = 41,
    min_height = 42,
    max_height = 43,
    scroll_to = 44,
    anchor_id = 45,
    shows_indicators = 46,
    hovered = 47,
    image_data = 48,
    clip_circle = 49,
    scale = 50,
    padding_h = 51,
    padding_v = 52,
    border_width = 53,
    border_color = 54,
    underline = 55,
    animated = 56,
    content_shape_rect = 57,
};

pub const Event = enum(u8) {
    click = 1,
    submit = 2,
    hover = 3,
};

pub const Alignment = enum(i64) {
    leading = 0,
    center = 1,
    trailing = 2,
};

pub const Color = enum(i64) {
    primary = 0,
    secondary = 1,
    accent = 2,
    destructive = 3,
    success = 4,
    warning = 5,
    on_accent = 6,
    on_contrast = 7,
    private_accent = 8,
};

pub const FontWeight = enum(i64) {
    regular = 0,
    medium = 1,
    semibold = 2,
    bold = 3,
};

pub const Axis = enum(i64) {
    vertical = 0,
    horizontal = 1,
    both = 2,
};

pub const ControlStyle = enum(i64) {
    automatic = 0,
    bordered = 1,
    prominent = 2,
    plain = 3,
    segmented = 4,
    switch_style = 5,
    checkbox = 6,
    circular = 7,
    ring = 8,
};

pub const Surface = enum(i64) {
    none = 0,
    window = 1,
    card = 2,
    subtle = 3,
    accent = 4,
    destructive = 5,
    hover = 6,
    selection = 7,
    keycap = 8,
    glass = 9,
    soft = 10,
    contrast = 11,
    filled = 12,
    private_selected = 13,
    private_inactive = 14,
};

pub const Value = union(ValueType) {
    bool: bool,
    i64: i64,
    f64: f64,
    string: []const u8,
    bytes: []const u8,

    pub fn eql(a: Value, b: Value) bool {
        if (std.meta.activeTag(a) != std.meta.activeTag(b)) return false;
        return switch (a) {
            .bool => |v| v == b.bool,
            .i64 => |v| v == b.i64,
            .f64 => |v| @as(u64, @bitCast(v)) == @as(u64, @bitCast(b.f64)),
            .string => |v| std.mem.eql(u8, v, b.string),
            .bytes => |v| std.mem.eql(u8, v, b.bytes),
        };
    }
};

pub const Command = union(Op) {
    create_signal: struct { id: SignalId, value: Value },
    set_signal: struct { id: SignalId, value: Value },
    destroy_signal: SignalId,
    create_node: struct { id: NodeId, kind: NodeKind },
    destroy_node: NodeId,
    set_prop: struct { node: NodeId, prop: Prop, value: Value },
    bind_prop: struct { node: NodeId, prop: Prop, signal: SignalId },
    set_action: struct { node: NodeId, event: Event, action: ActionId },
    insert_child: struct { parent: NodeId, child: NodeId, index: u32 },
    remove_child: struct { parent: NodeId, child: NodeId },
    set_if_branches: struct { node: NodeId, then_branch: NodeId, else_branch: NodeId },
    set_root: NodeId,
};

pub const Encoder = struct {
    allocator: std.mem.Allocator,
    buffer: std.ArrayList(u8) = .empty,

    pub fn init(allocator: std.mem.Allocator) Encoder {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *Encoder) void {
        self.buffer.deinit(self.allocator);
    }

    pub fn bytes(self: *const Encoder) []const u8 {
        return self.buffer.items;
    }

    pub fn clear(self: *Encoder) void {
        self.buffer.clearRetainingCapacity();
    }

    pub fn writeCreateSignal(self: *Encoder, id: SignalId, value: Value) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.create_signal));
        try self.writeU64(@intFromEnum(id));
        try self.writeValue(value);
    }

    pub fn writeSetSignal(self: *Encoder, id: SignalId, value: Value) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.set_signal));
        try self.writeU64(@intFromEnum(id));
        try self.writeValue(value);
    }

    pub fn writeDestroySignal(self: *Encoder, id: SignalId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.destroy_signal));
        try self.writeU64(@intFromEnum(id));
    }

    pub fn writeCreateNode(self: *Encoder, id: NodeId, kind: NodeKind) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.create_node));
        try self.writeU64(@intFromEnum(id));
        try self.writeU8(@intFromEnum(kind));
    }

    pub fn writeDestroyNode(self: *Encoder, id: NodeId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.destroy_node));
        try self.writeU64(@intFromEnum(id));
    }

    pub fn writeSetProp(self: *Encoder, node: NodeId, prop: Prop, value: Value) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.set_prop));
        try self.writeU64(@intFromEnum(node));
        try self.writeU8(@intFromEnum(prop));
        try self.writeValue(value);
    }

    pub fn writeBindProp(self: *Encoder, node: NodeId, prop: Prop, signal: SignalId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.bind_prop));
        try self.writeU64(@intFromEnum(node));
        try self.writeU8(@intFromEnum(prop));
        try self.writeU64(@intFromEnum(signal));
    }

    pub fn writeSetAction(self: *Encoder, node: NodeId, event: Event, action: ActionId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.set_action));
        try self.writeU64(@intFromEnum(node));
        try self.writeU8(@intFromEnum(event));
        try self.writeU64(@intFromEnum(action));
    }

    pub fn writeInsertChild(self: *Encoder, parent: NodeId, child: NodeId, index: u32) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.insert_child));
        try self.writeU64(@intFromEnum(parent));
        try self.writeU64(@intFromEnum(child));
        try self.writeU32(index);
    }

    pub fn writeRemoveChild(self: *Encoder, parent: NodeId, child: NodeId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.remove_child));
        try self.writeU64(@intFromEnum(parent));
        try self.writeU64(@intFromEnum(child));
    }

    pub fn writeSetIfBranches(self: *Encoder, node: NodeId, then_branch: NodeId, else_branch: NodeId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.set_if_branches));
        try self.writeU64(@intFromEnum(node));
        try self.writeU64(@intFromEnum(then_branch));
        try self.writeU64(@intFromEnum(else_branch));
    }

    pub fn writeSetRoot(self: *Encoder, node: NodeId) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(Op.set_root));
        try self.writeU64(@intFromEnum(node));
    }

    fn writeValue(self: *Encoder, value: Value) std.mem.Allocator.Error!void {
        try self.writeU8(@intFromEnum(std.meta.activeTag(value)));
        switch (value) {
            .bool => |v| try self.writeU8(if (v) 1 else 0),
            .i64 => |v| try self.writeI64(v),
            .f64 => |v| try self.writeU64(@bitCast(v)),
            .string, .bytes => |v| {
                try self.writeU32(@intCast(v.len));
                try self.buffer.appendSlice(self.allocator, v);
            },
        }
    }

    fn writeU8(self: *Encoder, v: u8) std.mem.Allocator.Error!void {
        try self.buffer.append(self.allocator, v);
    }

    fn writeU32(self: *Encoder, v: u32) std.mem.Allocator.Error!void {
        var tmp: [4]u8 = undefined;
        std.mem.writeInt(u32, &tmp, v, .little);
        try self.buffer.appendSlice(self.allocator, &tmp);
    }

    fn writeU64(self: *Encoder, v: u64) std.mem.Allocator.Error!void {
        var tmp: [8]u8 = undefined;
        std.mem.writeInt(u64, &tmp, v, .little);
        try self.buffer.appendSlice(self.allocator, &tmp);
    }

    fn writeI64(self: *Encoder, v: i64) std.mem.Allocator.Error!void {
        var tmp: [8]u8 = undefined;
        std.mem.writeInt(i64, &tmp, v, .little);
        try self.buffer.appendSlice(self.allocator, &tmp);
    }
};

pub const DecodeError = error{
    UnexpectedEndOfStream,
    InvalidOpcode,
    InvalidValueType,
    InvalidNodeKind,
    InvalidProp,
    InvalidEvent,
};

pub const Decoder = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) Decoder {
        return .{ .data = data };
    }

    pub fn next(self: *Decoder) DecodeError!?Command {
        if (self.pos == self.data.len) return null;
        const raw_op = try self.readU8();
        const op = std.enums.fromInt(Op, raw_op) orelse return error.InvalidOpcode;
        return switch (op) {
            .create_signal => .{ .create_signal = .{
                .id = @enumFromInt(try self.readU64()),
                .value = try self.readValue(),
            } },
            .set_signal => .{ .set_signal = .{
                .id = @enumFromInt(try self.readU64()),
                .value = try self.readValue(),
            } },
            .destroy_signal => .{ .destroy_signal = @enumFromInt(try self.readU64()) },
            .create_node => .{ .create_node = .{
                .id = @enumFromInt(try self.readU64()),
                .kind = std.enums.fromInt(NodeKind, try self.readU8()) orelse return error.InvalidNodeKind,
            } },
            .destroy_node => .{ .destroy_node = @enumFromInt(try self.readU64()) },
            .set_prop => .{ .set_prop = .{
                .node = @enumFromInt(try self.readU64()),
                .prop = std.enums.fromInt(Prop, try self.readU8()) orelse return error.InvalidProp,
                .value = try self.readValue(),
            } },
            .bind_prop => .{ .bind_prop = .{
                .node = @enumFromInt(try self.readU64()),
                .prop = std.enums.fromInt(Prop, try self.readU8()) orelse return error.InvalidProp,
                .signal = @enumFromInt(try self.readU64()),
            } },
            .set_action => .{ .set_action = .{
                .node = @enumFromInt(try self.readU64()),
                .event = std.enums.fromInt(Event, try self.readU8()) orelse return error.InvalidEvent,
                .action = @enumFromInt(try self.readU64()),
            } },
            .insert_child => .{ .insert_child = .{
                .parent = @enumFromInt(try self.readU64()),
                .child = @enumFromInt(try self.readU64()),
                .index = try self.readU32(),
            } },
            .remove_child => .{ .remove_child = .{
                .parent = @enumFromInt(try self.readU64()),
                .child = @enumFromInt(try self.readU64()),
            } },
            .set_if_branches => .{ .set_if_branches = .{
                .node = @enumFromInt(try self.readU64()),
                .then_branch = @enumFromInt(try self.readU64()),
                .else_branch = @enumFromInt(try self.readU64()),
            } },
            .set_root => .{ .set_root = @enumFromInt(try self.readU64()) },
        };
    }

    fn readValue(self: *Decoder) DecodeError!Value {
        const raw = try self.readU8();
        const tag = std.enums.fromInt(ValueType, raw) orelse return error.InvalidValueType;
        return switch (tag) {
            .bool => .{ .bool = (try self.readU8()) != 0 },
            .i64 => .{ .i64 = try self.readI64() },
            .f64 => .{ .f64 = @bitCast(try self.readU64()) },
            .string => blk: {
                const len = try self.readU32();
                if (self.pos + len > self.data.len) return error.UnexpectedEndOfStream;
                const slice = self.data[self.pos .. self.pos + len];
                self.pos += len;
                break :blk .{ .string = slice };
            },
            .bytes => blk: {
                const len = try self.readU32();
                if (self.pos + len > self.data.len) return error.UnexpectedEndOfStream;
                const slice = self.data[self.pos .. self.pos + len];
                self.pos += len;
                break :blk .{ .bytes = slice };
            },
        };
    }

    fn readU8(self: *Decoder) DecodeError!u8 {
        if (self.pos + 1 > self.data.len) return error.UnexpectedEndOfStream;
        const v = self.data[self.pos];
        self.pos += 1;
        return v;
    }

    fn readU32(self: *Decoder) DecodeError!u32 {
        if (self.pos + 4 > self.data.len) return error.UnexpectedEndOfStream;
        const v = std.mem.readInt(u32, self.data[self.pos..][0..4], .little);
        self.pos += 4;
        return v;
    }

    fn readU64(self: *Decoder) DecodeError!u64 {
        if (self.pos + 8 > self.data.len) return error.UnexpectedEndOfStream;
        const v = std.mem.readInt(u64, self.data[self.pos..][0..8], .little);
        self.pos += 8;
        return v;
    }

    fn readI64(self: *Decoder) DecodeError!i64 {
        if (self.pos + 8 > self.data.len) return error.UnexpectedEndOfStream;
        const v = std.mem.readInt(i64, self.data[self.pos..][0..8], .little);
        self.pos += 8;
        return v;
    }
};
