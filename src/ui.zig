//! Typed AppKit controls. Handles borrow their parent hierarchy; Scope owns event validity.
//! All Cocoa selectors, ABI casts and callback storage stay behind this API.
const std = @import("std");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
const Id = o.Id;
const send = o.send;
const str = o.string;
const allocator = if (@import("builtin").is_test) std.testing.allocator else std.heap.c_allocator;
pub const Rect = o.Rect;
pub const Alignment = enum(isize) { left = 0, center = 1, right = 2 };
pub const TextColor = enum { primary, secondary, error_text };
pub const FontWeight = enum { regular, medium };
pub const Command = enum(usize) { cancel = 1, submit, up, down, complete, delete_backward };

extern "c" fn origami_ui_scope_create() Id;
extern "c" fn origami_ui_scope_cancel(Id) void;
extern "c" fn origami_ui_scope_release(Id) void;
extern "c" fn origami_ui_bind(Id, c_uint, Id, *anyopaque, *const fn (*anyopaque, Id, usize) callconv(.c) bool, *const fn (*anyopaque) callconv(.c) void) void;

pub const View = struct {
    handle: Id,
    pub fn frame(self: View) Rect {
        return send(self.handle, "frame", Rect, .{});
    }
    pub fn bounds(self: View) Rect {
        return n.bounds(self.handle);
    }
    pub fn setFrame(self: View, rect: Rect) void {
        n.frame(self.handle, rect);
    }
    pub fn setHidden(self: View, hidden: bool) void {
        send(self.handle, "setHidden:", void, .{hidden});
    }
    pub fn clear(self: View) void {
        n.clear(self.handle);
    }
    pub fn remove(self: View) void {
        n.remove(self.handle);
    }
};

