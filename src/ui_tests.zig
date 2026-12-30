const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
const send = o.send;
const Id = o.Id;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

const Fixture = struct {
    pool: Id,
    root: ui.View,
    scope: ui.Scope,
    fn init() Fixture {
        const pool = o.pool();
        _ = send(o.cls("NSApplication"), "sharedApplication", Id, .{});
        ui.register();
        return .{ .pool = pool, .root = ui.native.view(n.view("OrigamiView", o.rect(0, 0, 400, 300))), .scope = ui.Scope.init() };
    }
    fn deinit(self: *Fixture) void {
        self.scope.deinit();
        o.release(ui.native.id(self.root));
        o.release(self.pool);
    }
};
const Model = struct {
    clicks: usize = 0,
    changes: usize = 0,
    commands: usize = 0,
    last: ?ui.Command = null,
    checked: bool = false,
    selected: ?isize = null,
    fn click(self: *Model, _: ui.Button) void {
        self.clicks += 1;
    }
    fn change(self: *Model, _: ui.TextField) void {
        self.changes += 1;
    }
    fn command(self: *Model, _: ui.TextField, key: ui.Command) bool {
        self.commands += 1;
        self.last = key;
        return key != .complete;
    }
    fn check(self: *Model, sender: ui.Checkbox) void {
        self.checked = sender.checked();
        self.changes += 1;
    }
    fn select(self: *Model, sender: ui.Picker) void {
        self.selected = sender.selection();
        self.changes += 1;
    }
};
fn action(control: anytype) void {
    const value = ui.native.id(control);
    _ = send(value, "sendAction:to:", bool, .{ send(value, "action", o.Sel, .{}), send(value, "target", Id, .{}) });
}
fn command(field: ui.TextField, editor: Id, selector: [*:0]const u8) bool {
    return send(send(ui.native.id(field), "delegate", Id, .{}), "control:textView:doCommandBySelector:", bool, .{ ui.native.id(field), editor, o.sel(selector) });
}

test "typed controls preserve native properties and dispatch to their own context" {
    var f = Fixture.init();
    defer f.deinit();
    var first = Model{};
    var second = Model{};
    const b = f.scope.button(f.root, .{ .title = "Open", .frame = o.rect(10, 20, 80, 30), .enabled = false, .alignment = .left, .accessibility_label = "Open document", .identifier = "open", .on_click = ui.onClick(&first, Model.click) });
    const other = f.scope.button(f.root, .{ .on_click = ui.onClick(&second, Model.click) });
    try equal(o.rect(10, 20, 80, 30), b.view().frame());
    try expect(!send(ui.native.id(b), "isEnabled", bool, .{}));
    try std.testing.expectEqualStrings("Open document", o.text(send(ui.native.id(b), "accessibilityLabel", Id, .{})));
    try std.testing.expectEqualStrings("open", b.identifier());
    b.click();
    try equal(@as(usize, 0), first.clicks);
    b.setEnabled(true);
    b.click();
    other.click();
    b.click();
    try equal(@as(usize, 2), first.clicks);
    try equal(@as(usize, 1), second.clicks);
    b.setTitle("Save");
    try std.testing.expectEqualStrings("Save", o.text(send(ui.native.id(b), "title", Id, .{})));
    const check = f.scope.checkbox(f.root, .{ .checked = true, .on_change = ui.onChange(ui.Checkbox, &first, Model.check) });
    try expect(check.checked());
    check.setChecked(false);
    try equal(@as(usize, 0), first.changes);
    action(check);
    try expect(!first.checked);
    try equal(@as(usize, 1), first.changes);
    const picker = f.scope.picker(f.root, .{ .on_change = ui.onChange(ui.Picker, &first, Model.select) });
    picker.add("Small", 75);
    picker.add("Large", 125);
    try expect(picker.select(125));
    try equal(@as(?isize, 125), picker.selection());
    action(picker);
    try equal(@as(?isize, 125), first.selected);
    try expect(!picker.select(900));
    const progress = ui.progress(f.root, .{ .fraction = 0.4 });
    try equal(@as(f64, 0.4), send(ui.native.id(progress), "doubleValue", f64, .{}));
    progress.setFraction(2);
    try equal(@as(f64, 1), send(ui.native.id(progress), "doubleValue", f64, .{}));
    const label = ui.label(f.root, .{ .text = "Before" });
    label.setText("After");
    try std.testing.expectEqualStrings("After", o.text(send(ui.native.id(label), "stringValue", Id, .{})));
    const document = n.view("OrigamiView", o.rect(0, 0, 800, 600));
    defer o.release(document);
    const scroll = ui.scroll(f.root, ui.native.view(document), .{ .frame = o.rect(0, 0, 200, 100), .axis = .both });
    try expect(send(ui.native.id(scroll), "documentView", Id, .{}) == document);
    try expect(send(ui.native.id(scroll), "hasVerticalScroller", bool, .{}));
    try expect(send(ui.native.id(scroll), "hasHorizontalScroller", bool, .{}));
}

