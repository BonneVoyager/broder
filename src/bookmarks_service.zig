//! Main-thread bookmarks service for the internal page and the bookmark command.
//! The caller supplies the session database. Page parameters never choose a
//! profile or a URL: links are created from the selected tab, and only stored
//! HTTP, HTTPS and file addresses open.
const std = @import("std");
const o = @import("objc.zig");
const sql = @import("database.zig");
const Database = sql.Database;
const j = @import("internal_json.zig");
const history = @import("history_service.zig");

const max_title_bytes = 1024;

fn idString(id: i64) o.Id {
    var buffer: [20]u8 = undefined;
    return o.string(std.fmt.bufPrint(&buffer, "{d}", .{id}) catch unreachable);
}
fn parseID(value: o.Id) !i64 {
    const text = j.string(value) catch return error.InvalidBookmarkID;
    const id = std.fmt.parseInt(i64, text, 10) catch return error.InvalidBookmarkID;
    var buffer: [20]u8 = undefined;
    if (!std.mem.eql(u8, std.fmt.bufPrint(&buffer, "{d}", .{id}) catch unreachable, text)) return error.InvalidBookmarkID;
    return id;
}
fn titleText(value: o.Id) ![]const u8 {
    const text = std.mem.trim(u8, try j.string(value), " \t\r\n");
    if (text.len > max_title_bytes) return error.InvalidParameters;
    return text;
}

pub const State = enum { unavailable, absent, present };
/// Whether the page at `url` can be bookmarked, and whether it already is.
pub fn state(db: Database, url: []const u8) State {
    _ = history.destination(url) catch return .unavailable;
    const found = db.scalar("SELECT count(*) FROM bookmarks WHERE url=?", &.{.{ .text = url }}) catch return .unavailable;
    return if (found > 0) .present else .absent;
}

/// Bookmarks the page as an ungrouped link, or removes its bookmark. Returns
/// whether the page is bookmarked afterwards.
pub fn toggle(db: Database, url: []const u8, title: []const u8) !bool {
    _ = try history.destination(url);
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    const existing = try db.scalar("SELECT count(*) FROM bookmarks WHERE url=?", &.{.{ .text = url }});
    if (existing > 0) {
        try db.execute("DELETE FROM bookmarks WHERE url=?", &.{.{ .text = url }});
    } else {
        const name = std.mem.trim(u8, title, " \t\r\n");
        try db.execute("INSERT INTO bookmarks(type,title,url,created_at) VALUES ('link',?,?,unixepoch('subsec'))", &.{ .{ .text = name[0..@min(name.len, max_title_bytes)] }, .{ .text = url } });
    }
    try db.exec("COMMIT");
    return existing == 0;
}

/// `bookmarks.get {}`: every group and link; groups first, each sorted by title.
pub fn snapshot(db: Database, params: o.Id, private: bool) !o.Id {
    try j.keys(params, &.{});
    const rows = try db.query("SELECT id,type,parent_id,title,url FROM bookmarks ORDER BY type='link',title COLLATE NOCASE,id", &.{});
    defer rows.deinit();
    const items = j.array();
    while (try rows.next()) {
        const item = j.object();
        j.set(item, "id", idString(rows.integer(0)));
        j.set(item, "type", o.string(rows.text(1)) orelse return error.InvalidBookmarkData);
        j.set(item, "parentId", if (rows.isNull(2)) null else idString(rows.integer(2)));
        j.set(item, "title", o.string(rows.text(3)) orelse return error.InvalidBookmarkData);
        j.set(item, "url", if (rows.isNull(4)) null else o.string(rows.text(4)) orelse return error.InvalidBookmarkData);
        j.add(items, item);
    }
    const result = j.object();
    j.set(result, "items", items);
    j.set(result, "private", j.boolean(private));
    return result;
}

/// `bookmarks.createGroup {title}` → `{id}`.
pub fn createGroup(db: Database, params: o.Id) !o.Id {
    try j.keys(params, &.{"title"});
    const title = try titleText(j.get(params, "title"));
    if (title.len == 0) return error.InvalidParameters;
    try db.execute("INSERT INTO bookmarks(type,title,created_at) VALUES ('group',?,unixepoch('subsec'))", &.{.{ .text = title }});
    const result = j.object();
    j.set(result, "id", idString(db.lastID()));
    return result;
}

