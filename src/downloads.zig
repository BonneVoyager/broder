const std = @import("std");
const o = @import("objc.zig");
const a = @import("address.zig");
const sql = @import("database.zig");
const model = @import("store.zig");
const Id = o.Id;
const alloc = std.heap.c_allocator;
extern "c" fn broder_destination(Id, Id) void;
extern "c" fn broder_download_cancel(Id, ?*anyopaque, *const fn (?*anyopaque, Id) callconv(.c) void) void;
extern "c" fn broder_download_start(Id, Id, Id, ?*anyopaque, *const fn (?*anyopaque, Id) callconv(.c) void) void;
fn value(id: Id) sql.Value {
    return if (id == null) .null else .{ .text = o.text(id) };
}
fn bytes(data: Id) sql.Value {
    if (data == null) return .null;
    const count = o.send(data, "length", usize, .{});
    if (count == 0) return .{ .blob = &.{} };
    return .{ .blob = o.send(data, "bytes", [*]const u8, .{})[0..count] };
}
pub fn discard(download: Id) void {
    o.send(download, "setDelegate:", void, .{@as(Id, null)});
    if (download != null) broder_download_cancel(download, null, ignoredCancellation);
}
fn ignoredCancellation(_: ?*anyopaque, _: Id) callconv(.c) void {}
pub const Manager = struct {
    db: sql.Database,
    delegate: Id,
    items: std.ArrayList(*Item) = .empty,
    changed: ?*const fn () void = null,
    pub fn deinit(self: *Manager) void {
        for (self.items.items) |item| {
            if (item.active) discard(item.download) else o.send(item.download, "setDelegate:", void, .{@as(Id, null)});
            item.manager = null;
            if (!item.pending) item.destroy();
        }
        self.items.deinit(alloc);
    }
    pub fn restore(self: *Manager) !void {
        try self.db.exec("UPDATE downloads SET status='interrupted',error='Download interrupted when Broder quit.' WHERE status='downloading'");
    }
    pub fn directory(self: *Manager) Id {
        const saved = self.db.setting("downloads.directory") catch null;
        return if (saved != null) a.url(o.text(saved)) else o.send(o.cls("NSURL"), "fileURLWithPath:", Id, .{o.send(o.string("~/Downloads"), "stringByExpandingTildeInPath", Id, .{})});
    }
    pub fn accept(self: *Manager, download: Id) !void {
        const item = try alloc.create(Item);
        const source = o.send(o.send(download, "originalRequest", Id, .{}), "URL", Id, .{});
        item.* = .{ .manager = self, .id = o.retain(model.uuid()), .download = o.retain(download) };
        errdefer {
            o.release(item.id);
            o.release(item.download);
            alloc.destroy(item);
        }
        try self.db.execute("INSERT INTO downloads(id,source,name,status,started_at) VALUES (?,?,?,'downloading',?)", &.{ value(item.id), if (source == null) .null else .{ .text = a.absolute(source) }, value(o.send(source, "lastPathComponent", Id, .{})), .{ .real = model.now() } });
        try self.items.append(alloc, item);
        o.send(download, "setDelegate:", void, .{self.delegate});
        self.notify();
    }
    pub fn contains(self: *Manager, download: Id) bool {
        return self.itemFor(download) != null;
    }
    fn itemFor(self: *Manager, download: Id) ?*Item {
        for (self.items.items) |item| if (item.download == download) {
            return item;
        };
        return null;
    }
    pub fn destination(self: *Manager, download: Id, name: Id, handler: Id) void {
        self.chooseDestination(download, name, handler) catch {
            broder_destination(handler, null);
        };
    }
    fn chooseDestination(self: *Manager, download: Id, name: Id, handler: Id) !void {
        const item = self.itemFor(download) orelse return error.UnknownDownload;
        const safe = o.send(name, "lastPathComponent", Id, .{});
        const filename = if (o.text(safe).len == 0 or std.mem.eql(u8, o.text(safe), ".") or std.mem.eql(u8, o.text(safe), "..")) o.string("Download") else safe;
        const base = o.send(filename, "stringByDeletingPathExtension", Id, .{});
        const ext = o.send(filename, "pathExtension", Id, .{});
        const manager = o.send(o.cls("NSFileManager"), "defaultManager", Id, .{});
        var chosen: Id = null;
        var counter: usize = 0;
        while (counter < 100000) : (counter += 1) {
            var buffer: [4096]u8 = undefined;
            const candidate = if (counter == 0) filename else o.string(try std.fmt.bufPrint(&buffer, "{s} ({d}){s}{s}", .{ o.text(base), counter, if (o.text(ext).len == 0) "" else ".", o.text(ext) }));
            const url = o.send(self.directory(), "URLByAppendingPathComponent:", Id, .{candidate});
            const exists = o.send(manager, "fileExistsAtPath:", bool, .{o.send(url, "path", Id, .{})});
            const reserved = try self.db.scalar("SELECT count(*) FROM downloads WHERE destination=? AND status='downloading'", &.{.{ .text = a.absolute(url) }});
            if (!exists and reserved == 0) {
                chosen = url;
                break;
            }
        }
        if (chosen == null) return error.NoDownloadDestination;
        try self.db.execute("UPDATE downloads SET destination=?,name=? WHERE id=?", &.{ .{ .text = a.absolute(chosen) }, value(o.send(chosen, "lastPathComponent", Id, .{})), value(item.id) });
        broder_destination(handler, chosen);
        self.notify();
    }
    pub fn finish(self: *Manager, download: Id) !void {
        const item = self.itemFor(download) orelse return;
        try self.db.execute("UPDATE downloads SET status='completed',fraction=1,error=NULL,resume_data=NULL WHERE id=?", &.{value(item.id)});
        item.active = false;
        self.notify();
    }
    pub fn fail(self: *Manager, download: Id, error_: Id, resume_data: Id) !void {
        const item = self.itemFor(download) orelse return;
        if (!item.active) return;
        try self.db.execute("UPDATE downloads SET status='failed',error=?,resume_data=? WHERE id=?", &.{ value(o.send(error_, "localizedDescription", Id, .{})), bytes(resume_data), value(item.id) });
        item.active = false;
        self.notify();
    }
    pub fn cancel(self: *Manager, id: []const u8) void {
        for (self.items.items) |item| if (item.active and std.mem.eql(u8, o.text(item.id), id)) {
            item.active = false;
            // A retry's creation callback owns this item until it returns.
            if (item.pending) return;
            item.pending = true;
            broder_download_cancel(item.download, item, cancelled);
            return;
        };
    }
    pub fn retry(self: *Manager, id: []const u8, web: Id) !void {
        const q = try self.db.query("SELECT source,resume_data,status FROM downloads WHERE id=?", &.{.{ .text = id }});
        defer q.deinit();
        if (!try q.next() or std.mem.eql(u8, q.text(2), "downloading") or std.mem.eql(u8, q.text(2), "completed")) return;
        const source = if (q.isNull(0)) null else a.url(q.text(0));
        const resume_data = if (q.blob(1)) |data| o.send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ data.ptr, data.len }) else null;
        if (source == null and resume_data == null) return;
        const item = try alloc.create(Item);
        item.* = .{ .manager = self, .id = o.retain(o.string(id)), .download = null, .pending = true };
        errdefer item.destroy();
        try self.items.append(alloc, item);
        errdefer _ = self.items.pop();
        try self.db.execute("UPDATE downloads SET status='downloading',error=NULL WHERE id=?", &.{value(item.id)});
        broder_download_start(web, o.send(o.cls("NSURLRequest"), "requestWithURL:", Id, .{source}), resume_data, item, retried);
    }
    pub fn tick(self: *Manager) !void {
        for (self.items.items) |item| if (item.active and item.download != null) {
            const progress = o.send(item.download, "progress", Id, .{});
            try self.db.execute("UPDATE downloads SET received_bytes=?,total_bytes=?,fraction=? WHERE id=?", &.{ .{ .integer = o.send(progress, "completedUnitCount", i64, .{}) }, .{ .integer = o.send(progress, "totalUnitCount", i64, .{}) }, .{ .real = o.send(progress, "fractionCompleted", f64, .{}) }, value(item.id) });
        };
    }
    fn notify(self: *Manager) void {
        if (self.changed) |callback| callback();
    }
    fn cancelled(ctx: ?*anyopaque, data: Id) callconv(.c) void {
        const item: *Item = @ptrCast(@alignCast(ctx.?));
        item.pending = false;
        const manager = item.manager orelse {
            item.destroy();
            return;
        };
        manager.db.execute("UPDATE downloads SET status='cancelled',resume_data=?,error=NULL WHERE id=?", &.{ bytes(data), value(item.id) }) catch {};
        manager.notify();
    }
    fn retried(ctx: ?*anyopaque, download: Id) callconv(.c) void {
        const item: *Item = @ptrCast(@alignCast(ctx.?));
        item.pending = false;
        const manager = item.manager orelse {
            discard(download);
            item.destroy();
            return;
        };
        if (!item.active) {
            discard(download);
            manager.db.execute("UPDATE downloads SET status='cancelled',resume_data=NULL WHERE id=?", &.{value(item.id)}) catch {};
            manager.notify();
            return;
        }
        item.download = o.retain(download);
        o.send(download, "setDelegate:", void, .{manager.delegate});
        manager.notify();
    }
};
const Item = struct {
    manager: ?*Manager,
    id: Id,
    download: Id,
    active: bool = true,
    pending: bool = false,
    fn destroy(self: *Item) void {
        o.release(self.download);
        o.release(self.id);
        alloc.destroy(self);
    }
};

