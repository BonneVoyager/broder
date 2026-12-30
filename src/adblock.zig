const std = @import("std");
const o = @import("objc.zig");
const sql = @import("database.zig");
const model = @import("store.zig");
const a = @import("address.zig");
const Id = o.Id;
var owned_rule_key: u8 = 0;
extern "c" fn objc_getAssociatedObject(Id, *const anyopaque) Id;
extern "c" fn objc_setAssociatedObject(Id, *const anyopaque, Id, usize) void;
const Callback = *const fn (?*anyopaque, Id, Id) callconv(.c) void;
extern "c" fn origami_fetch(Id, ?*anyopaque, Callback) void;
extern "c" fn origami_compile_rules(Id, Id, ?*anyopaque, Callback) void;
extern "c" fn origami_lookup_rules(Id, ?*anyopaque, Callback) void;
extern "c" fn origami_remove_rules(Id) void;
pub const Blocker = struct {
    db: sql.Database,
    list: Id = null,
    updating: bool = false,
    loading: bool = false,
    failure: Id = null,
    pending_source: Id = null,
    pending_id: Id = null,
    pending_count: usize = 0,
    changed: ?*const fn () void = null,
    pub fn deinit(self: *Blocker) void {
        o.release(self.list);
        o.release(self.failure);
        o.release(self.pending_source);
        o.release(self.pending_id);
    }
    pub fn restore(self: *Blocker) !void {
        if (try self.db.setting("adblock.identifier")) |id| {
            self.loading = true;
            origami_lookup_rules(id, self, lookedUp);
        }
    }
    pub fn enabled(self: *Blocker) bool {
        return std.mem.eql(u8, o.text(self.db.setting("adblock.enabled") catch null), "1");
    }
    pub fn apply(self: *Blocker, controller: Id) void {
        const previous = objc_getAssociatedObject(controller, &owned_rule_key);
        const next = if (self.enabled()) self.list else null;
        if (previous == next) return;
        // A website controller may also contain extension-owned rule lists.
        if (previous != null) o.send(controller, "removeContentRuleList:", void, .{previous});
        if (next != null) o.send(controller, "addContentRuleList:", void, .{next});
        objc_setAssociatedObject(controller, &owned_rule_key, next, 1);
    }
    pub fn setEnabled(self: *Blocker, on: bool) !void {
        try self.db.setSetting("adblock.enabled", if (on) "1" else "0");
        self.notify();
    }
    pub fn status(self: *const Blocker) []const u8 {
        if (!self.updating) return "";
        return if (self.pending_id != null) "Preparing filters…" else "Downloading EasyList…";
    }
    pub fn summary(self: *const Blocker) !Id {
        const updated = try self.db.setting("adblock.updated_at") orelse return null;
        const timestamp = std.fmt.parseFloat(f64, o.text(updated)) catch return null;
        if (!std.math.isFinite(timestamp)) return null;
        const count = std.fmt.parseInt(u64, o.text(try self.db.setting("adblock.rule_count")), 10) catch 0;
        const number = o.send(o.cls("NSNumber"), "numberWithUnsignedLongLong:", Id, .{count});
        const formatted = o.send(o.cls("NSNumberFormatter"), "localizedStringFromNumber:numberStyle:", Id, .{ number, @as(usize, 1) });
        const date = o.send(o.cls("NSDate"), "dateWithTimeIntervalSince1970:", Id, .{timestamp});
        const time = o.send(o.cls("NSDateFormatter"), "localizedStringFromDate:dateStyle:timeStyle:", Id, .{ date, @as(usize, 2), @as(usize, 1) });
        const prefix = o.send(formatted, "stringByAppendingString:", Id, .{o.string(" rules · Updated ")});
        return o.send(prefix, "stringByAppendingString:", Id, .{time});
    }
    pub fn update(self: *Blocker) void {
        if (self.updating) return;
        self.updating = true;
        self.setFailure(null);
        self.notify();
        origami_fetch(a.url("https://easylist-downloads.adblockplus.org/easylist_content_blocker.json"), self, fetched);
    }
    pub fn install(self: *Blocker, data: Id) !void {
        if (o.send(data, "length", usize, .{}) >= 32 * 1024 * 1024) return error.InvalidFilterList;
        var error_: Id = null;
        const json = o.send(o.cls("NSJSONSerialization"), "JSONObjectWithData:options:error:", Id, .{ data, @as(usize, 0), &error_ });
        if (json == null or !o.send(json, "isKindOfClass:", bool, .{o.cls("NSArray")})) return error.InvalidFilterList;
        const count = o.send(json, "count", usize, .{});
        if (count == 0) return error.InvalidFilterList;
        for (0..count) |i| if (!o.send(o.send(json, "objectAtIndex:", Id, .{i}), "isKindOfClass:", bool, .{o.cls("NSDictionary")})) {
            return error.InvalidFilterList;
        };
        const text = o.send(o.send(o.cls("NSString"), "alloc", Id, .{}), "initWithData:encoding:", Id, .{ data, @as(usize, 4) });
        if (text == null) return error.InvalidFilterList;
        self.pending_source = text;
        self.pending_id = o.retain(o.send(o.string("Origami-EasyList-"), "stringByAppendingString:", Id, .{model.uuid()}));
        self.pending_count = count;
        self.updating = true;
        self.notify();
        origami_compile_rules(self.pending_id, self.pending_source, self, compiled);
    }
    fn notify(self: *Blocker) void {
        if (self.changed) |callback| callback();
    }
    fn setFailure(self: *Blocker, text: Id) void {
        o.release(self.failure);
        self.failure = o.retain(text);
    }
    fn from(ctx: ?*anyopaque) *Blocker {
        return @ptrCast(@alignCast(ctx.?));
    }
    fn lookedUp(ctx: ?*anyopaque, list: Id, error_: Id) callconv(.c) void {
        const self = from(ctx);
        if (list != null) {
            self.list = o.retain(list);
            self.loading = false;
            self.notify();
            return;
        }
        const source = self.db.string("SELECT source FROM filters WHERE name='easylist'", &.{}) catch null;
        if (source != null) {
            const id = self.db.setting("adblock.identifier") catch null;
            origami_compile_rules(id, source, self, restored);
        } else {
            self.setFailure(error_);
            self.loading = false;
            self.notify();
        }
    }
    fn restored(ctx: ?*anyopaque, list: Id, error_: Id) callconv(.c) void {
        const self = from(ctx);
        self.list = o.retain(list);
        self.setFailure(error_);
        self.loading = false;
        self.notify();
    }
    fn fetched(ctx: ?*anyopaque, data: Id, error_: Id) callconv(.c) void {
        const self = from(ctx);
        if (error_ != null) {
            self.setFailure(error_);
            self.updating = false;
            self.notify();
            return;
        }
        self.install(data) catch {
            self.setFailure(o.string("The filter list is empty, invalid, or too large."));
            self.updating = false;
            self.notify();
        };
    }
    fn compiled(ctx: ?*anyopaque, list: Id, error_: Id) callconv(.c) void {
        const self = from(ctx);
        defer {
            o.release(self.pending_id);
            self.pending_id = null;
            o.release(self.pending_source);
            self.pending_source = null;
            self.updating = false;
            self.notify();
        }
        if (list == null) {
            self.setFailure(error_);
            return;
        }
        self.commit(list) catch {
            origami_remove_rules(self.pending_id);
            self.setFailure(o.string("Couldn't save filter list."));
        };
    }
    fn commit(self: *Blocker, list: Id) !void {
        const previous = try self.db.setting("adblock.identifier");
        const enable = if (previous != null) self.enabled() else true;
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try self.db.setSetting("adblock.enabled", if (enable) "1" else "0");
        try self.db.setSetting("adblock.identifier", o.text(self.pending_id));
        var buffer: [64]u8 = undefined;
        try self.db.setSetting("adblock.rule_count", try std.fmt.bufPrint(&buffer, "{d}", .{self.pending_count}));
        try self.db.setSetting("adblock.updated_at", try std.fmt.bufPrint(&buffer, "{d}", .{model.now()}));
        try self.db.execute("INSERT INTO filters(name,source) VALUES ('easylist',?) ON CONFLICT(name) DO UPDATE SET source=excluded.source", &.{.{ .text = o.text(self.pending_source) }});
        try self.db.exec("COMMIT");
        o.release(self.list);
        self.list = o.retain(list);
        if (previous != null) origami_remove_rules(previous);
    }
};
test "adblock starts without downloads and rejects empty and malformed rules" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try sql.Database.open(":memory:");
    defer db.deinit();
    var blocker = Blocker{ .db = db };
    defer blocker.deinit();
    try blocker.restore();
    try std.testing.expect(!blocker.updating and !blocker.loading and !blocker.enabled());
    for ([_][]const u8{ "[]", "not JSON", "[3]" }) |s| {
        const data = o.send(o.string(s), "dataUsingEncoding:", Id, .{@as(usize, 4)});
        try std.testing.expectError(error.InvalidFilterList, blocker.install(data));
    }
    try std.testing.expect(try db.setting("adblock.identifier") == null);
}
