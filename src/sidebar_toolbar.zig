//! Fixed navigation controls above the vertical tab scroller.
const std = @import("std");
const app = @import("app.zig");
const urls = @import("address.zig");
const ui = @import("ui.zig");
const native = @import("ui_native.zig");
const o = @import("objc.zig");
const send = o.send;
const str = o.string;
const id = ui.native.id;

const button_width = 28;
const address_height = 34;
const reload_y = (address_height - button_width) / 2;
pub const navigation_width = 2 * button_width;

fn click(w: *app.Window, button: ui.Button) void {
    app.perform(w, @fromBackingInt(@intCast(button.tag()))) catch |err| app.report(err);
}

// Keep the command, symbol, and VoiceOver label in sync on the same button.
fn setCommand(button: ui.Button, action: app.Action) void {
    const title, const symbol = switch (action) {
        .back => .{ "Back", "chevron.left" },
        .forward => .{ "Forward", "chevron.right" },
        .reload => .{ "Reload", "arrow.clockwise" },
        .stop => .{ "Stop Loading", "xmark" },
        else => unreachable,
    };
    const image = send(o.cls("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:", o.Id, .{ str(symbol), str(title) });
    send(id(button), "setImage:", void, .{image});
    send(id(button), "setTag:", void, .{@backingInt(action)});
    send(id(button), "setToolTip:", void, .{str(title)});
    button.setAccessibilityLabel(title);
}

fn iconButton(w: *app.Window, parent: ui.View, action: app.Action, x: f64, y: f64) ui.Button {
    const button = ui.native.button(&w.ui_scope, parent, "OrigamiUIHoverButton", .{
        .frame = o.rect(x, y, button_width, button_width),
        .on_click = ui.onClick(w, click),
    });
    setCommand(button, action);
    const config = send(o.cls("NSImageSymbolConfiguration"), "configurationWithPointSize:weight:", o.Id, .{ @as(f64, if (action == .reload) 13 else 15), @as(f64, 0.23) });
    send(id(button), "setImagePosition:", void, .{@as(usize, 1)});
    send(id(button), "setSymbolConfiguration:", void, .{config});
    send(id(button), "setContentTintColor:", void, .{native.color("labelColor")});
    // AppKit's toolbar bezel shifts the symbol and uses the system accent
    // on hover. Give the icon and the neutral hover surface one center.
    const hover = native.view("OrigamiDecoration", o.rect(2, 2, button_width - 4, button_width - 4));
    defer o.release(hover);
    native.background(hover, native.alpha(native.color("labelColor"), 0.10), 7);
    native.add(id(button), hover);
    send(hover, "setHidden:", void, .{true});
    send(id(button), "setHoverBackground:", void, .{hover});
    return button;
}

pub const Toolbar = struct {
    root: ui.View,
    back: ui.Button,
    forward: ui.Button,
    bar: ui.View,
    address: ui.Button,
    label: ui.Label,
    glyph: ui.Image,
    reload: ui.Button,

    pub fn init(w: *app.Window) Toolbar {
        // Keep the header behind the window's overlays, even when enabled
        // while a palette is already open.
        const root = native.view("OrigamiView", .{});
        native.addBelow(w.root, root, w.strip);
        defer o.release(root);
        const bar = native.view("OrigamiSidebarAddress", .{});
        native.add(root, bar);
        defer o.release(bar);
        const glyph = ui.image(app.v(bar), .{ .symbol = "magnifyingglass", .point_size = 13, .frame = o.rect(10, 9, 16, 16) });
        send(id(glyph), "setContentTintColor:", void, .{native.color("secondaryLabelColor")});
        const label = ui.label(app.v(bar), .{ .font_size = 13 });
        send(id(label), "setAccessibilityElement:", void, .{false});
        send(id(glyph), "setAccessibilityElement:", void, .{false});
        const address = w.ui_scope.button(app.v(bar), .{
            .accessibility_label = "Address Bar",
            .tooltip = "Open Location (⌘L)",
            .tag = @backingInt(app.Action.address),
            .on_click = ui.onClick(w, click),
        });
        return .{
            .root = app.v(root),
            .back = iconButton(w, app.v(root), .back, 82, 6),
            .forward = iconButton(w, app.v(root), .forward, 82 + button_width, 6),
            .bar = app.v(bar),
            .address = address,
            .label = label,
            .glyph = glyph,
            .reload = iconButton(w, app.v(bar), .reload, 0, reload_y),
        };
    }

    /// The bar stays pinned even when the selected tab scrolls out of view.
    pub fn layout(self: Toolbar, w: *app.Window, width: f64, top: f64) f64 {
        self.back.view().setHidden(!w.navigation_buttons);
        self.forward.view().setHidden(!w.navigation_buttons);
        self.bar.setHidden(!w.address_bar);
        const bottom = top + if (w.address_bar) @as(f64, address_height + 6) else 0;
        self.root.setFrame(o.rect(0, 0, app.content_inset + width, bottom));
        if (w.address_bar) {
            const bar_width = width - 8;
            self.bar.setFrame(o.rect(app.content_inset + 3, top + 1, bar_width, address_height));
            const right = bar_width - 3 - button_width;
            const field_width = if (w.reload_button) right else bar_width;
            self.address.view().setFrame(o.rect(0, 0, field_width, address_height));
            self.layoutLabel(field_width);
            self.reload.view().setHidden(!w.reload_button);
            self.reload.view().setFrame(o.rect(right, reload_y, button_width, button_width));
        }
        return bottom;
    }

    fn layoutLabel(self: Toolbar, field_width: f64) void {
        const left: f64 = if (send(id(self.glyph), "isHidden", bool, .{})) 10 else 31;
        self.label.view().setFrame(o.rect(left, 8, @max(0, field_width - left - 5), 18));
    }

    pub fn update(self: Toolbar, tab: ?*app.Tab) void {
        const web = if (tab) |t| t.web else null;
        self.back.setEnabled(send(web, "canGoBack", bool, .{}));
        self.forward.setEnabled(send(web, "canGoForward", bool, .{}));
        const raw = if (tab) |t| o.text(t.url) else "";
        const loading = send(web, "isLoading", bool, .{});
        const action: app.Action = if (loading) .stop else .reload;
        if (self.reload.tag() != @backingInt(action)) setCommand(self.reload, action);
        self.reload.setEnabled(loading or (web != null and raw.len != 0));

        // Clicking the compact origin opens the full, editable address in
        // Open Location, sharing its suggestions and keyboard behavior.
        const empty = raw.len == 0;
        const internal = tab != null and tab.?.kind != .web;
        const url = if (empty or internal) null else urls.url(raw);
        const file = send(url, "isFileURL", bool, .{});
        const symbol: ?[]const u8 = if (internal) "paperplane" else if (empty) "magnifyingglass" else if (file) "doc" else null;
        const text = if (internal)
            (if (empty) tab.?.kind.title() else std.mem.trimEnd(u8, raw, "/"))
        else if (empty)
            "Search or enter address"
        else if (urls.origin(url)) |origin| blk: {
            const value = o.text(origin);
            break :blk value[std.mem.indexOf(u8, value, "://").? + 3 ..];
        } else if (file)
            o.text(send(url, "lastPathComponent", o.Id, .{}))
        else
            raw;
        const visibility_changed = send(id(self.glyph), "isHidden", bool, .{}) != (symbol == null);
        if (visibility_changed) {
            self.glyph.view().setHidden(symbol == null);
            self.layoutLabel(self.address.view().frame().size.width);
        }
        if (visibility_changed or !std.mem.eql(u8, self.label.text(), text)) {
            // Keep the domain suffix visible, even in a narrow sidebar.
            send(id(self.label), "setLineBreakMode:", void, .{@as(usize, if (empty) 4 else 5)});
            self.label.setText(text);
            self.label.setColor(if (empty and !internal) .secondary else .primary);
            if (symbol) |name| self.glyph.setSymbol(name);
            send(id(self.address), "setAccessibilityValue:", void, .{str(text)});
        }
    }
};