/// `bookmarks.update {id, title?, parentId?}` renames a link or group, or
/// moves a link into a group (`parentId` a group ID) or out of one (`null`).
pub fn update(db: Database, params: o.Id) !void {
    if (!j.is(params, "NSDictionary")) return error.InvalidParameters;
    const title_value = j.get(params, "title");
    const parent_value = j.get(params, "parentId");
    const fields = @as(usize, @intFromBool(title_value != null)) + @intFromBool(parent_value != null);
    if (fields == 0 or o.send(params, "count", usize, .{}) != fields + 1) return error.InvalidParameters;
    const id = try parseID(j.get(params, "id"));
    // Validate the entire request before the first write.
    const title: ?[]const u8 = if (title_value != null) try titleText(title_value) else null;
    const parent: ?i64 = if (parent_value == null or j.is(parent_value, "NSNull")) null else try parseID(parent_value);
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    const kind = o.text(try db.string("SELECT type FROM bookmarks WHERE id=?", &.{.{ .integer = id }}));
    if (kind.len == 0) return error.MissingBookmark;
    const group = std.mem.eql(u8, kind, "group");
    if (title) |text| {
        if (group and text.len == 0) return error.InvalidParameters;
        try db.execute("UPDATE bookmarks SET title=? WHERE id=?", &.{ .{ .text = text }, .{ .integer = id } });
    }
    if (parent_value != null) {
        if (group) return error.InvalidParameters;
        if (parent) |target| {
            if (try db.scalar("SELECT count(*) FROM bookmarks WHERE id=? AND type='group'", &.{.{ .integer = target }}) == 0) return error.MissingBookmark;
        }
        const value: sql.Value = if (parent) |target| .{ .integer = target } else .null;
        try db.execute("UPDATE bookmarks SET parent_id=? WHERE id=?", &.{ value, .{ .integer = id } });
    }
    try db.exec("COMMIT");
}

/// `bookmarks.delete {ids}` atomically deletes links and groups; a group's links
/// go with it. Missing IDs are ignored.
pub fn delete(db: Database, params: o.Id) !void {
    try j.keys(params, &.{"ids"});
    const values = j.get(params, "ids");
    if (!j.is(values, "NSArray")) return error.InvalidParameters;
    const count = o.send(values, "count", usize, .{});
    if (count == 0 or count > 16384) return error.InvalidParameters;
    for (0..count) |index| _ = try parseID(o.send(values, "objectAtIndex:", o.Id, .{index}));
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    for (0..count) |index| {
        try db.execute("DELETE FROM bookmarks WHERE id=?", &.{.{ .integer = try parseID(o.send(values, "objectAtIndex:", o.Id, .{index})) }});
    }
    try db.exec("COMMIT");
}

/// The autoreleased NSURL of a link in the caller's database, or null when it
/// no longer exists. Groups and malformed destinations fail.
pub fn resolve(db: Database, value: o.Id) !?o.Id {
    const id = try parseID(value);
    const row = try db.query("SELECT type,url FROM bookmarks WHERE id=?", &.{.{ .integer = id }});
    defer row.deinit();
    if (!try row.next()) return null;
    if (!std.mem.eql(u8, row.text(0), "link")) return error.InvalidBookmarkID;
    return try history.destination(row.text(1));
}

fn ids(values: []const []const u8) o.Id {
    const params = j.object();
    const list = j.array();
    for (values) |id| j.add(list, o.string(id));
    j.set(params, "ids", list);
    return params;
}
fn entry(result: o.Id, index: usize) o.Id {
    return o.send(j.get(result, "items"), "objectAtIndex:", o.Id, .{index});
}
fn itemCount(result: o.Id) usize {
    return o.send(j.get(result, "items"), "count", usize, .{});
}

test "bookmark toggle adds once removes and refuses privileged pages" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    try std.testing.expectEqual(State.absent, state(db, "https://example.test/"));
    try std.testing.expect(try toggle(db, "https://example.test/", "  Example  "));
    try std.testing.expectEqual(State.present, state(db, "https://example.test/"));
    try std.testing.expectEqualStrings("Example", o.text(try db.string("SELECT title FROM bookmarks", &.{})));
    try std.testing.expect(!try toggle(db, "https://example.test/", "Example"));
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM bookmarks", &.{}));
    for ([_][]const u8{ "", "about:blank", "broder://history/", "javascript:alert(1)", "https://example.test/a b" }) |url| {
        try std.testing.expectEqual(State.unavailable, state(db, url));
        try std.testing.expectError(error.InvalidDestination, toggle(db, url, "Invalid"));
    }
    try std.testing.expectError(error.SQLite, db.exec("INSERT INTO bookmarks(type,title,url,created_at) VALUES ('group','Group','https://example.test/',0)"));
}

