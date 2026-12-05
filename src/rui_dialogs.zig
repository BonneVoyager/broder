//! Broder's native Notice and Website Message/Confirm/Permission dialogs built on `rui`.
const std = @import("std");
const rui = @import("rui");
const rui_host = @import("rui_host.zig");
const o = @import("objc.zig");
const app = @import("app.zig");

const alloc = std.heap.c_allocator;

pub const DialogView = struct {
    host: rui_host.Host,
    accept_title: []const u8,
    accept_action: rui.Action,
    cancel_title: ?[]const u8 = null,
    cancel_action: ?rui.Action = null,
    block_action: ?rui.Action = null,

    pub fn view(self: *const DialogView) o.Id {
        return self.host.view();
    }

    pub fn setFrame(self: *const DialogView, frame: o.Rect) void {
        self.host.setFrame(frame);
    }

    pub fn deinit(self: *DialogView) void {
        self.host.deinit();
    }

    pub fn trigger(self: *DialogView, title: []const u8) bool {
        if (std.mem.eql(u8, title, self.accept_title)) {
            self.host.runtime.dispatch(self.accept_action.id, "");
            return true;
        }
        if (self.cancel_title) |cancel_title| {
            if (std.mem.eql(u8, title, cancel_title)) {
                if (self.cancel_action) |act| {
                    self.host.runtime.dispatch(act.id, "");
                    return true;
                }
            }
        }
        if (std.mem.eql(u8, title, "Block")) {
            if (self.block_action) |act| {
                self.host.runtime.dispatch(act.id, "");
                return true;
            }
        }
        return false;
    }
};

pub fn createNotice(window: *app.Window, title: []const u8, message: []const u8) !DialogView {
    const runtime = try rui.Runtime.create(alloc);
    errdefer runtime.destroy();

    const scope = runtime.rootScope();
    const accept_action = try scope.action(window, onAccept);
    const root = try rui.Column(scope, .{
        .spacing = 12,
        .alignment = .leading,
        .padding = 24,
        .max_width = rui.infinity,
        .max_height = rui.infinity,
    }, .{
        try rui.Text(scope, .{
            .text = title,
            .font_size = 20,
            .weight = .semibold,
        }),
        try rui.Text(scope, .{
            .text = message,
            .font_size = 13,
            .color = .secondary,
        }),
        try rui.Spacer(scope),
        try rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
            try rui.Spacer(scope),
            try rui.Button(scope, .{
                .text = "OK",
                .style = .prominent,
                .on_click = accept_action,
            }),
        }),
    });
    try runtime.setRoot(root);
    return .{
        .host = rui_host.Host.init(runtime),
        .accept_title = "OK",
        .accept_action = accept_action,
    };
}

pub const WebDialogKind = enum { alert, confirm, permission };

pub fn createWebDialog(
    window: *app.Window,
    kind: WebDialogKind,
    message: []const u8,
    origin: []const u8,
) !DialogView {
    const runtime = try rui.Runtime.create(alloc);
    errdefer runtime.destroy();

    const scope = runtime.rootScope();
    const is_permission = kind == .permission;
    const has_cancel = kind != .alert;
    const accept_title = if (is_permission) "Allow" else "OK";
    const cancel_title: ?[]const u8 = if (has_cancel) (if (is_permission) "Not Now" else "Cancel") else null;

    const accept_action = try scope.action(window, onAccept);
    const cancel_action: ?rui.Action = if (has_cancel) try scope.action(window, onCancel) else null;
    const block_action: ?rui.Action = if (is_permission) try scope.action(window, onBlock) else null;

    const root = try rui.Column(scope, .{
        .spacing = 12,
        .alignment = .leading,
        .padding = 24,
        .max_width = rui.infinity,
        .max_height = rui.infinity,
    }, .{
        try rui.Text(scope, .{
            .text = if (is_permission) "Website Permission" else "Website Message",
            .font_size = 20,
            .weight = .semibold,
        }),
        try rui.Text(scope, .{
            .text = message,
            .font_size = 14,
        }),
        try rui.Spacer(scope),
        try rui.Text(scope, .{
            .text = origin,
            .font_size = 11,
            .color = .secondary,
            .line_limit = 1,
        }),
        try rui.Row(scope, .{ .spacing = 10, .alignment = .center }, .{
            try rui.If(scope, is_permission, .{
                .then = try rui.Button(scope, .{
                    .text = "Block",
                    .color = .destructive,
                    .style = .bordered,
                    .on_click = block_action orelse accept_action,
                }),
            }),
            try rui.Spacer(scope),
            try rui.If(scope, has_cancel, .{
                .then = try rui.Button(scope, .{
                    .text = cancel_title orelse "Cancel",
                    .style = .bordered,
                    .on_click = cancel_action orelse accept_action,
                }),
            }),
            try rui.Button(scope, .{
                .text = accept_title,
                .style = .prominent,
                .on_click = accept_action,
            }),
        }),
    });
    try runtime.setRoot(root);
    return .{
        .host = rui_host.Host.init(runtime),
        .accept_title = accept_title,
        .accept_action = accept_action,
        .cancel_title = cancel_title,
        .cancel_action = cancel_action,
        .block_action = block_action,
    };
}

fn onAccept(window: *app.Window) void {
    window.finishDialog(true);
}

fn onCancel(window: *app.Window) void {
    window.finishDialog(false);
}

fn onBlock(window: *app.Window) void {
    app.blockPermissionDialog(window);
}