pub const Button = struct {
    node: View,
    pub const Properties = struct {
        title: []const u8 = "",
        frame: Rect = .{},
        font_size: f64 = 13,
        enabled: bool = true,
        bordered: bool = false,
        alignment: Alignment = .center,
        accessibility_label: ?[]const u8 = null,
        tooltip: ?[]const u8 = null,
        identifier: ?[]const u8 = null,
        key: []const u8 = "",
        tag: isize = 0,
    };
    pub fn view(self: Button) View {
        return self.node;
    }
    pub fn setTitle(self: Button, text: []const u8) void {
        send(self.node.handle, "setTitle:", void, .{str(text)});
    }
    pub fn setAccessibilityLabel(self: Button, text: []const u8) void {
        send(self.node.handle, "setAccessibilityLabel:", void, .{str(text)});
    }
    pub fn setEnabled(self: Button, enabled: bool) void {
        send(self.node.handle, "setEnabled:", void, .{enabled});
    }
    pub fn tag(self: Button) isize {
        return send(self.node.handle, "tag", isize, .{});
    }
    pub fn identifier(self: Button) []const u8 {
        return o.text(send(self.node.handle, "identifier", Id, .{}));
    }
    pub fn setIdentifier(self: Button, value: []const u8) void {
        send(self.node.handle, "setIdentifier:", void, .{str(value)});
    }
    pub fn click(self: Button) void {
        send(self.node.handle, "performClick:", void, .{@as(Id, null)});
    }
};
pub const Label = struct {
    node: View,
    pub const Properties = struct { text: []const u8 = "", frame: Rect = .{}, font_size: f64 = 13, weight: FontWeight = .regular, monospaced: bool = false, color: TextColor = .primary, alignment: Alignment = .left };
    pub fn view(self: Label) View {
        return self.node;
    }
    pub fn setColor(self: Label, value: TextColor) void {
        send(self.node.handle, "setTextColor:", void, .{switch (value) {
            .primary => n.color("labelColor"),
            .secondary => n.color("secondaryLabelColor"),
            .error_text => n.color("systemRedColor"),
        }});
    }
    pub fn text(self: Label) []const u8 {
        return o.text(send(self.node.handle, "stringValue", Id, .{}));
    }
    pub fn setFontSize(self: Label, size: f64) void {
        font(self.node.handle, size);
    }
    pub fn setText(self: Label, value: []const u8) void {
        send(self.node.handle, "setStringValue:", void, .{str(value)});
    }
};
pub const TextField = struct {
    node: View,
    pub const Properties = struct {
        placeholder: []const u8 = "",
        text: []const u8 = "",
        frame: Rect = .{},
        font_size: ?f64 = null,
        bordered: bool = true,
        draws_background: bool = true,
        accessibility_label: ?[]const u8 = null,
    };
    pub fn view(self: TextField) View {
        return self.node;
    }
    /// Borrowed until the next mutation of this field. Copy before storing or scheduling work.
    pub fn text(self: TextField) []const u8 {
        return o.text(send(self.node.handle, "stringValue", Id, .{}));
    }
    /// Explicit model-to-view update. Does not emit on_change or recursively update the model.
    pub fn setText(self: TextField, text_: []const u8) void {
        send(self.node.handle, "setStringValue:", void, .{str(text_)});
    }
    pub fn selectAll(self: TextField) void {
        send(self.node.handle, "selectText:", void, .{@as(Id, null)});
    }
    pub fn complete(self: TextField, text_: []const u8) void {
        self.setText(text_);
        const editor = send(self.node.handle, "currentEditor", Id, .{});
        const value = str(text_);
        send(editor, "setString:", void, .{value});
        send(editor, "setSelectedRange:", void, .{o.Range{ .location = send(value, "length", usize, .{}), .length = 0 }});
    }
};
pub const Checkbox = struct {
    node: View,
    pub const Properties = struct { title: []const u8 = "", frame: Rect = .{}, checked: bool = false, enabled: bool = true };
    pub fn view(self: Checkbox) View {
        return self.node;
    }
    pub fn setEnabled(self: Checkbox, enabled: bool) void {
        send(self.node.handle, "setEnabled:", void, .{enabled});
    }
    pub fn checked(self: Checkbox) bool {
        return send(self.node.handle, "state", isize, .{}) == 1;
    }
    pub fn setChecked(self: Checkbox, value: bool) void {
        send(self.node.handle, "setState:", void, .{@as(isize, if (value) 1 else 0)});
    }
};
pub const Picker = struct {
    node: View,
    pub const Properties = struct { frame: Rect = .{}, identifier: []const u8 = "", accessibility_label: ?[]const u8 = null, tag: isize = 0 };
    pub fn view(self: Picker) View {
        return self.node;
    }
    pub fn add(self: Picker, title: []const u8, value: isize) void {
        send(self.node.handle, "addItemWithTitle:", void, .{str(title)});
        send(send(self.node.handle, "lastItem", Id, .{}), "setTag:", void, .{value});
    }
    pub fn select(self: Picker, value: isize) bool {
        return send(self.node.handle, "selectItemWithTag:", bool, .{value});
    }
    pub fn selection(self: Picker) ?isize {
        const item = send(self.node.handle, "selectedItem", Id, .{}) orelse return null;
        return send(item, "tag", isize, .{});
    }
    pub fn tag(self: Picker) isize {
        return send(self.node.handle, "tag", isize, .{});
    }
    pub fn identifier(self: Picker) []const u8 {
        return o.text(send(self.node.handle, "identifier", Id, .{}));
    }
};
pub const Progress = struct {
    node: View,
    pub const Properties = struct { frame: Rect = .{}, fraction: f64 = 0, indeterminate: bool = false };
    pub fn view(self: Progress) View {
        return self.node;
    }
    pub fn setFraction(self: Progress, value: f64) void {
        send(self.node.handle, "setDoubleValue:", void, .{@max(0, @min(1, value))});
    }
};
pub const Scroll = struct {
    node: View,
    pub const Axis = enum { vertical, horizontal, both, none };
    pub const Properties = struct { frame: Rect = .{}, axis: Axis = .vertical };
    pub fn view(self: Scroll) View {
        return self.node;
    }
    pub fn position(self: Scroll) o.Point {
        return n.bounds(send(self.node.handle, "contentView", Id, .{})).origin;
    }
    pub fn scrollTo(self: Scroll, point: o.Point) void {
        const clip = send(self.node.handle, "contentView", Id, .{});
        var rect = n.bounds(clip);
        rect.origin = point;
        const constrained = send(clip, "constrainBoundsRect:", Rect, .{rect});
        send(clip, "scrollToPoint:", void, .{constrained.origin});
        send(self.node.handle, "reflectScrolledClipView:", void, .{clip});
    }
};
/// The scroll view retains its document. Both handles borrow the resulting hierarchy.
pub fn scroll(parent: View, document: View, options: anytype) Scroll {
    const p = properties(Scroll.Properties, options, &.{});
    const value = n.scroll(parent.handle, p.frame, document.handle, p.axis == .vertical or p.axis == .both);
    send(value, "setHasHorizontalScroller:", void, .{p.axis == .horizontal or p.axis == .both});
    return .{ .node = .{ .handle = value } };
}
pub const Image = struct {
    node: View,
    pub const Properties = struct { symbol: []const u8 = "", frame: Rect = .{}, point_size: ?f64 = null };
    pub fn setSymbol(self: Image, symbol: []const u8) void {
        const value = send(o.cls("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:", Id, .{ str(symbol), @as(Id, null) });
        send(self.node.handle, "setImage:", void, .{value});
    }
    pub fn view(self: Image) View {
        return self.node;
    }
};

/// Escape hatch for native window/WebKit integration. The caller vouches for class and lifetime.
/// Application control construction should use the typed constructors instead.
pub const native = struct {
    /// Typed properties and scoped handlers for an application NSButton subclass.
    pub fn button(scope: *Scope, parent: View, class: [:0]const u8, options: anytype) Button {
        return scope.buttonClass(parent, class, options);
    }
    pub fn view(value: Id) View {
        return .{ .handle = value orelse @panic("Expected a live native view") };
    }
    pub fn textField(value: Id) TextField {
        return .{ .node = view(value) };
    }
    pub fn label(value: Id) Label {
        return .{ .node = view(value) };
    }
    pub fn id(value: anytype) Id {
        if (@TypeOf(value) == View) return value.handle;
        return value.view().handle;
    }
};

// Concrete property records supply defaults and coercions; reflection only removes event fields.
// Unknown properties are never silently ignored.
fn properties(comptime T: type, options: anytype, comptime events: []const []const u8) T {
    var result: T = .{};
    inline for (comptime std.meta.fieldNames(@TypeOf(options))) |field_name| {
        if (comptime @hasField(T, field_name)) {
            @field(result, field_name) = @field(options, field_name);
        } else {
            const event = comptime blk: {
                for (events) |name| if (std.mem.eql(u8, name, field_name)) break :blk true;
                break :blk false;
            };
            if (!event) @compileError("unknown UI property '" ++ field_name ++ "' for " ++ @typeName(T));
        }
    }
    return result;
}
fn font(value: Id, size: f64) void {
    send(value, "setFont:", void, .{send(o.cls("NSFont"), "systemFontOfSize:", Id, .{size})});
}
fn attach(parent: View, value: Id, owned: bool) View {
    n.add(parent.handle, value);
    if (owned) o.release(value);
    return .{ .handle = value };
}

pub fn label(parent: View, options: anytype) Label {
    const p = properties(Label.Properties, options, &.{});
    const value = n.label(parent.handle, p.text, p.frame, p.font_size, p.color == .secondary);
    if (p.monospaced or p.weight != .regular) {
        const weight: f64 = if (p.weight == .medium) 0.23 else 0;
        const face = if (p.monospaced) send(o.cls("NSFont"), "monospacedSystemFontOfSize:weight:", Id, .{ p.font_size, weight }) else send(o.cls("NSFont"), "systemFontOfSize:weight:", Id, .{ p.font_size, weight });
        send(value, "setFont:", void, .{face});
    }
    send(value, "setAlignment:", void, .{@backingInt(p.alignment)});
    const result = Label{ .node = .{ .handle = value } };
    result.setColor(p.color);
    return result;
}
pub fn image(parent: View, options: anytype) Image {
    const p = properties(Image.Properties, options, &.{});
    const value = n.icon(parent.handle, p.symbol, p.frame);
    if (p.point_size) |size| {
        const configuration = send(o.cls("NSImageSymbolConfiguration"), "configurationWithPointSize:weight:", Id, .{ size, @as(f64, 0) });
        send(value, "setSymbolConfiguration:", void, .{configuration});
    }
    return .{ .node = .{ .handle = value } };
}
pub fn progress(parent: View, options: anytype) Progress {
    const p = properties(Progress.Properties, options, &.{});
    const value = n.view("NSProgressIndicator", p.frame);
    send(value, "setIndeterminate:", void, .{p.indeterminate});
    send(value, "setMinValue:", void, .{@as(f64, 0)});
    send(value, "setMaxValue:", void, .{@as(f64, 1)});
    const result = Progress{ .node = attach(parent, value, true) };
    result.setFraction(p.fraction);
    return result;
}

/// Own one scope per controller. Cancel before destroying the controller/model.
/// Handles borrow the native hierarchy; contexts/pointers inside payloads must outlive the scope.
/// Native controls own copied callback payloads, released on cancellation or control destruction.
/// Scope is an owning resource: do not copy it or call deinit twice.
pub const Scope = struct {
    handle: Id,
    pub fn init() Scope {
        register();
        return .{ .handle = origami_ui_scope_create() };
    }
    pub fn cancel(self: *Scope) void {
        if (self.handle != null) origami_ui_scope_cancel(self.handle);
    }
    pub fn deinit(self: *Scope) void {
        if (self.handle != null) origami_ui_scope_release(self.handle);
        self.handle = null;
    }
    pub fn button(self: *Scope, parent: View, options: anytype) Button {
        return self.buttonClass(parent, "OrigamiButton", options);
    }
    fn buttonClass(self: *Scope, parent: View, class: [:0]const u8, options: anytype) Button {
        const p = properties(Button.Properties, options, &.{"on_click"});
        const value = send(o.cls(class), "buttonWithTitle:target:action:", Id, .{ str(p.title), @as(Id, null), @as(?o.Sel, null) });
        n.frame(value, p.frame);
        send(value, "setTag:", void, .{p.tag});
        send(value, "setBordered:", void, .{p.bordered});
        send(value, "setEnabled:", void, .{p.enabled});
        send(value, "setAlignment:", void, .{@backingInt(p.alignment)});
        send(value, "setKeyEquivalent:", void, .{str(p.key)});
        font(value, p.font_size);
        if (p.accessibility_label) |text| send(value, "setAccessibilityLabel:", void, .{str(text)});
        if (p.tooltip) |text| send(value, "setToolTip:", void, .{str(text)});
        if (p.identifier) |text| send(value, "setIdentifier:", void, .{str(text)});
        bindOption(self, value, options, "on_click", Button, .click, 0);
        return .{ .node = attach(parent, value, false) };
    }
    pub fn textField(self: *Scope, parent: View, options: anytype) TextField {
        const p = properties(TextField.Properties, options, &.{ "on_change", "on_command" });
        const value = n.field(parent.handle, p.placeholder, p.frame, null);
        send(value, "setBordered:", void, .{p.bordered});
        send(value, "setDrawsBackground:", void, .{p.draws_background});
        send(value, "setStringValue:", void, .{str(p.text)});
        if (p.font_size) |size| font(value, size);
        if (p.accessibility_label) |text| send(value, "setAccessibilityLabel:", void, .{str(text)});
        bindOption(self, value, options, "on_change", TextField, .change, 1);
        bindOption(self, value, options, "on_command", TextField, .command, 2);
        return .{ .node = .{ .handle = value } };
    }
    pub fn checkbox(self: *Scope, parent: View, options: anytype) Checkbox {
        const p = properties(Checkbox.Properties, options, &.{"on_change"});
        const value = send(o.cls("NSButton"), "checkboxWithTitle:target:action:", Id, .{ str(p.title), @as(Id, null), @as(?o.Sel, null) });
        n.frame(value, p.frame);
        send(value, "setEnabled:", void, .{p.enabled});
        const result = Checkbox{ .node = attach(parent, value, false) };
        result.setChecked(p.checked);
        bindOption(self, value, options, "on_change", Checkbox, .change, 0);
        return result;
    }
    pub fn picker(self: *Scope, parent: View, options: anytype) Picker {
        const p = properties(Picker.Properties, options, &.{"on_change"});
        const value = send(send(o.cls("NSPopUpButton"), "alloc", Id, .{}), "initWithFrame:pullsDown:", Id, .{ p.frame, false });
        send(value, "setIdentifier:", void, .{str(p.identifier)});
        send(value, "setTag:", void, .{p.tag});
        if (p.accessibility_label) |text| send(value, "setAccessibilityLabel:", void, .{str(text)});
        bindOption(self, value, options, "on_change", Picker, .change, 0);
        return .{ .node = attach(parent, value, true) };
    }
};
const Event = enum { click, change, command };
fn Handler(comptime Control: type, comptime Context: type, comptime event: Event, comptime callback: anytype) type {
    const Expected = if (event == .command) *const fn (Context, Control, Command) bool else *const fn (Context, Control) void;
    const checked: Expected = callback;
    return struct {
        pub const Sender = Control;
        pub const event_kind = event;
        context: Context,
        fn invoke(raw: *anyopaque, sender: Id, command: usize) callconv(.c) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            const control = Control{ .node = .{ .handle = sender } };
            if (event == .command) return checked(self.context, control, @fromBackingInt(command));
            checked(self.context, control);
            return false;
        }
        fn destroy(raw: *anyopaque) callconv(.c) void {
            allocator.destroy(@as(*@This(), @ptrCast(@alignCast(raw))));
        }
        fn bind(self: @This(), scope: *Scope, value: Id, slot: c_uint) void {
            const handle = scope.handle orelse @panic("UI callback scope has been destroyed");
            const owned = allocator.create(@This()) catch @panic("Cannot allocate UI callback");
            owned.* = self;
            origami_ui_bind(value, slot, handle, owned, invoke, destroy);
        }
    };
}
fn bindOption(scope: *Scope, value: Id, options: anytype, comptime name: []const u8, comptime Control: type, comptime event: Event, slot: c_uint) void {
    if (@hasField(@TypeOf(options), name)) {
        const handler = @field(options, name);
        const H = @TypeOf(handler);
        switch (@typeInfo(H)) {
            .@"struct" => {},
            else => @compileError("UI event requires a typed handler created with onClick, onChange, or onCommand"),
        }
        if (comptime !@hasDecl(H, "Sender") or !@hasDecl(H, "event_kind")) @compileError("UI event requires a typed handler created with onClick, onChange, or onCommand");
        if (comptime H.Sender != Control or H.event_kind != event) @compileError("UI handler does not match this control/event");
        handler.bind(scope, value, slot);
    }
}
pub fn onClick(context: anytype, comptime callback: anytype) Handler(Button, @TypeOf(context), .click, callback) {
    return .{ .context = context };
}
pub fn onChange(comptime Control: type, context: anytype, comptime callback: anytype) Handler(Control, @TypeOf(context), .change, callback) {
    if (Control != TextField and Control != Picker and Control != Checkbox) @compileError("onChange requires TextField, Picker, or Checkbox");
    return .{ .context = context };
}
pub fn onCommand(context: anytype, comptime callback: anytype) Handler(TextField, @TypeOf(context), .command, callback) {
    return .{ .context = context };
}

