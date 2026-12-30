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

fn clip(text: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len <= max_title_bytes) return trimmed;
    // Cut on a UTF-8 boundary.
    var end: usize = max_title_bytes;
    while (end > 0 and trimmed[end] & 0xc0 == 0x80) end -= 1;
    return trimmed[0..end];
}

/// The saved name and group of the page's bookmark, as autoreleased strings
/// (`group` is empty for an ungrouped link), or null when it is not bookmarked.
pub const Saved = struct { title: o.Id, group: o.Id };
pub fn find(db: Database, url: []const u8) !?Saved {
    const row = try db.query("SELECT b.title,COALESCE(g.title,'') FROM bookmarks AS b LEFT JOIN bookmarks AS g ON g.id=b.parent_id WHERE b.url=?", &.{.{ .text = url }});
    defer row.deinit();
    if (!try row.next()) return null;
    return .{ .title = o.string(row.text(0)), .group = o.string(row.text(1)) };
}

/// Autoreleased NSArray of every group's title, sorted.
pub fn groupTitles(db: Database) !o.Id {
    const rows = try db.query("SELECT title FROM bookmarks WHERE type='group' ORDER BY title COLLATE NOCASE,id", &.{});
    defer rows.deinit();
    const titles = j.array();
    while (try rows.next()) if (o.string(rows.text(0))) |title| j.add(titles, title);
    return titles;
}

/// Bookmarks the page, or renames and regroups its bookmark. An empty `group`
/// leaves it ungrouped; a group name that does not exist yet is created.
pub fn save(db: Database, url: []const u8, title: []const u8, group: []const u8) !void {
    _ = try history.destination(url);
    const group_name = clip(group);
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    var parent: sql.Value = .null;
    if (group_name.len != 0) {
        const existing = try db.scalar("SELECT id FROM bookmarks WHERE type='group' AND title=? COLLATE NOCASE ORDER BY id LIMIT 1", &.{.{ .text = group_name }});
        if (existing != 0) parent = .{ .integer = existing } else {
            try db.execute("INSERT INTO bookmarks(type,title,created_at) VALUES ('group',?,unixepoch('subsec'))", &.{.{ .text = group_name }});
            parent = .{ .integer = db.lastID() };
        }
    }
    try db.execute(
        \\INSERT INTO bookmarks(type,title,url,parent_id,created_at) VALUES ('link',?,?,?,unixepoch('subsec'))
        \\ON CONFLICT(url) DO UPDATE SET title=excluded.title,parent_id=excluded.parent_id
    , &.{ .{ .text = clip(title) }, .{ .text = url }, parent });
    try db.exec("COMMIT");
}

pub fn remove(db: Database, url: []const u8) !void {
    try db.execute("DELETE FROM bookmarks WHERE url=?", &.{.{ .text = url }});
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

test "bookmark save names regroups and removes the page and refuses privileged pages" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    try std.testing.expectEqual(State.absent, state(db, "https://example.test/"));
    try std.testing.expect(try find(db, "https://example.test/") == null);
    try save(db, "https://example.test/", "  Example  ", "");
    try std.testing.expectEqual(State.present, state(db, "https://example.test/"));
    var saved = (try find(db, "https://example.test/")).?;
    try std.testing.expectEqualStrings("Example", o.text(saved.title));
    try std.testing.expectEqualStrings("", o.text(saved.group));
    // A typed group is created once and matched case-insensitively afterwards.
    try save(db, "https://example.test/", "Renamed", " Reading ");
    try save(db, "https://other.test/", "Other", "reading");
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM bookmarks WHERE type='group'", &.{}));
    try std.testing.expectEqual(@as(i64, 2), try db.scalar("SELECT count(*) FROM bookmarks WHERE type='link' AND parent_id IS NOT NULL", &.{}));
    saved = (try find(db, "https://example.test/")).?;
    try std.testing.expectEqualStrings("Renamed", o.text(saved.title));
    try std.testing.expectEqualStrings("Reading", o.text(saved.group));
    try std.testing.expectEqual(@as(usize, 1), o.send(try groupTitles(db), "count", usize, .{}));
    try save(db, "https://example.test/", "Renamed", "");
    try std.testing.expectEqualStrings("", o.text((try find(db, "https://example.test/")).?.group));
    try remove(db, "https://example.test/");
    try std.testing.expectEqual(State.absent, state(db, "https://example.test/"));
    const long: [max_title_bytes + 10]u8 = @splat('a');
    try save(db, "https://long.test/", &long, "");
    try std.testing.expectEqual(@as(usize, max_title_bytes), o.text((try find(db, "https://long.test/")).?.title).len);
    for ([_][]const u8{ "", "about:blank", "origami://history/", "javascript:alert(1)", "https://example.test/a b" }) |url| {
        try std.testing.expectEqual(State.unavailable, state(db, url));
        try std.testing.expectError(error.InvalidDestination, save(db, url, "Invalid", ""));
    }
    try std.testing.expectError(error.SQLite, db.exec("INSERT INTO bookmarks(type,title,url,created_at) VALUES ('group','Group','https://example.test/',0)"));
}

test "bookmark groups rename move and delete with their links" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.openEphemeral();
    defer db.deinit();
    try save(db, "https://one.test/", "One", "");
    try save(db, "https://two.test/", "", "");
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
    try save(db, "https://one.test/", "One", "");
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