test "downloads restore as interrupted and folder is persisted as a URL" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try sql.Database.open(":memory:");
    defer db.deinit();
    try db.exec("INSERT INTO downloads(id,name,status,started_at) VALUES ('one','file','downloading',1),('two','done','completed',2)");
    var manager = Manager{ .db = db, .delegate = null };
    defer manager.deinit();
    try manager.restore();
    try std.testing.expectEqualStrings("interrupted", o.text(try db.string("SELECT status FROM downloads WHERE id='one'", &.{})));
    try std.testing.expectEqualStrings("completed", o.text(try db.string("SELECT status FROM downloads WHERE id='two'", &.{})));
    try db.setSetting("downloads.directory", "file:///tmp/broder%20downloads/");
    try std.testing.expectEqualStrings("/tmp/broder downloads", o.text(o.send(manager.directory(), "path", Id, .{})));
}

test "download callbacks after window storage closes discard their detached state" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try sql.Database.openEphemeral();
    var manager = Manager{ .db = db, .delegate = null };
    const cancel_item = try alloc.create(Item);
    cancel_item.* = .{ .manager = &manager, .id = o.retain(o.string("cancel")), .download = null, .active = false, .pending = true };
    const retry_item = try alloc.create(Item);
    retry_item.* = .{ .manager = &manager, .id = o.retain(o.string("retry")), .download = null, .pending = true };
    try manager.items.append(alloc, cancel_item);
    try manager.items.append(alloc, retry_item);
    manager.deinit();
    db.deinit();
    try std.testing.expect(cancel_item.manager == null and retry_item.manager == null);
    // These callbacks must neither query the closed database nor notify the UI.
    Manager.cancelled(cancel_item, null);
    Manager.retried(retry_item, null);
}