pub fn register() void {
    const Impl = struct {
        fn flipped(_: Id, _: o.Sel) callconv(.c) bool {
            return true;
        }
        fn noHit(_: Id, _: o.Sel, _: o.Point) callconv(.c) Id {
            return null;
        }
    };
    inline for (.{ .{ "NSButton", "OrigamiButton" }, .{ "NSView", "OrigamiView" } }) |entry| {
        if (o.objc_getClass(entry[1]) == null) {
            const cls = o.objc_allocateClassPair(o.cls(entry[0]), entry[1], 0);
            o.method(cls, "isFlipped", &Impl.flipped, "B@:");
            o.objc_registerClassPair(cls);
        }
    }
    if (o.objc_getClass("OrigamiDecoration") == null) {
        const cls = o.objc_allocateClassPair(o.cls("NSView"), "OrigamiDecoration", 0);
        o.method(cls, "isFlipped", &Impl.flipped, "B@:");
        o.method(cls, "hitTest:", &Impl.noHit, "@@:{CGPoint=dd}");
        o.objc_registerClassPair(cls);
    }
    if (o.objc_getClass("NSGlassEffectView")) |glass| {
        if (o.objc_getClass("OrigamiGlassBackdrop") == null) {
            const cls = o.objc_allocateClassPair(glass, "OrigamiGlassBackdrop", 0);
            o.method(cls, "hitTest:", &Impl.noHit, "@@:{CGPoint=dd}");
            o.objc_registerClassPair(cls);
        }
    }
}
pub const layout = @import("ui_layout.zig");
