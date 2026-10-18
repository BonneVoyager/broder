const std = @import("std");
const o = @import("objc.zig");
const address = @import("address.zig");
const Connection = opaque {};
const Statement = opaque {};
extern "c" fn sqlite3_open_v2([*:0]const u8, *?*Connection, c_int, ?[*:0]const u8) c_int;
extern "c" fn sqlite3_close(?*Connection) c_int;
extern "c" fn sqlite3_busy_timeout(?*Connection, c_int) c_int;
extern "c" fn sqlite3_exec(?*Connection, [*:0]const u8, ?*anyopaque, ?*anyopaque, ?*anyopaque) c_int;
extern "c" fn sqlite3_prepare_v2(?*Connection, [*]const u8, c_int, *?*Statement, ?*anyopaque) c_int;
extern "c" fn sqlite3_finalize(?*Statement) c_int;
extern "c" fn sqlite3_step(?*Statement) c_int;
extern "c" fn sqlite3_bind_text(?*Statement, c_int, [*]const u8, c_int, ?*const anyopaque) c_int;
extern "c" fn sqlite3_bind_blob(?*Statement, c_int, [*]const u8, c_int, ?*const anyopaque) c_int;
extern "c" fn sqlite3_bind_int64(?*Statement, c_int, i64) c_int;
extern "c" fn sqlite3_bind_double(?*Statement, c_int, f64) c_int;
extern "c" fn sqlite3_bind_null(?*Statement, c_int) c_int;
extern "c" fn sqlite3_column_text(?*Statement, c_int) ?[*:0]const u8;
extern "c" fn sqlite3_column_int64(?*Statement, c_int) i64;
extern "c" fn sqlite3_column_double(?*Statement, c_int) f64;
extern "c" fn sqlite3_column_type(?*Statement, c_int) c_int;
extern "c" fn sqlite3_column_blob(?*Statement, c_int) ?[*]const u8;
extern "c" fn sqlite3_column_bytes(?*Statement, c_int) c_int;
extern "c" fn sqlite3_last_insert_rowid(?*Connection) i64;
extern "c" fn sqlite3_errmsg(?*Connection) [*:0]const u8;