test "bookmark groups rename move and delete with their links" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    _ = try toggle(db, "https://one.test/", "One");
    _ = try toggle(db, "https://two.test/", "");
    const created = j.object();
    j.set(created, "title", o.string(" Work "));
    const group = j.get(try createGroup(db, created), "id");
    const move = j.object();
    j.set(move, "id", o.string("1"));
    j.set(move, "parentId", group);
    j.set(move, "title", o.string("First"));
    try update(db, move);
    const result = try snapshot(db, j.object(), false);
    try std.testing.expectEqual(@as(usize, 3), itemCount(result));
    try std.testing.expectEqualStrings("group", o.text(j.get(entry(result, 0), "type")));
    try std.testing.expectEqualStrings("Work", o.text(j.get(entry(result, 0), "title")));
    try std.testing.expect(j.is(j.get(entry(result, 0), "url"), "NSNull"));
    try std.testing.expectEqualStrings("", o.text(j.get(entry(result, 1), "title")));
    try std.testing.expectEqualStrings("First", o.text(j.get(entry(result, 2), "title")));
    try std.testing.expectEqualStrings(o.text(group), o.text(j.get(entry(result, 2), "parentId")));
    try std.testing.expect(o.send(o.cls("NSJSONSerialization"), "isValidJSONObject:", bool, .{result}));
    // Groups hold links only and need a name; links move only into groups.
    const nested = j.object();
    j.set(nested, "id", group);
    j.set(nested, "parentId", o.string("2"));
    try std.testing.expectError(error.InvalidParameters, update(db, nested));
    const into_link = j.object();
    j.set(into_link, "id", o.string("1"));
    j.set(into_link, "parentId", o.string("2"));
    try std.testing.expectError(error.MissingBookmark, update(db, into_link));
    const unnamed = j.object();
    j.set(unnamed, "id", group);
    j.set(unnamed, "title", o.string("  "));
    try std.testing.expectError(error.InvalidParameters, update(db, unnamed));
    const ungroup = j.object();
    j.set(ungroup, "id", o.string("1"));
    j.set(ungroup, "parentId", j.nullValue());
    try update(db, ungroup);
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM bookmarks WHERE parent_id IS NOT NULL", &.{}));
    try update(db, move);
    try delete(db, ids(&.{o.text(group)}));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM bookmarks", &.{}));
    try std.testing.expectEqualStrings("https://two.test/", address(try resolve(db, o.string("2"))));
    try std.testing.expect(try resolve(db, o.string("1")) == null);
}

fn address(url: ?o.Id) []const u8 {
    return @import("address.zig").absolute(url.?);
}

test "bookmark requests reject malformed parameters before writing" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    _ = try toggle(db, "https://one.test/", "One");
    try std.testing.expectError(error.InvalidParameters, snapshot(db, null, false));
    const spoofed = j.object();
    j.set(spoofed, "profile", o.string("regular"));
    try std.testing.expectError(error.InvalidParameters, snapshot(db, spoofed, false));
    try std.testing.expectError(error.InvalidParameters, createGroup(db, j.object()));
    const only_id = j.object();
    j.set(only_id, "id", o.string("1"));
    try std.testing.expectError(error.InvalidParameters, update(db, only_id));
    for ([_][]const u8{ "", "01", "+1", "1;DROP TABLE bookmarks", "9223372036854775808" }) |invalid| {
        try std.testing.expectError(error.InvalidBookmarkID, delete(db, ids(&.{ "1", invalid })));
        try std.testing.expectError(error.InvalidBookmarkID, resolve(db, o.string(invalid)));
    }
    try std.testing.expectError(error.InvalidParameters, delete(db, ids(&.{})));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM bookmarks", &.{}));
    const long: [max_title_bytes + 1]u8 = @splat('a');
    const rename = j.object();
    j.set(rename, "id", o.string("1"));
    j.set(rename, "title", o.string(&long));
    try std.testing.expectError(error.InvalidParameters, update(db, rename));
    try std.testing.expectEqualStrings("One", o.text(try db.string("SELECT title FROM bookmarks", &.{})));
}
