//! Origami's native Downloads page built on `rui` and hosted via `rui_host.Host`.
const std = @import("std");
const rui = @import("rui");
const rui_host = @import("rui_host.zig");
const o = @import("objc.zig");
const a = @import("address.zig");
const app = @import("app.zig");

const alloc = std.heap.c_allocator;

const Row = struct {
    id: []const u8,
    name: []const u8,
    status: []const u8,
    host: []const u8,
    downloading: bool,
    completed: bool,
    can_open: bool,
    can_retry: bool,
    indeterminate: bool,
    fraction: f64,
};

const RowContext = struct {
    window: *app.Window,
    row: rui.Record(Row),
};

pub const ProgressSnapshot = struct {
    fraction: f64,
    indeterminate: bool,
    label: []const u8,
};

pub const DownloadsPage = struct {
    window: *app.Window,
    host: rui_host.Host,
    directory: rui.Signal([]const u8),
    rows: rui.List(Row),

    pub fn create(window: *app.Window) !*DownloadsPage {
        const runtime = rui.Runtime.create(alloc);
        const scope = runtime.rootScope();
        const self = scope.create(DownloadsPage);
        self.* = .{
            .window = window,
            .host = undefined,
            .directory = scope.signal([]const u8, ""),
            .rows = .init(scope),
        };
        runtime.setRoot(self.buildView(scope));
        self.host = .init(runtime);
        errdefer self.destroy();
        try self.sync();
        return self;
    }

    pub fn view(self: *const DownloadsPage) o.Id {
        return self.host.view();
    }

    pub fn setFrame(self: *const DownloadsPage, frame: o.Rect) void {
        self.host.setFrame(frame);
    }

    pub fn destroy(self: *DownloadsPage) void {
        // The page lives in the runtime's root scope, so it is gone once the host is.
        var host = self.host;
        host.deinit();
    }

    pub fn activeDownloadCount(self: *const DownloadsPage) usize {
        var count: usize = 0;
        for (0..self.rows.count()) |index| count += @intFromBool(self.rows.at(index).field(.downloading).get());
        return count;
    }

    pub fn progressFor(self: *const DownloadsPage, id: []const u8) ?ProgressSnapshot {
        const row = self.find(id) orelse return null;
        return .{
            .fraction = row.field(.fraction).get(),
            .indeterminate = row.field(.indeterminate).get(),
            .label = row.field(.status).get(),
        };
    }

    fn find(self: *const DownloadsPage, id: []const u8) ?rui.Record(Row) {
        for (0..self.rows.count()) |index| {
            const row = self.rows.at(index);
            if (std.mem.eql(u8, row.field(.id).get(), id)) return row;
        }
        return null;
    }

    /// Makes the page show the downloads table; a download that is still listed keeps its row.
    pub fn sync(self: *DownloadsPage) !void {
        var arena_state = std.heap.ArenaAllocator.init(alloc);
        defer arena_state.deinit();
        const arena = arena_state.allocator();

        const query = try self.window.store.db.query(
            "SELECT id,name,status,destination,error,source,received_bytes,total_bytes,fraction,resume_data FROM downloads ORDER BY started_at DESC",
            &.{},
        );
        defer query.deinit();

        var rows: std.ArrayList(Row) = .empty;
        while (try query.next()) {
            const state = query.text(2);
            const downloading = std.mem.eql(u8, state, "downloading");
            const completed = std.mem.eql(u8, state, "completed");
            const outcome = if (query.isNull(4)) state else query.text(4);
            const can_open = completed and !query.isNull(3);
            try rows.append(arena, .{
                .id = try arena.dupe(u8, query.text(0)),
                .name = try arena.dupe(u8, query.text(1)),
                .status = try arena.dupe(u8, if (downloading)
                    o.text(app.downloadBytes(query.integer(6), query.integer(7)))
                else if (completed)
                    "Completed"
                else if (std.mem.eql(u8, outcome, "cancelled"))
                    "Cancelled"
                else if (std.mem.eql(u8, outcome, "interrupted"))
                    "Interrupted"
                else
                    outcome),
                .host = try arena.dupe(u8, o.text(o.send(a.url(query.text(5)), "host", o.Id, .{}))),
                .downloading = downloading,
                .completed = completed,
                .can_open = can_open,
                .can_retry = !downloading and !can_open and (!query.isNull(5) or !query.isNull(9)),
                .indeterminate = query.integer(7) <= 0,
                .fraction = query.real(8),
            });
        }

        const runtime = self.host.runtime;
        runtime.beginBatch();
        defer runtime.endBatch();
        self.directory.set(if (self.window.downloadManager()) |manager| o.text(o.send(manager.directory(), "path", o.Id, .{})) else "~/Downloads");
        self.rows.reconcile(rows.items, .id);
    }

    pub fn updateProgress(self: *DownloadsPage) !void {
        const query = try self.window.store.db.query(
            "SELECT id,received_bytes,total_bytes,fraction FROM downloads WHERE status='downloading'",
            &.{},
        );
        defer query.deinit();

        const runtime = self.host.runtime;
        runtime.beginBatch();
        defer runtime.endBatch();
        while (try query.next()) {
            const row = self.find(query.text(0)) orelse continue;
            row.field(.indeterminate).set(query.integer(2) <= 0);
            row.field(.fraction).set(query.real(3));
            row.field(.status).set(o.text(app.downloadBytes(query.integer(1), query.integer(2))));
        }
    }

    fn buildView(self: *DownloadsPage, scope: *rui.Scope) rui.Node {
        return rui.Column(scope, .{
            .spacing = 14,
            .alignment = .leading,
            .padding = 24,
            .max_width = 960,
            .max_height = rui.infinity,
        }, .{
            rui.Row(scope, .{ .spacing = 10, .alignment = .center }, .{
                rui.Icon(scope, .{ .icon = "arrow.down.circle", .size = 22 }),
                rui.Text(scope, .{ .text = "Downloads", .size = 22, .weight = .semibold }),
            }),
            rui.Row(scope, .{ .spacing = 10, .alignment = .center }, .{
                rui.Text(scope, .{ .text = self.directory, .size = 13, .color = .secondary, .line_limit = 1 }),
                rui.Spacer(scope),
                rui.Button(scope, .{ .text = "Show Folder", .style = .bordered, .on_click = scope.action(self.window, app.openDownloadFolder) }, .{}),
                rui.Button(scope, .{ .text = "Clear Finished", .style = .bordered, .on_click = scope.action(self.window, app.clearFinishedDownloads) }, .{}),
            }),
            rui.Divider(scope),
            rui.If(scope, scope.computed(bool, self.rows, hasRows), .{
                .then = rui.Scroll(scope, .{ .max_width = rui.infinity, .max_height = rui.infinity }, .{
                    rui.Column(scope, .{ .spacing = 10, .alignment = .leading, .max_width = rui.infinity }, .{
                        rui.ForEach(scope, self.rows, self.window, renderRow),
                    }),
                }),
                .otherwise = rui.Column(scope, .{
                    .spacing = 10,
                    .alignment = .center,
                    .padding = 60,
                    .max_width = rui.infinity,
                    .max_height = rui.infinity,
                }, .{
                    rui.Icon(scope, .{ .icon = "arrow.down.circle", .size = 44, .color = .secondary }),
                    rui.Text(scope, .{ .text = "No Downloads", .size = 22, .weight = .medium }),
                    rui.Text(scope, .{
                        .text = if (self.window.mode == .private) "Files remain on disk after private browsing ends." else "Files you download will appear here.",
                        .size = 13,
                        .color = .secondary,
                        .alignment = .center,
                    }),
                }),
            }),
        });
    }

    fn renderRow(window: *app.Window, scope: *rui.Scope, _: u64, row: rui.Record(Row)) rui.Node {
        const context: RowContext = .{ .window = window, .row = row };
        return rui.Row(scope, .{
            .spacing = 14,
            .alignment = .center,
            .padding = 14,
            .background = .control,
            .corner_radius = 10,
            .border_color = rui.Color.primary.opacity(0.08),
            .max_width = rui.infinity,
        }, .{
            rui.Icon(scope, .{ .icon = scope.computed([]const u8, row, rowIcon), .size = 24, .color = .secondary }),
            rui.Column(scope, .{ .spacing = 5, .alignment = .leading, .max_width = rui.infinity }, .{
                rui.Text(scope, .{ .text = row.field(.name), .size = 14, .weight = .medium, .line_limit = 1 }),
                rui.If(scope, row.field(.downloading), .{
                    .then = rui.Column(scope, .{ .spacing = 4, .alignment = .leading, .max_width = rui.infinity }, .{
                        rui.Progress(scope, .{ .fraction = row.field(.fraction), .indeterminate = row.field(.indeterminate) }),
                        rui.Text(scope, .{ .text = row.field(.status), .size = 12, .color = .secondary, .monospaced = true }),
                    }),
                    .otherwise = rui.Text(scope, .{ .text = row.field(.status), .size = 12, .color = .secondary }),
                }),
                rui.Text(scope, .{ .text = row.field(.host), .size = 12, .color = .secondary, .line_limit = 1 }),
            }),
            rui.If(scope, row.field(.downloading), .{
                .then = rui.Button(scope, .{ .text = "Cancel", .style = .bordered, .on_click = scope.action(context, onRow(app.cancelDownloadById)) }, .{}),
                .otherwise = rui.Row(scope, .{ .spacing = 8, .alignment = .center }, .{
                    rui.If(scope, row.field(.can_open), .{
                        .then = rui.Row(scope, .{ .spacing = 8 }, .{
                            rui.Button(scope, .{ .text = "Open", .style = .bordered, .on_click = scope.action(context, onRow(app.openDownloadById)) }, .{}),
                            rui.Button(scope, .{ .text = "Show in Finder", .style = .bordered, .on_click = scope.action(context, onRow(app.revealDownloadById)) }, .{}),
                        }),
                        .otherwise = rui.Button(scope, .{
                            .text = "Retry",
                            .style = .bordered,
                            .visible = row.field(.can_retry),
                            .on_click = scope.action(context, onRow(app.retryDownloadById)),
                        }, .{}),
                    }),
                    rui.Button(scope, .{
                        .text = "×",
                        .style = .plain,
                        .accessibility_label = "Remove Download",
                        .on_click = scope.action(context, onRow(app.removeDownloadById)),
                    }, .{}),
                }),
            }),
        });
    }

    fn hasRows(rows: rui.List(Row)) bool {
        return rows.count() > 0;
    }

    fn rowIcon(row: rui.Record(Row)) []const u8 {
        return if (row.field(.completed).get()) "doc" else "arrow.down.doc";
    }

    /// An action that runs `function` on the download a row shows.
    fn onRow(comptime function: fn (*app.Window, []const u8) void) fn (RowContext) void {
        return struct {
            fn call(context: RowContext) void {
                function(context.window, context.row.field(.id).get());
            }
        }.call;
    }
};