pub const Value = union(enum) { text: []const u8, integer: i64, real: f64, blob: []const u8, null };
pub const Query = struct {
    stmt: *Statement,
    pub fn deinit(self: Query) void {
        _ = sqlite3_finalize(self.stmt);
    }
    pub fn next(self: Query) !bool {
        return switch (sqlite3_step(self.stmt)) {
            100 => true,
            101 => false,
            else => error.SQLite,
        };
    }
    pub fn text(self: Query, col: c_int) []const u8 {
        const ptr = sqlite3_column_text(self.stmt, col) orelse return "";
        return ptr[0..@intCast(sqlite3_column_bytes(self.stmt, col))];
    }
    pub fn isNull(self: Query, col: c_int) bool {
        return sqlite3_column_type(self.stmt, col) == 5;
    }
    pub fn integer(self: Query, col: c_int) i64 {
        return sqlite3_column_int64(self.stmt, col);
    }
    pub fn real(self: Query, col: c_int) f64 {
        return sqlite3_column_double(self.stmt, col);
    }
    pub fn blob(self: Query, col: c_int) ?[]const u8 {
        if (self.isNull(col)) return null;
        const ptr = sqlite3_column_blob(self.stmt, col) orelse return &.{};
        return ptr[0..@intCast(sqlite3_column_bytes(self.stmt, col))];
    }
};
/// Confined to the AppKit main thread. SQL rows borrow statement storage.
pub const Database = struct {
    handle: *Connection,
    pub fn openEphemeral() !Database {
        const db = try open(":memory:");
        errdefer db.deinit();
        try db.exec("PRAGMA temp_store=MEMORY");
        return db;
    }
    pub fn open(path: [:0]const u8) !Database {
        var connection: ?*Connection = null;
        if (sqlite3_open_v2(path, &connection, 2 | 4 | 0x10000, null) != 0) {
            _ = sqlite3_close(connection);
            return error.SQLiteOpen;
        }
        const self: Database = .{ .handle = connection.? };
        errdefer self.deinit();
        _ = sqlite3_busy_timeout(self.handle, 2000);
        try self.exec("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON");
        const version = try self.scalar("PRAGMA user_version", &.{});
        if (version > 7) return error.NewerProfileVersion;
        try @import("search_sqlite.zig").register(@ptrCast(self.handle));
        const had_fts = version < 5 and try self.scalar("SELECT count(*) FROM sqlite_master WHERE name='visits_search'", &.{}) > 0;
        try self.exec("BEGIN IMMEDIATE");
        errdefer self.exec("ROLLBACK") catch {};
        try self.exec(@embedFile("schema.sql"));
        if (version == 1 and try self.hasColumn("tabs", "zoom")) {
            {
                const rows = try self.query("SELECT url, zoom FROM tabs WHERE url IS NOT NULL AND zoom != 1 ORDER BY position", &.{});
                defer rows.deinit();
                while (try rows.next()) {
                    if (address.origin(address.url(rows.text(0)))) |origin| try self.execute("INSERT OR IGNORE INTO site_zoom(origin,level) VALUES (?,?)", &.{ .{ .text = o.text(origin) }, .{ .real = rows.real(1) } });
                }
            }
            try self.exec("ALTER TABLE tabs DROP COLUMN zoom");
        }
        if (version < 3 and !try self.hasColumn("tab_focus", "last_active_at")) try self.exec("ALTER TABLE tab_focus ADD COLUMN last_active_at REAL NOT NULL DEFAULT 0");
        if (version < 7 and !try self.hasColumn("closed_tabs", "closed_at")) try self.exec("ALTER TABLE closed_tabs ADD COLUMN closed_at REAL NOT NULL DEFAULT 0");
        if (version < 5) try self.exec(@embedFile("remove_fts.sql"));
        try self.exec(@embedFile("commands.sql"));
        try self.exec("PRAGMA user_version=7; COMMIT");
        // Reclaim the experimental index pages once, after the migration transaction.
        if (had_fts) try self.exec("VACUUM");
        return self;
    }
    pub fn deinit(self: Database) void {
        _ = sqlite3_close(self.handle);
    }
    pub fn message(self: Database) []const u8 {
        return std.mem.span(sqlite3_errmsg(self.handle));
    }
    pub fn exec(self: Database, sql: [:0]const u8) !void {
        if (sqlite3_exec(self.handle, sql, null, null, null) != 0) return error.SQLite;
    }
    pub fn query(self: Database, sql: []const u8, values: []const Value) !Query {
        var statement: ?*Statement = null;
        if (sqlite3_prepare_v2(self.handle, sql.ptr, @intCast(sql.len), &statement, null) != 0) return error.SQLite;
        const q = Query{ .stmt = statement orelse return error.EmptySQL };
        errdefer q.deinit();
        for (values, 1..) |value, i| {
            const index: c_int = @intCast(i);
            const transient: *const anyopaque = @ptrFromInt(std.math.maxInt(usize));
            const status = switch (value) {
                .text => |v| sqlite3_bind_text(q.stmt, index, v.ptr, @intCast(v.len), transient),
                .integer => |v| sqlite3_bind_int64(q.stmt, index, v),
                .real => |v| sqlite3_bind_double(q.stmt, index, v),
                .blob => |v| sqlite3_bind_blob(q.stmt, index, v.ptr, @intCast(v.len), transient),
                .null => sqlite3_bind_null(q.stmt, index),
            };
            if (status != 0) return error.SQLite;
        }
        return q;
    }
    pub fn execute(self: Database, sql: []const u8, values: []const Value) !void {
        const q = try self.query(sql, values);
        defer q.deinit();
        if (try q.next()) return error.UnexpectedSQLRow;
    }
    pub fn scalar(self: Database, sql: []const u8, values: []const Value) !i64 {
        const q = try self.query(sql, values);
        defer q.deinit();
        return if (try q.next()) q.integer(0) else 0;
    }
    pub fn string(self: Database, sql: []const u8, values: []const Value) !o.Id {
        const q = try self.query(sql, values);
        defer q.deinit();
        return if (try q.next() and !q.isNull(0)) o.string(q.text(0)) else null;
    }
    pub fn setting(self: Database, key: []const u8) !o.Id {
        return self.string("SELECT value FROM settings WHERE key=?", &.{.{ .text = key }});
    }
    pub fn setSetting(self: Database, key: []const u8, value: ?[]const u8) !void {
        if (value) |v| try self.execute("INSERT INTO settings(key,value) VALUES (?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", &.{ .{ .text = key }, .{ .text = v } }) else try self.execute("DELETE FROM settings WHERE key=?", &.{.{ .text = key }});
    }
    pub fn lastID(self: Database) i64 {
        return sqlite3_last_insert_rowid(self.handle);
    }
    fn hasColumn(self: Database, table: []const u8, column: []const u8) !bool {
        var buf: [128]u8 = undefined;
        const q = try self.query(try std.fmt.bufPrint(&buf, "PRAGMA table_info({s})", .{table}), &.{});
        defer q.deinit();
        while (try q.next()) {
            if (std.mem.eql(u8, q.text(1), column)) return true;
        }
        return false;
    }
};
test "transaction rollback and literal Unicode SQL search" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    try db.exec("BEGIN IMMEDIATE");
    try db.setSetting("example", "uncommitted");
    try std.testing.expectError(error.SQLite, db.exec("INSERT INTO nonexistent_table VALUES (1)"));
    try db.exec("ROLLBACK");
    try std.testing.expect(try db.setting("example") == null);
    try db.setSetting("example", "committed");
    try std.testing.expectEqualStrings("committed", o.text(try db.setting("example")));
}

