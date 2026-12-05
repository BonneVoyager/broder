//! Broder's native Downloads page built on `rui` and hosted via `rui_host.Host`.
const std = @import("std");
const rui = @import("rui");
const rui_host = @import("rui_host.zig");
const o = @import("objc.zig");
const a = @import("address.zig");
const app = @import("app.zig");

const Id = o.Id;
const send = o.send;
const alloc = std.heap.c_allocator;

const InitialRow = struct {
    name: []const u8,
    status_text: []const u8,
    host_text: []const u8,
    is_downloading: bool,
    is_completed: bool,
    can_open: bool,
    can_retry: bool,
    indeterminate: bool,
    fraction: f64,
};

const DownloadRow = struct {
    id: []u8,
    initial: InitialRow,
    name: ?rui.Signal([]const u8) = null,
    status_text: ?rui.Signal([]const u8) = null,
    host_text: ?rui.Signal([]const u8) = null,
    is_downloading: ?rui.Signal(bool) = null,
    is_completed: ?rui.Signal(bool) = null,
    can_open: ?rui.Signal(bool) = null,
    can_retry: ?rui.Signal(bool) = null,
    indeterminate: ?rui.Signal(bool) = null,
    fraction: ?rui.Signal(f64) = null,
    cancel_action: ?rui.Action = null,
    open_action: ?rui.Action = null,
    reveal_action: ?rui.Action = null,
    retry_action: ?rui.Action = null,
    remove_action: ?rui.Action = null,
};

const RowActionCtx = struct {
    page: *DownloadsPage,
    key: u64,
};

pub const ProgressSnapshot = struct {
    fraction: f64,
    indeterminate: bool,
    label: []const u8,
};

pub const ButtonKind = enum {
    show_folder,
    clear_finished,
    cancel,
    open,
    reveal,
    retry,
    remove,
};