test "text changes are explicit and keyboard dispatch respects input method composition" {
    var f = Fixture.init();
    defer f.deinit();
    var model = Model{};
    const field = f.scope.textField(f.root, .{ .text = "Initial", .on_change = ui.onChange(ui.TextField, &model, Model.change), .on_command = ui.onCommand(&model, Model.command) });
    field.setText("Updated");
    try std.testing.expectEqualStrings("Updated", field.text());
    try equal(@as(usize, 0), model.changes);
    const delegate = send(ui.native.id(field), "delegate", Id, .{});
    const notification = send(o.cls("NSNotification"), "notificationWithName:object:", Id, .{ o.string("NSControlTextDidChangeNotification"), ui.native.id(field) });
    send(delegate, "controlTextDidChange:", void, .{notification});
    try equal(@as(usize, 1), model.changes);
    const editor = n.view("NSTextView", o.rect(0, 0, 200, 30));
    defer o.release(editor);
    inline for (.{ .{ "cancelOperation:", ui.Command.cancel }, .{ "insertNewline:", ui.Command.submit }, .{ "moveUp:", ui.Command.up }, .{ "moveDown:", ui.Command.down }, .{ "insertTab:", ui.Command.complete }, .{ "deleteBackward:", ui.Command.delete_backward } }) |entry| {
        try equal(entry[1] != .complete, command(field, editor, entry[0]));
        try equal(@as(?ui.Command, entry[1]), model.last);
    }
    try expect(!command(field, editor, "deleteForward:"));
    try equal(@as(usize, 6), model.commands);
    send(editor, "setMarkedText:selectedRange:replacementRange:", void, .{ o.string("あ"), o.Range{ .location = 1, .length = 0 }, o.Range{ .location = std.math.maxInt(usize), .length = 0 } });
    try expect(send(editor, "hasMarkedText", bool, .{}));
    try expect(!command(field, editor, "insertNewline:"));
    try equal(@as(usize, 6), model.commands);
    f.scope.cancel();
    send(delegate, "controlTextDidChange:", void, .{notification});
    send(editor, "unmarkText", void, .{});
    try expect(!command(field, editor, "insertNewline:"));
    try equal(@as(usize, 1), model.changes);
}

test "callback payload survives removing its sender and cancelled scopes reject retained controls" {
    var f = Fixture.init();
    defer f.deinit();
    var count: usize = 0;
    const Context = struct {
        root: ui.View,
        count: *usize,
        delta: usize,
        fn clicked(self: @This(), sender: ui.Button) void {
            self.root.clear(); // Last hierarchy reference and target association can disappear here.
            sender.setTitle("Still alive");
            self.count.* += self.delta;
        }
    };
    var context = Context{ .root = f.root, .count = &count, .delta = 7 };
    const creation_pool = o.pool();
    const button = f.scope.button(f.root, .{ .on_click = ui.onClick(context, Context.clicked) });
    o.release(creation_pool); // No convenience-constructor autorelease keeps the sender alive.
    context.delta = 99;
    button.click();
    try equal(@as(usize, 7), count);
    try equal(@as(usize, 0), send(send(ui.native.id(f.root), "subviews", Id, .{}), "count", usize, .{}));
    var model = Model{};
    const retained = f.scope.button(f.root, .{ .on_click = ui.onClick(&model, Model.click) });
    _ = o.retain(ui.native.id(retained));
    defer o.release(ui.native.id(retained));
    f.root.clear();
    f.scope.deinit();
    retained.click(); // Control can outlive its window/controller without calling its model.
    try equal(@as(usize, 0), model.clicks);
}