test "on-disk persistence across connections version-one migration and newer-profile refusal" {
    const pool = o.pool();
    defer o.release(pool);
    const id = o.send(o.send(o.cls("NSUUID"), "UUID", o.Id, .{}), "UUIDString", o.Id, .{});
    const directory = o.send(o.string("/tmp/broder-zig-db-"), "stringByAppendingString:", o.Id, .{id});
    const manager = o.send(o.cls("NSFileManager"), "defaultManager", o.Id, .{});
    var error_: o.Id = null;
    try std.testing.expect(o.send(manager, "createDirectoryAtPath:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(o.Id, null), &error_ }));
    defer {
        _ = o.send(manager, "removeItemAtPath:error:", bool, .{ directory, &error_ });
    }
    const path = o.send(directory, "stringByAppendingPathComponent:", o.Id, .{o.string("Broder.sqlite")});
    const z = std.mem.span(o.send(path, "UTF8String", [*:0]const u8, .{}));
    {
        const db = try Database.open(z);
        defer db.deinit();
        try db.setSetting("example", "committed");
        const reader = try Database.open(z);
        defer reader.deinit();
        try std.testing.expectEqualStrings("committed", o.text(try reader.setting("example")));
        try db.exec("ALTER TABLE tabs ADD COLUMN zoom REAL NOT NULL DEFAULT 1; INSERT INTO windows(id,position) VALUES ('w',0); INSERT INTO tabs(id,window_id,position,kind,title,url,zoom) VALUES ('t','w',0,'web','Old','https://legacy.test/a',1.4); PRAGMA user_version=1;");
    }
    {
        const migrated = try Database.open(z);
        defer migrated.deinit();
        const rows = try migrated.query("SELECT origin,level FROM site_zoom", &.{});
        defer rows.deinit();
        try std.testing.expect(try rows.next());
        try std.testing.expectEqualStrings("https://legacy.test", rows.text(0));
        try std.testing.expectEqual(@as(f64, 1.4), rows.real(1));
        try std.testing.expect(!try migrated.hasColumn("tabs", "zoom"));
        try std.testing.expectEqual(@as(i64, 1), try migrated.scalar("SELECT count(*) FROM tabs WHERE broder_matches('legacy',title,url)", &.{}));
        try migrated.exec("PRAGMA user_version=8");
    }
    try std.testing.expectError(error.NewerProfileVersion, Database.open(z));
}

test "version-five migration adds persistent tab sources without rewriting tabs" {
    const pool = o.pool();
    defer o.release(pool);
    const id = o.send(o.send(o.cls("NSUUID"), "UUID", o.Id, .{}), "UUIDString", o.Id, .{});
    const path = o.send(o.string("/tmp/broder-tab-sources-"), "stringByAppendingString:", o.Id, .{id});
    const z = std.mem.span(o.send(path, "UTF8String", [*:0]const u8, .{}));
    defer _ = o.send(o.send(o.cls("NSFileManager"), "defaultManager", o.Id, .{}), "removeItemAtPath:error:", bool, .{ path, @as(o.Id, null) });
    {
        const db = try Database.open(z);
        defer db.deinit();
        try db.exec("DROP TABLE tab_sources; PRAGMA user_version=5; INSERT INTO windows(id,position,selected_tab_id) VALUES ('w',0,'source'); INSERT INTO tabs VALUES ('source','w',2,'web','about:blank','Source'),('child','w',7,'web',NULL,'Child')");
    }
    {
        const db = try Database.open(z);
        defer db.deinit();
        try std.testing.expectEqual(@as(i64, 7), try db.scalar("PRAGMA user_version", &.{}));
        try std.testing.expectEqual(@as(i64, 2), try db.scalar("SELECT count(*) FROM tabs", &.{}));
        try std.testing.expectEqual(@as(i64, 2), try db.scalar("SELECT position FROM tabs WHERE id='source'", &.{}));
        try std.testing.expectEqual(@as(i64, 7), try db.scalar("SELECT position FROM tabs WHERE id='child'", &.{}));
        try std.testing.expectEqualStrings("source", o.text(try db.string("SELECT selected_tab_id FROM windows WHERE id='w'", &.{})));
        try db.exec("INSERT INTO tab_sources VALUES ('child','source')");
    }
    {
        const db = try Database.open(z);
        defer db.deinit();
        try std.testing.expectEqualStrings("source", o.text(try db.string("SELECT source_tab_id FROM tab_sources WHERE tab_id='child'", &.{})));
        try db.exec("DELETE FROM tabs WHERE id='source'");
        try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM tab_sources", &.{}));
        try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM tabs", &.{}));
        try std.testing.expectEqualStrings("ok", o.text(try db.string("PRAGMA integrity_check", &.{})));
    }
}

test "binary values distinguish empty blobs null and embedded NUL text" {
    const db = try Database.open(":memory:");
    defer db.deinit();
    try db.exec("CREATE TABLE data(text TEXT, data BLOB, empty BLOB, missing BLOB)");
    try db.execute("INSERT INTO data VALUES (?,?,?,?)", &.{ .{ .text = "a\x00b" }, .{ .blob = &.{ 0, 255, 2 } }, .{ .blob = &.{} }, .null });
    const row = try db.query("SELECT * FROM data", &.{});
    defer row.deinit();
    try std.testing.expect(try row.next());
    try std.testing.expectEqualStrings("a\x00b", row.text(0));
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 2 }, row.blob(1).?);
    try std.testing.expectEqual(@as(usize, 0), row.blob(2).?.len);
    try std.testing.expect(row.blob(3) == null);
}