pub const DownloadsPage = struct {
    window: *app.Window,
    host: rui_host.Host,

    directory: rui.Signal([]const u8),
    empty_hint: rui.Signal([]const u8),
    rows: rui.List(DownloadRow),
    has_rows: rui.Computed(bool),

    show_folder_action: rui.Action,
    clear_finished_action: rui.Action,

    pub fn create(window: *app.Window) !*DownloadsPage {
        const runtime = try rui.Runtime.create(alloc);
        errdefer runtime.destroy();

        const self = try alloc.create(DownloadsPage);
        errdefer alloc.destroy(self);

        const scope = runtime.rootScope();
        const hint = if (window.mode == .private)
            "Files remain on disk after private browsing ends."
        else
            "Files you download will appear here.";

        self.* = .{
            .window = window,
            .host = undefined,
            .directory = try scope.signal([]const u8, "~/Downloads"),
            .empty_hint = try scope.signal([]const u8, hint),
            .rows = try rui.List(DownloadRow).init(scope),
            .has_rows = undefined,
            .show_folder_action = try scope.action(self, onShowFolder),
            .clear_finished_action = try scope.action(self, onClearFinished),
        };
        errdefer self.freeRows();

        self.has_rows = try scope.computed(bool, self, computeHasRows);

        const root = try self.buildView(scope);
        try runtime.setRoot(root);

        self.host = rui_host.Host.init(runtime);
        errdefer self.host.deinit();

        try self.sync();
        return self;
    }

    pub fn view(self: *const DownloadsPage) Id {
        return self.host.view();
    }

    pub fn setFrame(self: *const DownloadsPage, frame: o.Rect) void {
        self.host.setFrame(frame);
    }

    pub fn destroy(self: *DownloadsPage) void {
        self.freeRows();
        self.host.deinit();
        alloc.destroy(self);
    }

    fn freeRows(self: *DownloadsPage) void {
        for (self.rows.itemsMut()) |entry| {
            alloc.free(entry.value.id);
        }
        self.rows.deinit();
    }

    pub fn activeDownloadCount(self: *const DownloadsPage) usize {
        var count: usize = 0;
        for (self.rows.entries.items) |entry| {
            if (entry.value.is_downloading) |sig| {
                if (sig.get()) count += 1;
            }
        }
        return count;
    }

    pub fn progressFor(self: *const DownloadsPage, id: []const u8) ?ProgressSnapshot {
        for (self.rows.entries.items) |entry| {
            if (!std.mem.eql(u8, entry.value.id, id)) continue;
            const frac = entry.value.fraction orelse return null;
            const indet = entry.value.indeterminate orelse return null;
            const label = entry.value.status_text orelse return null;
            return .{
                .fraction = frac.get(),
                .indeterminate = indet.get(),
                .label = label.get(),
            };
        }
        return null;
    }

    pub fn triggerAction(self: *DownloadsPage, button: ButtonKind, id: []const u8) bool {
        const action_id: rui.ActionId = switch (button) {
            .show_folder => self.show_folder_action.id,
            .clear_finished => self.clear_finished_action.id,
            .cancel, .open, .reveal, .retry, .remove => blk: {
                for (self.rows.entries.items) |entry| {
                    if (!std.mem.eql(u8, entry.value.id, id)) continue;
                    const opt: ?rui.Action = switch (button) {
                        .cancel => entry.value.cancel_action,
                        .open => entry.value.open_action,
                        .reveal => entry.value.reveal_action,
                        .retry => entry.value.retry_action,
                        .remove => entry.value.remove_action,
                        else => unreachable,
                    };
                    const act = opt orelse return false;
                    break :blk act.id;
                }
                return false;
            },
        };
        self.host.runtime.dispatch(action_id, "");
        self.host.sync();
        return true;
    }

    pub fn sync(self: *DownloadsPage) !void {
        self.host.runtime.beginBatch();
        errdefer self.host.runtime.endBatch() catch {};

        const directory = if (self.window.downloadManager()) |m|
            o.text(send(m.directory(), "path", Id, .{}))
        else
            "~/Downloads";
        try self.directory.set(directory);

        const query = try self.window.store.db.query(
            "SELECT id,name,status,destination,error,source,received_bytes,total_bytes,fraction,resume_data FROM downloads ORDER BY started_at DESC",
            &.{},
        );
        defer query.deinit();

        var seen_ids: std.ArrayList([]u8) = .empty;
        defer {
            for (seen_ids.items) |s| alloc.free(s);
            seen_ids.deinit(alloc);
        }

        var row_index: usize = 0;
        while (try query.next()) : (row_index += 1) {
            const id_slice = query.text(0);
            try seen_ids.append(alloc, try alloc.dupe(u8, id_slice));

            const name_slice = query.text(1);
            const raw_status = query.text(2);
            const downloading = std.mem.eql(u8, raw_status, "downloading");
            const completed = std.mem.eql(u8, raw_status, "completed");
            const error_or_status = if (query.isNull(4)) raw_status else query.text(4);
            const status_slice = if (downloading)
                o.text(app.downloadBytes(query.integer(6), query.integer(7)))
            else if (completed)
                "Completed"
            else if (std.mem.eql(u8, error_or_status, "cancelled"))
                "Cancelled"
            else if (std.mem.eql(u8, error_or_status, "interrupted"))
                "Interrupted"
            else
                error_or_status;

            const host_slice = o.text(send(a.url(query.text(5)), "host", Id, .{}));
            const can_open = completed and !query.isNull(3);
            const can_retry = !downloading and !can_open and (!query.isNull(5) or !query.isNull(9));
            const indeterminate = query.integer(7) <= 0;
            const fraction = query.real(8);

            var existing_index: ?usize = null;
            for (self.rows.itemsMut(), 0..) |entry, i| {
                if (std.mem.eql(u8, entry.value.id, id_slice)) {
                    existing_index = i;
                    break;
                }
            }

            if (existing_index) |idx| {
                const row = &self.rows.itemsMut()[idx].value;
                if (row.name) |sig| try sig.set(name_slice);
                if (row.status_text) |sig| try sig.set(status_slice);
                if (row.host_text) |sig| try sig.set(host_slice);
                if (row.is_downloading) |sig| try sig.set(downloading);
                if (row.is_completed) |sig| try sig.set(completed);
                if (row.can_open) |sig| try sig.set(can_open);
                if (row.can_retry) |sig| try sig.set(can_retry);
                if (row.indeterminate) |sig| try sig.set(indeterminate);
                if (row.fraction) |sig| try sig.set(fraction);
            } else {
                const owned_id = try alloc.dupe(u8, id_slice);
                errdefer alloc.free(owned_id);
                const insert_at = @min(row_index, self.rows.itemsMut().len);
                _ = try self.rows.insert(insert_at, .{
                    .id = owned_id,
                    .initial = .{
                        .name = name_slice,
                        .status_text = status_slice,
                        .host_text = host_slice,
                        .is_downloading = downloading,
                        .is_completed = completed,
                        .can_open = can_open,
                        .can_retry = can_retry,
                        .indeterminate = indeterminate,
                        .fraction = fraction,
                    },
                });
            }
        }

        // Remove downloads that were deleted from SQLite.
        var idx: usize = self.rows.itemsMut().len;
        while (idx > 0) {
            idx -= 1;
            const existing_id = self.rows.itemsMut()[idx].value.id;
            var keep = false;
            for (seen_ids.items) |seen| {
                if (std.mem.eql(u8, seen, existing_id)) {
                    keep = true;
                    break;
                }
            }
            if (!keep) {
                if (self.rows.removeAt(idx)) |removed| {
                    alloc.free(removed.id);
                }
            }
        }

        try self.host.runtime.endBatch();
        self.host.sync();
    }

    pub fn updateProgress(self: *DownloadsPage) !void {
        const query = try self.window.store.db.query(
            "SELECT id,received_bytes,total_bytes,fraction FROM downloads WHERE status='downloading'",
            &.{},
        );
        defer query.deinit();

        self.host.runtime.beginBatch();
        errdefer self.host.runtime.endBatch() catch {};

        while (try query.next()) {
            const id_slice = query.text(0);
            for (self.rows.itemsMut()) |*entry| {
                if (!std.mem.eql(u8, entry.value.id, id_slice)) continue;
                if (entry.value.indeterminate) |sig| try sig.set(query.integer(2) <= 0);
                if (entry.value.fraction) |sig| try sig.set(query.real(3));
                if (entry.value.status_text) |sig| try sig.set(o.text(app.downloadBytes(query.integer(1), query.integer(2))));
                break;
            }
        }

        try self.host.runtime.endBatch();
        self.host.sync();
    }

    fn buildView(self: *DownloadsPage, scope: *rui.Scope) std.mem.Allocator.Error!rui.Node {
        return rui.Column(scope, .{
            .spacing = 14,
            .alignment = .leading,
            .padding = 24,
            .max_width = 960,
            .max_height = rui.infinity,
        }, .{
            try rui.Row(scope, .{ .spacing = 10, .alignment = .center }, .{
                try rui.Icon(scope, .{ .name = "arrow.down.circle", .size = 22 }),
                try rui.Text(scope, .{ .text = "Downloads", .font_size = 22, .weight = .semibold }),
            }),
            try rui.Row(scope, .{ .spacing = 10, .alignment = .center }, .{
                try rui.Text(scope, .{
                    .text = self.directory.bind(),
                    .font_size = 13,
                    .color = .secondary,
                    .line_limit = 1,
                }),
                try rui.Spacer(scope),
                try rui.Button(scope, .{
                    .text = "Show Folder",
                    .style = .bordered,
                    .on_click = self.show_folder_action,
                }),
                try rui.Button(scope, .{
                    .text = "Clear Finished",
                    .style = .bordered,
                    .on_click = self.clear_finished_action,
                }),
            }),
            try rui.Divider(scope),
            try rui.If(scope, self.has_rows.bind(), .{
                .then = try rui.Scroll(scope, .{ .max_width = rui.infinity, .max_height = rui.infinity }, .{
                    try rui.Column(scope, .{ .spacing = 10, .alignment = .leading, .max_width = rui.infinity }, .{
                        try rui.ForEach(scope, &self.rows, self, renderRow),
                    }),
                }),
                .otherwise = try rui.Column(scope, .{
                    .spacing = 10,
                    .alignment = .center,
                    .padding = 60,
                    .max_width = rui.infinity,
                    .max_height = rui.infinity,
                }, .{
                    try rui.Icon(scope, .{ .name = "arrow.down.circle", .size = 44, .color = .secondary }),
                    try rui.Text(scope, .{ .text = "No Downloads", .font_size = 22, .weight = .medium }),
                    try rui.Text(scope, .{
                        .text = self.empty_hint.bind(),
                        .font_size = 13,
                        .color = .secondary,
                        .alignment = .center,
                    }),
                }),
            }),
        });
    }

    fn renderRow(self: *DownloadsPage, scope: *rui.Scope, key: u64, row: *DownloadRow) std.mem.Allocator.Error!rui.Node {
        const name_sig = try scope.signal([]const u8, row.initial.name);
        const status_sig = try scope.signal([]const u8, row.initial.status_text);
        const host_sig = try scope.signal([]const u8, row.initial.host_text);
        const downloading_sig = try scope.signal(bool, row.initial.is_downloading);
        const completed_sig = try scope.signal(bool, row.initial.is_completed);
        const can_open_sig = try scope.signal(bool, row.initial.can_open);
        const can_retry_sig = try scope.signal(bool, row.initial.can_retry);
        const indet_sig = try scope.signal(bool, row.initial.indeterminate);
        const fraction_sig = try scope.signal(f64, row.initial.fraction);

        const ctx = RowActionCtx{ .page = self, .key = key };
        const cancel_action = try scope.action(ctx, onCancel);
        const open_action = try scope.action(ctx, onOpen);
        const reveal_action = try scope.action(ctx, onReveal);
        const retry_action = try scope.action(ctx, onRetry);
        const remove_action = try scope.action(ctx, onRemove);

        row.name = name_sig;
        row.status_text = status_sig;
        row.host_text = host_sig;
        row.is_downloading = downloading_sig;
        row.is_completed = completed_sig;
        row.can_open = can_open_sig;
        row.can_retry = can_retry_sig;
        row.indeterminate = indet_sig;
        row.fraction = fraction_sig;
        row.cancel_action = cancel_action;
        row.open_action = open_action;
        row.reveal_action = reveal_action;
        row.retry_action = retry_action;
        row.remove_action = remove_action;

        const icon_name = try scope.computed([]const u8, completed_sig, computeRowIcon);

        return rui.Row(scope, .{
            .spacing = 14,
            .alignment = .center,
            .padding = 14,
            .background = .card,
            .corner_radius = 10,
            .border_opacity = 0.08,
            .max_width = rui.infinity,
        }, .{
            try rui.Icon(scope, .{ .name = icon_name.bind(), .size = 24, .color = .secondary }),
            try rui.Column(scope, .{ .spacing = 5, .alignment = .leading, .max_width = rui.infinity }, .{
                try rui.Text(scope, .{
                    .text = name_sig.bind(),
                    .font_size = 14,
                    .weight = .medium,
                    .line_limit = 1,
                }),
                try rui.If(scope, downloading_sig.bind(), .{
                    .then = try rui.Column(scope, .{ .spacing = 4, .alignment = .leading, .max_width = rui.infinity }, .{
                        try rui.Progress(scope, .{
                            .fraction = fraction_sig.bind(),
                            .indeterminate = indet_sig.bind(),
                        }),
                        try rui.Text(scope, .{
                            .text = status_sig.bind(),
                            .font_size = 12,
                            .color = .secondary,
                            .monospaced = true,
                        }),
                    }),
                    .otherwise = try rui.Text(scope, .{
                        .text = status_sig.bind(),
                        .font_size = 12,
                        .color = .secondary,
                    }),
                }),
                try rui.Text(scope, .{
                    .text = host_sig.bind(),
                    .font_size = 12,
                    .color = .secondary,
                    .line_limit = 1,
                }),
            }),
            try rui.If(scope, downloading_sig.bind(), .{
                .then = try rui.Button(scope, .{
                    .text = "Cancel",
                    .style = .bordered,
                    .on_click = cancel_action,
                }),
                .otherwise = try rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
                    try rui.If(scope, can_open_sig.bind(), .{
                        .then = try rui.Row(scope, .{ .spacing = 8 }, .{
                            try rui.Button(scope, .{
                                .text = "Open",
                                .style = .bordered,
                                .on_click = open_action,
                            }),
                            try rui.Button(scope, .{
                                .text = "Show in Finder",
                                .style = .bordered,
                                .on_click = reveal_action,
                            }),
                        }),
                        .otherwise = try rui.If(scope, can_retry_sig.bind(), .{
                            .then = try rui.Button(scope, .{
                                .text = "Retry",
                                .style = .bordered,
                                .on_click = retry_action,
                            }),
                        }),
                    }),
                    try rui.Button(scope, .{
                        .text = "×",
                        .style = .plain,
                        .accessibility_label = "Remove Download",
                        .on_click = remove_action,
                    }),
                }),
            }),
        });
    }

    fn computeHasRows(self: *DownloadsPage) bool {
        return self.rows.count() > 0;
    }

    fn computeRowIcon(completed: rui.Signal(bool), a_alloc: std.mem.Allocator) std.mem.Allocator.Error![]u8 {
        return a_alloc.dupe(u8, if (completed.get()) "doc" else "arrow.down.doc");
    }

    fn onShowFolder(self: *DownloadsPage) void {
        app.openDownloadFolder(self.window);
    }

    fn onClearFinished(self: *DownloadsPage) void {
        app.clearFinishedDownloads(self.window);
    }

    fn onCancel(ctx: RowActionCtx) void {
        const row = ctx.page.rows.findByKey(ctx.key) orelse return;
        app.cancelDownloadById(ctx.page.window, row.id);
    }

    fn onOpen(ctx: RowActionCtx) void {
        const row = ctx.page.rows.findByKey(ctx.key) orelse return;
        app.openDownloadById(ctx.page.window, row.id);
    }

    fn onReveal(ctx: RowActionCtx) void {
        const row = ctx.page.rows.findByKey(ctx.key) orelse return;
        app.revealDownloadById(ctx.page.window, row.id);
    }

    fn onRetry(ctx: RowActionCtx) void {
        const row = ctx.page.rows.findByKey(ctx.key) orelse return;
        app.retryDownloadById(ctx.page.window, row.id);
    }

    fn onRemove(ctx: RowActionCtx) void {
        const row = ctx.page.rows.findByKey(ctx.key) orelse return;
        app.removeDownloadById(ctx.page.window, row.id);
    }
};