test "row column and overlay layout resize predictably and reject invalid updates atomically" {
    var f = Fixture.init();
    defer f.deinit();
    const row = ui.layout.row(f.root, .{ .frame = o.rect(0, 0, 300, 60), .gap = 10, .padding = .{ .left = 10, .right = 10 }, .alignment = .center });
    const a = ui.label(row.view(), .{ .text = "Fixed" });
    const b = ui.label(row.view(), .{ .text = "Flexible" });
    const children = [_]ui.layout.Child{ .{ .view = a.view(), .length = .{ .fixed = 80 }, .cross = 20 }, .{ .view = b.view(), .length = .{ .flex = 1 }, .cross = 40 } };
    try row.arrange(&children);
    try equal(o.rect(10, 20, 80, 20), a.view().frame());
    try equal(o.rect(100, 10, 190, 40), b.view().frame());
    row.view().setFrame(o.rect(0, 0, 400, 60));
    try row.arrange(&children);
    try equal(o.rect(100, 10, 290, 40), b.view().frame());
    const before = a.view().frame();
    try std.testing.expectError(error.InvalidGeometry, row.arrange(&.{ children[0], .{ .view = b.view(), .length = .{ .flex = 0 } } }));
    try equal(before, a.view().frame());
    try std.testing.expectError(error.InvalidGeometry, row.arrange(&.{.{ .view = a.view(), .length = .{ .fixed = std.math.nan(f64) } }}));
    row.view().setFrame(o.rect(0, 0, 30, 60));
    try std.testing.expectError(error.InsufficientSpace, row.arrange(&children));
    try equal(before, a.view().frame());
    const column = ui.layout.column(f.root, .{ .frame = o.rect(0, 0, 90, 100), .gap = 10 });
    try column.arrange(&.{ .{ .view = a.view(), .length = .{ .fixed = 30 } }, .{ .view = b.view(), .length = .{ .flex = 1 } } });
    try equal(o.rect(0, 0, 90, 30), a.view().frame());
    try equal(o.rect(0, 40, 90, 60), b.view().frame());
    const overlay = ui.layout.overlay(f.root, .{ .frame = o.rect(0, 0, 200, 100) });
    try overlay.arrange(&.{ .{ .view = a.view() }, .{ .view = b.view(), .inset = .{ .left = 10, .right = 20, .top = 5, .bottom = 15 } } });
    try equal(o.rect(0, 0, 200, 100), a.view().frame());
    try equal(o.rect(10, 5, 170, 80), b.view().frame());
    try std.testing.expectError(error.InsufficientSpace, overlay.arrange(&.{.{ .view = b.view(), .inset = .{ .left = 201 } }}));
    try equal(o.rect(10, 5, 170, 80), b.view().frame());
}

test "scope cancellation inside a callback defers payload destruction until return" {
    var f = Fixture.init();
    defer f.deinit();
    var calls: usize = 0;
    const Context = struct {
        scope: *ui.Scope,
        root: ui.View,
        calls: *usize,
        fn click(self: @This(), sender: ui.Button) void {
            self.scope.deinit();
            self.root.clear();
            sender.setTitle("Finishing callback");
            self.calls.* += 1;
        }
    };
    const creation_pool = o.pool();
    const button = f.scope.button(f.root, .{ .on_click = ui.onClick(Context{ .scope = &f.scope, .root = f.root, .calls = &calls }, Context.click) });
    o.release(creation_pool);
    button.click();
    try equal(@as(usize, 1), calls);
}