test "original Broder version-three profile preserves every persisted table" {
    const pool = o.pool();
    defer o.release(pool);
    const id = o.send(o.send(o.cls("NSUUID"), "UUID", o.Id, .{}), "UUIDString", o.Id, .{});
    const directory = o.send(o.string("/tmp/broder-profile-"), "stringByAppendingString:", o.Id, .{id});
    const manager = o.send(o.cls("NSFileManager"), "defaultManager", o.Id, .{});
    var error_: o.Id = null;
    try std.testing.expect(o.send(manager, "createDirectoryAtPath:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(o.Id, null), &error_ }));
    defer _ = o.send(manager, "removeItemAtPath:error:", bool, .{ directory, &error_ });
    const path = o.send(directory, "stringByAppendingPathComponent:", o.Id, .{o.string("Broder.sqlite")});
    const original = o.send(directory, "stringByAppendingPathComponent:", o.Id, .{o.string("original.sqlite")});
    const z = std.mem.span(o.send(path, "UTF8String", [*:0]const u8, .{}));
    {
        // Start with the actual old schema, without first running the new schema.
        var connection: ?*Connection = null;
        try std.testing.expectEqual(@as(c_int, 0), sqlite3_open_v2(z, &connection, 2 | 4, null));
        const fixture = Database{ .handle = connection.? };
        defer fixture.deinit();
        try fixture.exec(@embedFile("fixtures/profile_v3.sql"));
        try fixture.exec(@embedFile("commands.sql"));
        try fixture.exec(
            \\INSERT INTO settings VALUES ('active_window','w'),('adblock.enabled','1'),('adblock.rule_count','1'),('adblock.updated_at','100'),('adblock.identifier','Broder-EasyList-existing'),('zoom.default','1.25'),('downloads.directory','file:///tmp/existing/'),('permission.camera','deny'),('future_setting','preserve me');
            \\INSERT INTO windows VALUES ('w',0,'t','{{100, 200}, {1180, 800}}');
            \\INSERT INTO tabs VALUES ('t','w',0,'web','https://example.test/caf%C3%A9','Café'),('s','w',1,'settings',NULL,'Settings');
            \\INSERT INTO tab_focus VALUES ('t','w',42,100.5);
            \\INSERT INTO closed_tabs VALUES (17,'web','https://closed.test','Closed');
            \\INSERT INTO permission_sites VALUES ('https://example.test');
            \\INSERT INTO permission_overrides VALUES ('https://example.test','camera','allow');
            \\INSERT INTO downloads VALUES ('d','https://example.test/file','file:///tmp/file','file','interrupted',100,50,100,0.5,'Offline',X'00FF10');
            \\INSERT INTO visits VALUES (9,'https://example.test/caf%C3%A9','Café',100.5);
            \\INSERT INTO visit_links VALUES (9,'https://redirect.test');
            \\INSERT INTO filters VALUES ('easylist','[{"trigger":{"url-filter":"ad"},"action":{"type":"block"}}]');
            \\INSERT INTO site_zoom VALUES ('https://example.test',1.5);
            \\INSERT INTO link_preferences VALUES ('example.test','org.example.app','Example','browser','https://example.test/');
        );
        try fixture.execute("VACUUM INTO ?", &.{.{ .text = o.text(original) }});
    }
    const migrated = try Database.open(z);
    defer migrated.deinit();
    try std.testing.expectEqual(@as(i64, 7), try migrated.scalar("PRAGMA user_version", &.{}));
    try migrated.execute("ATTACH DATABASE ? AS previous", &.{.{ .text = o.text(original) }});
    inline for (.{ "settings", "windows", "tabs", "tab_focus", "permission_sites", "permission_overrides", "downloads", "visits", "visit_links", "commands", "filters", "site_zoom", "link_preferences" }) |table| {
        try std.testing.expectEqual(@as(i64, 0), try migrated.scalar("SELECT count(*) FROM (SELECT * FROM main." ++ table ++ " EXCEPT SELECT * FROM previous." ++ table ++ ")", &.{}));
        try std.testing.expectEqual(@as(i64, 0), try migrated.scalar("SELECT count(*) FROM (SELECT * FROM previous." ++ table ++ " EXCEPT SELECT * FROM main." ++ table ++ ")", &.{}));
    }
    try std.testing.expectEqual(@as(i64, 0), try migrated.scalar("SELECT count(*) FROM (SELECT sequence,kind,url,title FROM main.closed_tabs EXCEPT SELECT * FROM previous.closed_tabs)", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try migrated.scalar("SELECT count(*) FROM closed_tabs WHERE closed_at!=0", &.{}));
    try std.testing.expectEqualStrings("ok", o.text(try migrated.string("PRAGMA integrity_check", &.{})));
    try std.testing.expectEqual(@as(i64, 1), try migrated.scalar("SELECT count(*) FROM visits WHERE broder_matches('cafe',title,url)", &.{}));
}

test "SQLite caches the Zig matcher for a query and releases it with the statement" {
    const db = try Database.open(":memory:");
    defer db.deinit();
    const matcher = @import("search_sqlite.zig");
    const created = matcher.test_creations;
    const destroyed = matcher.test_destructions;
    const rows = try db.query("WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<100) SELECT broder_matches(?, 'Café '||i, NULL) FROM n", &.{.{ .text = "CAFE" }});
    {
        defer rows.deinit();
        var count: usize = 0;
        while (try rows.next()) {
            try std.testing.expectEqual(@as(i64, 1), rows.integer(0));
            count += 1;
        }
        try std.testing.expectEqual(@as(usize, 100), count);
        try std.testing.expectEqual(created + 1, matcher.test_creations);
    }
    try std.testing.expectEqual(destroyed + 1, matcher.test_destructions);
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT broder_matches(?,?,?)", &.{ .{ .text = "a\x00b" }, .{ .text = "a\x00b" }, .null }));
}

test "version-four FTS migration preserves history and reclaims index pages" {
    const pool = o.pool();
    defer o.release(pool);
    const id = o.send(o.send(o.cls("NSUUID"), "UUID", o.Id, .{}), "UUIDString", o.Id, .{});
    const path = o.send(o.string("/tmp/broder-zig-remove-fts-"), "stringByAppendingString:", o.Id, .{id});
    const z = std.mem.span(o.send(path, "UTF8String", [*:0]const u8, .{}));
    defer {
        var error_: o.Id = null;
        _ = o.send(o.send(o.cls("NSFileManager"), "defaultManager", o.Id, .{}), "removeItemAtPath:error:", bool, .{ path, &error_ });
    }
    var before: i64 = 0;
    {
        const db = try Database.open(z);
        defer db.deinit();
        try db.exec("WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<1000) INSERT INTO visits SELECT i,'https://example.test/'||i,'Café example '||i,i FROM n");
        try db.exec(@embedFile("fixtures/fts_v4.sql"));
        try db.exec("PRAGMA user_version=4");
        before = try db.scalar("PRAGMA page_count", &.{});
    }
    {
        const db = try Database.open(z);
        defer db.deinit();
        try std.testing.expectEqual(@as(i64, 7), try db.scalar("PRAGMA user_version", &.{}));
        try std.testing.expectEqual(@as(i64, 1000), try db.scalar("SELECT count(*) FROM visits", &.{}));
        try std.testing.expectEqual(@as(i64, 1000), try db.scalar("SELECT count(*) FROM visits WHERE broder_matches('cafe',title,url)", &.{}));
        try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM sqlite_master WHERE name LIKE '%_search%'", &.{}));
        try std.testing.expect(try db.scalar("PRAGMA page_count", &.{}) < before);
        try std.testing.expectEqual(@as(i64, 0), try db.scalar("PRAGMA freelist_count", &.{}));
    }
}

test "ephemeral profile runs normal features without changing an on-disk profile" {
    const pool = o.pool();
    defer o.release(pool);
    const model = @import("store.zig");
    const path = o.send(o.string("/tmp/broder-private-isolation-"), "stringByAppendingString:", o.Id, .{model.uuid()});
    const z = std.mem.span(o.send(path, "UTF8String", [*:0]const u8, .{}));
    defer _ = o.send(o.send(o.cls("NSFileManager"), "defaultManager", o.Id, .{}), "removeItemAtPath:error:", bool, .{ path, @as(o.Id, null) });
    {
        const disk = try Database.open(z);
        defer disk.deinit();
        try disk.setSetting("sentinel", "regular");
        const memory = try Database.openEphemeral();
        defer memory.deinit();
        var window = try model.Store.init(memory, null);
        defer window.deinit();
        const tab = try window.add(.web, address.url("https://private.test/secret"), true);
        _ = try model.record(memory, address.url("https://private.test/secret"), "Private", 1, &.{});
        try window.close(tab);
        try std.testing.expect(try window.reopen() != null);
        try memory.setSetting("sentinel", "private");
        try @import("policies.zig").set(memory, .camera, "https://private.test", .allow);
        try model.setZoom(memory, address.url("https://private.test"), 1.5);
        try memory.exec("INSERT INTO downloads(id,source,name,status,started_at) VALUES ('private','https://private.test/file','file','completed',1)");
        try std.testing.expectEqual(@as(i64, 1), try memory.scalar("SELECT count(*) FROM visits", &.{}));
    }
    // Reopening the actual disk file also checks what could be restored next launch.
    const disk = try Database.open(z);
    defer disk.deinit();
    try std.testing.expectEqualStrings("regular", o.text(try disk.setting("sentinel")));
    inline for (.{ "windows", "tabs", "closed_tabs", "visits", "downloads", "permission_sites", "site_zoom" }) |table| {
        try std.testing.expectEqual(@as(i64, 0), try disk.scalar("SELECT count(*) FROM " ++ table, &.{}));
    }
}
