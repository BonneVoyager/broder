const std = @import("std");
const o = @import("objc.zig");
const a = @import("address.zig");
const omnibox = @import("omnibox/input.zig");
const sql = @import("database.zig");
pub const Database = sql.Database;
pub const Value = sql.Value;
pub const Kind = enum {
    web,
    history,
    downloads,
    settings,
    extensions,
    bookmarks,
    pub fn title(self: Kind) []const u8 {
        return switch (self) {
            .web => "New Tab",
            .history => "History",
            .downloads => "Downloads",
            .settings => "Settings",
            .extensions => "Extensions",
            .bookmarks => "Bookmarks",
        };
    }
    pub fn symbol(self: Kind) []const u8 {
        return switch (self) {
            .web => "globe",
            .history => "clock",
            .downloads => "arrow.down.circle",
            .settings => "gearshape",
            .extensions => "puzzlepiece.extension",
            .bookmarks => "bookmark",
        };
    }
};
pub fn uuid() o.Id {
    return o.send(o.send(o.cls("NSUUID"), "UUID", o.Id, .{}), "UUIDString", o.Id, .{});
}
pub fn now() f64 {
    return o.send(o.send(o.cls("NSDate"), "date", o.Id, .{}), "timeIntervalSince1970", f64, .{});
}
fn t(s: []const u8) Value {
    return .{ .text = s };
}
fn obj(s: o.Id) Value {
    return if (s == null) .null else t(o.text(s));
}

/// SQLite is the authority for tab identity, order, selection and recent focus.
pub const Store = struct {
    db: Database,
    window: o.Id,
    palette: bool = false,
    pub fn init(db: Database, existing: o.Id) !Store {
        const id = existing orelse uuid();
        try db.execute("INSERT OR IGNORE INTO windows(id,position) VALUES (?,(SELECT COALESCE(MAX(position),-1)+1 FROM windows))", &.{obj(id)});
        const self: Store = .{ .db = db, .window = o.retain(id) };
        return self;
    }
    pub fn deinit(self: *Store) void {
        o.release(self.window);
    }
    pub fn selected(self: Store) !o.Id {
        return self.db.string("SELECT selected_tab_id FROM windows WHERE id=?", &.{obj(self.window)});
    }
    pub fn count(self: Store) !usize {
        return @intCast(try self.db.scalar("SELECT count(*) FROM tabs WHERE window_id=?", &.{obj(self.window)}));
    }
    pub fn rows(self: Store) !sql.Query {
        return self.db.query("SELECT id,kind,url,title FROM tabs WHERE window_id=? ORDER BY position", &.{obj(self.window)});
    }
    pub fn add(self: *Store, kind: Kind, url: o.Id, select_tab: bool) !o.Id {
        return self.insert(kind, url, select_tab, null);
    }
    pub fn addFrom(self: *Store, source: o.Id, url: o.Id, select_tab: bool) !o.Id {
        if (source == null) return error.TabNotFound;
        return self.insert(.web, url, select_tab, source);
    }
    fn ensurePageCapacity(self: Store, added: usize) !void {
        if (try self.db.scalar("SELECT popup FROM windows WHERE id=?", &.{obj(self.window)}) == 0) return;
        if (added > 1 or try self.count() > 1 - added) return error.PopupWindowFull;
    }
    fn insert(self: *Store, kind: Kind, url: o.Id, select_tab: bool, source: o.Id) !o.Id {
        const id = uuid();
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try self.ensurePageCapacity(1);
        const position = if (source != null) position: {
            if (try self.db.scalar("SELECT count(*) FROM tabs WHERE id=? AND window_id=?", &.{ obj(source), obj(self.window) }) == 0) return error.TabNotFound;
            // Keep repeated opens in creation order, including nested link tabs.
            // Manual reordering/moving detaches the affected tab from its group.
            const next = try self.db.scalar(
                \\WITH RECURSIVE related(id) AS (
                \\  SELECT ? UNION SELECT tab_id FROM tab_sources JOIN related ON source_tab_id=related.id
                \\)
                \\SELECT MAX(position)+1 FROM tabs JOIN related ON tabs.id=related.id WHERE window_id=?
            , &.{ obj(source), obj(self.window) });
            try self.db.execute("UPDATE tabs SET position=position+1 WHERE window_id=? AND position>=?", &.{ obj(self.window), .{ .integer = next } });
            break :position next;
        } else try self.db.scalar("SELECT COALESCE(MAX(position),-1)+1 FROM tabs WHERE window_id=?", &.{obj(self.window)});
        try self.db.execute("INSERT INTO tabs(id,window_id,position,kind,url,title) VALUES (?,?,?,?,?,?)", &.{ obj(id), obj(self.window), .{ .integer = position }, t(@tagName(kind)), if (url == null) .null else t(a.absolute(url)), t(kind.title()) });
        if (source != null) try self.db.execute("INSERT INTO tab_sources(tab_id,source_tab_id) VALUES (?,?)", &.{ obj(id), obj(source) });
        if (select_tab or try self.selected() == null) try self.selectRow(id);
        try self.db.exec("COMMIT");
        if (select_tab) {
            self.palette = kind == .web and url == null;
        }
        return id;
    }
    fn selectRow(self: Store, id: o.Id) !void {
        try self.db.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=(SELECT selected_tab_id FROM windows WHERE id=?)", &.{ .{ .real = now() }, obj(self.window) });
        try self.db.execute("UPDATE windows SET selected_tab_id=? WHERE id=?", &.{ obj(id), obj(self.window) });
        try self.db.execute("INSERT INTO tab_focus(tab_id,window_id,sequence,last_active_at) VALUES (?,?,(SELECT COALESCE(MAX(sequence),0)+1 FROM tab_focus),?) ON CONFLICT(tab_id) DO UPDATE SET window_id=excluded.window_id,sequence=excluded.sequence,last_active_at=excluded.last_active_at", &.{ obj(id), obj(self.window), .{ .real = now() } });
    }
    pub fn select(self: *Store, id: o.Id) !void {
        if (try self.db.scalar("SELECT count(*) FROM tabs WHERE id=? AND window_id=?", &.{ obj(id), obj(self.window) }) == 0) return;
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try self.selectRow(id);
        try self.db.setSetting("active_window", o.text(self.window));
        try self.db.exec("COMMIT");
        self.palette = false;
    }
    pub fn native(self: *Store, kind: Kind) !o.Id {
        const existing = try self.db.string("SELECT id FROM tabs WHERE window_id=? AND kind=? LIMIT 1", &.{ obj(self.window), t(@tagName(kind)) });
        if (existing) |id| {
            try self.select(id);
            return id;
        }
        return self.add(kind, null, true);
    }
    fn selectAfterRemoval(self: Store, removed: o.Id, preferred: o.Id) !void {
        if (!std.mem.eql(u8, o.text(try self.selected()), o.text(removed))) return;
        if (preferred != null) {
            try self.selectRow(preferred);
            return;
        }
        const previous = try self.db.string("SELECT tabs.id FROM tabs LEFT JOIN tab_focus ON tabs.id=tab_focus.tab_id WHERE tabs.window_id=? ORDER BY tab_focus.sequence DESC,tabs.position LIMIT 1", &.{obj(self.window)});
        if (previous != null) try self.selectRow(previous) else try self.db.execute("UPDATE windows SET selected_tab_id=NULL WHERE id=?", &.{obj(self.window)});
    }
    fn preferredAfterClose(self: Store, id: o.Id) !o.Id {
        const sibling = try self.db.string(
            \\SELECT candidate.id FROM tabs AS closing
            \\JOIN tab_sources AS origin ON origin.tab_id=closing.id
            \\JOIN tab_sources AS related ON related.source_tab_id=origin.source_tab_id
            \\JOIN tabs AS candidate ON candidate.id=related.tab_id
            \\WHERE closing.id=? AND closing.window_id=? AND candidate.window_id=closing.window_id AND candidate.id!=closing.id
            \\ORDER BY (candidate.position<closing.position),ABS(candidate.position-closing.position) LIMIT 1
        , &.{ obj(id), obj(self.window) });
        if (sibling != null) return sibling;
        return self.db.string(
            \\SELECT source.id FROM tab_sources AS origin
            \\JOIN tabs AS source ON source.id=origin.source_tab_id
            \\JOIN tabs AS closing ON closing.id=origin.tab_id
            \\WHERE closing.id=? AND closing.window_id=? AND source.window_id=closing.window_id
        , &.{ obj(id), obj(self.window) });
    }
    pub fn close(self: *Store, id: o.Id) !void {
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        const current_tab = try self.selected();
        const preferred = o.retain(if (std.mem.eql(u8, o.text(current_tab), o.text(id))) try self.preferredAfterClose(id) else null);
        defer o.release(preferred);
        try self.db.execute("INSERT INTO closed_tabs(kind,url,title,closed_at) SELECT kind,url,title,? FROM tabs WHERE id=? AND window_id=?", &.{ .{ .real = now() }, obj(id), obj(self.window) });
        try self.db.execute("DELETE FROM tabs WHERE id=? AND window_id=?", &.{ obj(id), obj(self.window) });
        try self.db.exec("DELETE FROM closed_tabs WHERE sequence NOT IN (SELECT sequence FROM closed_tabs ORDER BY sequence DESC LIMIT 20)");
        try self.selectAfterRemoval(id, preferred);
        try self.db.exec("COMMIT");
        self.palette = false;
        if (try self.count() == 0) {
            _ = try self.add(.web, null, true);
        }
    }
    pub fn reopen(self: *Store) !o.Id {
        const row = try self.db.query("SELECT sequence,kind,url FROM closed_tabs ORDER BY closed_at DESC,sequence DESC LIMIT 1", &.{});
        defer row.deinit();
        if (!try row.next()) return null;
        const sequence = row.integer(0);
        const kind = std.meta.stringToEnum(Kind, row.text(1)) orelse return error.InvalidTabKind;
        const url = if (row.isNull(2)) null else a.url(row.text(2));
        const id = if (kind == .web) try self.add(kind, url, true) else try self.native(kind);
        try self.db.execute("DELETE FROM closed_tabs WHERE sequence=?", &.{.{ .integer = sequence }});
        return id;
    }
    pub const ClosedKind = enum { tab, window };
    pub fn latestClosed(db: Database) !?ClosedKind {
        const row = try db.query(
            "SELECT kind FROM (SELECT 'tab' kind,closed_at,sequence FROM closed_tabs UNION ALL SELECT 'window',closed_at,sequence FROM closed_windows) ORDER BY closed_at DESC,sequence DESC LIMIT 1",
            &.{},
        );
        defer row.deinit();
        if (!try row.next()) return null;
        return std.meta.stringToEnum(ClosedKind, row.text(0));
    }
    pub fn snapshotWindow(self: *Store) !bool {
        if (try self.count() == 0) return false;
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try self.db.execute("INSERT INTO closed_windows(frame,selected_tab_id,closed_at,popup) SELECT frame,selected_tab_id,?,popup FROM windows WHERE id=?", &.{ .{ .real = now() }, obj(self.window) });
        const sequence = try self.db.scalar("SELECT last_insert_rowid()", &.{});
        try self.db.execute(
            "INSERT INTO closed_window_tabs(window_sequence,id,position,kind,url,title,source_tab_id) SELECT ?,tabs.id,tabs.position,tabs.kind,tabs.url,tabs.title,tab_sources.source_tab_id FROM tabs LEFT JOIN tab_sources ON tab_sources.tab_id=tabs.id WHERE tabs.window_id=?",
            &.{ .{ .integer = sequence }, obj(self.window) },
        );
        try self.db.execute("DELETE FROM windows WHERE id=?", &.{obj(self.window)});
        try self.db.exec("DELETE FROM closed_windows WHERE sequence NOT IN (SELECT sequence FROM closed_windows ORDER BY sequence DESC LIMIT 20)");
        try self.db.exec("COMMIT");
        return true;
    }
    pub fn restoreWindow(db: Database) !?o.Id {
        const row = try db.query("SELECT sequence FROM closed_windows ORDER BY closed_at DESC,sequence DESC LIMIT 1", &.{});
        defer row.deinit();
        if (!try row.next()) return null;
        const sequence = row.integer(0);
        const id = o.retain(uuid());
        errdefer o.release(id);
        try db.exec("BEGIN IMMEDIATE");
        errdefer db.exec("ROLLBACK") catch {};
        try db.execute("INSERT INTO windows(id,position,selected_tab_id,frame,popup) SELECT ?,(SELECT COALESCE(MAX(position),-1)+1 FROM windows),selected_tab_id,frame,popup FROM closed_windows WHERE sequence=?", &.{ obj(id), .{ .integer = sequence } });
        try db.execute("INSERT INTO tabs(id,window_id,position,kind,url,title) SELECT id,?,position,kind,url,title FROM closed_window_tabs WHERE window_sequence=? ORDER BY position", &.{ obj(id), .{ .integer = sequence } });
        try db.execute("INSERT INTO tab_sources(tab_id,source_tab_id) SELECT id,source_tab_id FROM closed_window_tabs WHERE window_sequence=? AND source_tab_id IS NOT NULL", &.{.{ .integer = sequence }});
        try db.execute("INSERT INTO tab_focus(tab_id,window_id,sequence,last_active_at) SELECT selected_tab_id,?,(SELECT COALESCE(MAX(sequence),0)+1 FROM tab_focus),? FROM closed_windows WHERE sequence=? AND selected_tab_id IS NOT NULL", &.{ obj(id), .{ .real = now() }, .{ .integer = sequence } });
        try db.execute("DELETE FROM closed_windows WHERE sequence=?", &.{.{ .integer = sequence }});
        try db.exec("COMMIT");
        return id;
    }
    pub fn move(self: *Store, id: o.Id, destination: *Store) !void {
        try self.moveTo(id, destination, try destination.count(), true);
    }
    /// Insert a live tab at an ordinal boundary in another window, atomically.
    /// Dragging the last tab closes its old window instead of creating a replacement.
    pub fn moveTo(self: *Store, id: o.Id, destination: *Store, slot: usize, replace_empty: bool) !void {
        if (self.db.handle != destination.db.handle) return error.IncompatibleWindow;
        if (std.mem.eql(u8, o.text(self.window), o.text(destination.window))) return;
        if (try self.db.scalar("SELECT count(*) FROM tabs WHERE id=? AND window_id=?", &.{ obj(id), obj(self.window) }) == 0) return error.TabNotFound;
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try destination.ensurePageCapacity(1);
        const count_ = try destination.count();
        const position = if (slot < count_)
            try self.db.scalar("SELECT position FROM tabs WHERE window_id=? ORDER BY position LIMIT 1 OFFSET ?", &.{ obj(destination.window), .{ .integer = @intCast(slot) } })
        else
            try self.db.scalar("SELECT COALESCE(MAX(position),-1)+1 FROM tabs WHERE window_id=?", &.{obj(destination.window)});
        try self.detachSource(id);
        try self.db.execute("UPDATE tabs SET position=position+1 WHERE window_id=? AND position>=?", &.{ obj(destination.window), .{ .integer = position } });
        try self.db.execute("UPDATE tabs SET window_id=?,position=? WHERE id=? AND window_id=?", &.{ obj(destination.window), .{ .integer = position }, obj(id), obj(self.window) });
        try self.selectAfterRemoval(id, null);
        try destination.selectRow(id);
        try self.db.exec("COMMIT");
        if (replace_empty and try self.count() == 0) {
            _ = try self.add(.web, null, true);
        }
    }
    pub fn reorder(self: Store, id: o.Id, target: o.Id) !void {
        if (std.mem.eql(u8, o.text(id), o.text(target))) return;
        if (try self.db.scalar("SELECT count(*) FROM tabs WHERE window_id=? AND id IN (?,?)", &.{ obj(self.window), obj(id), obj(target) }) != 2) return;
        const from = try self.db.scalar("SELECT position FROM tabs WHERE id=? AND window_id=?", &.{ obj(id), obj(self.window) });
        const to = try self.db.scalar("SELECT position FROM tabs WHERE id=? AND window_id=?", &.{ obj(target), obj(self.window) });
        if (from == to) return;
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try self.detachSource(id);
        if (from < to) try self.db.execute("UPDATE tabs SET position=position-1 WHERE window_id=? AND position>? AND position<=?", &.{ obj(self.window), .{ .integer = from }, .{ .integer = to } }) else try self.db.execute("UPDATE tabs SET position=position+1 WHERE window_id=? AND position>=? AND position<?", &.{ obj(self.window), .{ .integer = to }, .{ .integer = from } });
        try self.db.execute("UPDATE tabs SET position=? WHERE id=? AND window_id=?", &.{ .{ .integer = to }, obj(id), obj(self.window) });
        try self.db.exec("COMMIT");
    }
    /// Drop slots are boundaries in the original list, including after its last tab.
    /// Resolve by ordinal rather than persisted position: closing tabs leaves gaps.
    pub fn dropTab(self: Store, id: o.Id, slot: usize) !void {
        const rows_ = try self.rows();
        defer rows_.deinit();
        var ids: std.ArrayList(o.Id) = .empty;
        defer ids.deinit(std.heap.c_allocator);
        var from: ?usize = null;
        while (try rows_.next()) {
            const item = o.string(rows_.text(0));
            if (std.mem.eql(u8, o.text(item), o.text(id))) from = ids.items.len;
            try ids.append(std.heap.c_allocator, item);
        }
        const source = from orelse return error.TabNotFound;
        const boundary = @min(slot, ids.items.len);
        const destination = boundary - @intFromBool(source < boundary);
        try self.reorder(id, ids.items[destination]);
    }
    /// Commit a multi-file drop as one change, preserving pasteboard order.
    pub fn dropFiles(self: *Store, urls: o.Id, slot: usize) !void {
        const count_ = o.send(urls, "count", usize, .{});
        if (count_ == 0) return;
        try self.db.exec("BEGIN IMMEDIATE");
        errdefer self.db.exec("ROLLBACK") catch {};
        try self.ensurePageCapacity(count_);
        const boundary = @min(slot, try self.count());
        const position = if (boundary < try self.count())
            try self.db.scalar("SELECT position FROM tabs WHERE window_id=? ORDER BY position LIMIT 1 OFFSET ?", &.{ obj(self.window), .{ .integer = @intCast(boundary) } })
        else
            try self.db.scalar("SELECT COALESCE(MAX(position),-1)+1 FROM tabs WHERE window_id=?", &.{obj(self.window)});
        try self.db.execute("UPDATE tabs SET position=position+? WHERE window_id=? AND position>=?", &.{ .{ .integer = @intCast(count_) }, obj(self.window), .{ .integer = position } });
        var first: o.Id = null;
        for (0..count_) |i| {
            const url_ = o.send(urls, "objectAtIndex:", o.Id, .{i});
            if (!o.send(url_, "isFileURL", bool, .{})) return error.InvalidFileURL;
            const id = uuid();
            if (first == null) first = id;
            try self.db.execute("INSERT INTO tabs(id,window_id,position,kind,url,title) VALUES (?,?,?,'web',?,?)", &.{ obj(id), obj(self.window), .{ .integer = position + @as(i64, @intCast(i)) }, t(a.absolute(url_)), obj(o.send(url_, "lastPathComponent", o.Id, .{})) });
        }
        try self.selectRow(first);
        try self.db.exec("COMMIT");
        self.palette = false;
    }
    fn detachSource(self: Store, id: o.Id) !void {
        try self.db.execute("DELETE FROM tab_sources WHERE tab_id=? OR source_tab_id=?", &.{ obj(id), obj(id) });
    }
    pub fn present(self: *Store) void {
        self.palette = true;
    }
    pub fn navigate(self: *Store, url: o.Id) !o.Id {
        const selected_id = try self.selected();
        const kind = try self.db.string("SELECT kind FROM tabs WHERE id=?", &.{obj(selected_id)});
        const new = !std.mem.eql(u8, o.text(kind), "web");
        self.palette = false;
        if (new) return self.add(.web, url, true);
        try self.db.execute("UPDATE tabs SET url=? WHERE id=?", &.{ t(a.absolute(url)), obj(selected_id) });
        return selected_id;
    }
    /// The most bookmarks, tabs, history and commands one search returns.
    pub const search_matches = 14;
    pub fn search(self: Store, query: []const u8) !sql.Query {
        return self.searchWithTabMode(query, false);
    }
    pub fn searchWithTabMode(self: Store, query: []const u8, vertical: bool) !sql.Query {
        return self.db.query(@embedFile("search.sql"), &.{ obj(self.window), t(query), obj(try self.selected()), .{ .integer = @intFromBool(vertical) }, .{ .integer = search_matches } });
    }
    pub fn attached(self: Store, at: f64) !sql.Query {
        return self.db.query("SELECT tabs.id,CASE WHEN tabs.id=windows.selected_tab_id THEN NULL ELSE tab_focus.last_active_at+60 END FROM tabs JOIN windows ON tabs.window_id=windows.id LEFT JOIN tab_focus ON tab_focus.tab_id=tabs.id WHERE tabs.window_id=? AND tabs.kind IN ('web','settings','history','extensions','bookmarks') AND (tabs.id=windows.selected_tab_id OR tab_focus.last_active_at+60>?) ORDER BY (tabs.id=windows.selected_tab_id) DESC,tab_focus.sequence DESC LIMIT 10", &.{ obj(self.window), .{ .real = at } });
    }
};
pub fn record(db: Database, url: o.Id, title: []const u8, at: f64, aliases: []const o.Id) !?i64 {
    return recordVisit(db, url, title, at, aliases, null, null);
}
/// A pending origin is captured at the opening action, never inferred by URL.
pub fn setVisitSource(db: Database, tab: o.Id, source: ?i64) !void {
    try db.execute("INSERT INTO pending_visit_sources(tab_id,source_visit_id) VALUES (?,(SELECT id FROM visits WHERE id=?)) ON CONFLICT(tab_id) DO UPDATE SET source_visit_id=excluded.source_visit_id", &.{ obj(tab), if (source) |id| .{ .integer = id } else .null });
}
pub fn ensureVisitSource(db: Database, tab: o.Id, source: ?i64) !void {
    try db.execute("INSERT OR IGNORE INTO pending_visit_sources(tab_id,source_visit_id) VALUES (?,(SELECT id FROM visits WHERE id=?))", &.{ obj(tab), if (source) |id| .{ .integer = id } else .null });
}
pub fn takeVisitSource(db: Database, tab: o.Id, fallback: ?i64) !?i64 {
    const row = try db.query("SELECT source_visit_id FROM pending_visit_sources WHERE tab_id=?", &.{obj(tab)});
    defer row.deinit();
    if (!try row.next()) return fallback;
    const source: ?i64 = if (row.isNull(0)) null else row.integer(0);
    try db.execute("DELETE FROM pending_visit_sources WHERE tab_id=?", &.{obj(tab)});
    return source;
}
pub fn recordVisit(db: Database, url: o.Id, title: []const u8, at: f64, aliases: []const o.Id, tab: o.Id, source: ?i64) !?i64 {
    const scheme = o.text(o.send(url, "scheme", o.Id, .{}));
    if (!std.mem.eql(u8, scheme, "http") and !std.mem.eql(u8, scheme, "https") and !std.mem.eql(u8, scheme, "file")) return null;
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    const u = a.absolute(url);
    try db.execute("INSERT INTO visits(url,title,visited_at,tab_id,source_visit_id) VALUES (?,?,?,?,(SELECT id FROM visits WHERE id=?))", &.{ t(u), t(if (title.len == 0) u else title), .{ .real = at }, obj(tab), if (source) |id| .{ .integer = id } else .null });
    const id = db.lastID();
    for (aliases) |alias| {
        const s = o.text(o.send(alias, "scheme", o.Id, .{}));
        if (!std.mem.eql(u8, s, "http") and !std.mem.eql(u8, s, "https") and !std.mem.eql(u8, s, "file")) continue;
        if (!std.mem.eql(u8, u, a.absolute(alias))) try db.execute("INSERT OR IGNORE INTO visit_links(visit_id,url) VALUES (?,?)", &.{ .{ .integer = id }, t(a.absolute(alias)) });
    }
    try db.exec("COMMIT");
    return id;
}
/// A deleted history entry must not be resurrected by a late focus/blur callback.
pub fn recordVisitEvent(db: Database, session: []const u8, visit: i64, timestamp: f64, monotonic_at: f64, kind: enum { focus, blur }, reason: ?[]const u8) !void {
    try db.execute("INSERT INTO visit_events(session_id,visit_id,timestamp,monotonic_at,type,reason) SELECT ?,id,?,?,?,? FROM visits WHERE id=?", &.{ t(session), .{ .real = timestamp }, .{ .real = monotonic_at }, t(@tagName(kind)), if (reason) |r| t(r) else .null, .{ .integer = visit } });
}

pub fn history(db: Database, query: []const u8, limit: i64, offset: i64) !sql.Query {
    return db.query("SELECT id,url,title,visited_at FROM visits WHERE broder_matches(?,title,url) ORDER BY visited_at DESC,id DESC LIMIT ? OFFSET ?", &.{ t(query), .{ .integer = @max(1, limit) }, .{ .integer = @max(0, offset) } });
}
pub fn clampZoom(value: f64) f64 {
    return if (std.math.isFinite(value)) @round(@min(3, @max(0.5, value)) * 100) / 100 else 1;
}
pub fn zoom(db: Database, url: o.Id) !f64 {
    const site = a.origin(url);
    const q = try db.query("SELECT level FROM site_zoom WHERE origin=?", &.{obj(site)});
    defer q.deinit();
    const value = if (try q.next()) q.real(0) else std.fmt.parseFloat(f64, o.text(try db.setting("zoom.default"))) catch 1;
    // Typed settings patches preserve numeric precision; only zoom shortcuts
    // round to whole percentages through clampZoom/setZoom.
    return if (std.math.isFinite(value)) @min(3, @max(0.5, value)) else 1;
}
pub fn setZoom(db: Database, url: o.Id, value: f64) !void {
    const site = a.origin(url) orelse return;
    try db.execute("INSERT INTO site_zoom(origin,level) VALUES (?,?) ON CONFLICT(origin) DO UPDATE SET level=excluded.level", &.{ obj(site), .{ .real = clampZoom(value) } });
}

test "new tabs exist before navigation; native reuse; MRU close; reorder and reopen" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var s = try Store.init(db, null);
    defer s.deinit();
    const original = try s.add(.web, a.url("https://example.test/original"), true);
    const second = try s.add(.web, null, true);
    s.present();
    try std.testing.expectEqual(@as(usize, 2), try s.count());
    s.palette = false;
    try std.testing.expectEqual(@as(usize, 2), try s.count());
    s.present();
    try std.testing.expectEqualStrings(o.text(second), o.text(try s.navigate(a.url("https://example.test/new"))));
    try std.testing.expectEqual(@as(usize, 2), try s.count());
    try std.testing.expectEqualStrings(o.text(second), o.text(try s.selected()));
    _ = try s.navigate(a.url("https://example.test/edited"));
    try std.testing.expectEqual(@as(usize, 2), try s.count());
    const settings = try s.native(.settings);
    _ = try s.native(.settings);
    try std.testing.expectEqual(@as(usize, 3), try s.count());
    try s.select(original);
    try s.reorder(original, settings);
    try s.close(original);
    try std.testing.expectEqualStrings(o.text(settings), o.text(try s.selected()));
    _ = try s.reopen();
    try std.testing.expectEqualStrings("https://example.test/original", o.text(try db.string("SELECT url FROM tabs WHERE id=?", &.{obj(try s.selected())})));
}

test "popup stores reject additional pages without consuming or moving tabs" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var popup = try Store.init(db, null);
    defer popup.deinit();
    try db.execute("UPDATE windows SET popup=1 WHERE id=?", &.{obj(popup.window)});
    const urls = [_]o.Id{ omnibox.resolve("/tmp/first.html"), omnibox.resolve("/tmp/second.html") };
    const files = o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &urls, urls.len });
    try std.testing.expectError(error.PopupWindowFull, popup.dropFiles(files, 0));
    try std.testing.expectEqual(@as(usize, 0), try popup.count());
    const page = try popup.add(.web, a.url("about:blank#popup"), true);
    var regular = try Store.init(db, null);
    defer regular.deinit();
    const source = try regular.add(.web, a.url("about:blank#source"), true);
    const sibling = try regular.addFrom(source, a.url("about:blank#sibling"), false);
    const closed = try regular.add(.web, a.url("about:blank#closed"), false);
    try regular.close(closed);

    try std.testing.expectError(error.PopupWindowFull, popup.add(.web, null, true));
    try std.testing.expectError(error.PopupWindowFull, popup.addFrom(page, a.url("about:blank#link"), false));
    try std.testing.expectError(error.PopupWindowFull, popup.native(.settings));
    try std.testing.expectError(error.PopupWindowFull, popup.reopen());
    try std.testing.expectError(error.PopupWindowFull, regular.moveTo(sibling, &popup, 0, false));
    try std.testing.expectError(error.PopupWindowFull, popup.dropFiles(files, 0));

    try expectTabOrder(popup, &.{page});
    try expectTabOrder(regular, &.{ source, sibling });
    try std.testing.expectEqualStrings(o.text(page), o.text(try popup.selected()));
    try std.testing.expectEqualStrings(o.text(source), o.text(try regular.selected()));
    try std.testing.expectEqualStrings(o.text(source), o.text(try db.string("SELECT source_tab_id FROM tab_sources WHERE tab_id=?", &.{obj(sibling)})));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM closed_tabs", &.{}));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT popup FROM windows WHERE id=?", &.{obj(popup.window)}));
    // Rejecting additions must not prevent navigation within the popup's page.
    try std.testing.expectEqualStrings(o.text(page), o.text(try popup.navigate(a.url("about:blank#navigated"))));
    _ = try regular.reopen();
    try std.testing.expectEqual(@as(usize, 3), try regular.count());
}

test "closed window restores its tabs, selection, frame, and source links" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var original = try Store.init(db, null);
    defer original.deinit();
    const first = try original.add(.web, a.url("https://example.test/first"), true);
    const second = try original.addFrom(first, a.url("https://example.test/second"), true);
    try db.execute("UPDATE windows SET frame=? WHERE id=?", &.{ t("{{100, 200}, {1180, 800}}"), obj(original.window) });
    try std.testing.expect(try original.snapshotWindow());
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM windows", &.{}));
    try std.testing.expectEqual(Store.ClosedKind.window, (try Store.latestClosed(db)).?);
    const restored_id = (try Store.restoreWindow(db)).?;
    defer o.release(restored_id);
    var restored = try Store.init(db, restored_id);
    defer restored.deinit();
    try std.testing.expectEqual(@as(usize, 2), try restored.count());
    try std.testing.expectEqualStrings(o.text(second), o.text(try restored.selected()));
    try std.testing.expectEqualStrings("{{100, 200}, {1180, 800}}", o.text(try db.string("SELECT frame FROM windows WHERE id=?", &.{obj(restored_id)})));
    try std.testing.expectEqualStrings(o.text(first), o.text(try db.string("SELECT source_tab_id FROM tab_sources WHERE tab_id=?", &.{obj(second)})));
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM closed_windows", &.{}));
    try restored.close(second);
    try std.testing.expectEqual(Store.ClosedKind.tab, (try Store.latestClosed(db)).?);
}
fn expectTabOrder(s: Store, expected: []const o.Id) !void {
    const rows = try s.rows();
    defer rows.deinit();
    for (expected) |id| {
        try std.testing.expect(try rows.next());
        try std.testing.expectEqualStrings(o.text(id), rows.text(0));
    }
    try std.testing.expect(!try rows.next());
    try std.testing.expectEqual(try s.count(), @as(usize, @intCast(try s.db.scalar("SELECT count(DISTINCT position) FROM tabs WHERE window_id=?", &.{obj(s.window)}))));
}

test "link tabs follow their source in opening order across selection changes and closes" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var s = try Store.init(db, null);
    defer s.deinit();
    const before = try s.add(.web, null, false);
    const source = try s.add(.web, null, true);
    const after = try s.add(.web, null, false);
    const first = try s.addFrom(source, a.url("https://example.test/first"), false);
    const second = try s.addFrom(source, a.url("https://example.test/second"), false);
    try expectTabOrder(s, &.{ before, source, first, second, after });
    try std.testing.expectEqualStrings(o.text(source), o.text(try s.selected()));
    try s.select(after);
    const third = try s.addFrom(source, null, true);
    try expectTabOrder(s, &.{ before, source, first, second, third, after });
    try std.testing.expectEqualStrings(o.text(third), o.text(try s.selected()));
    const nested = try s.addFrom(third, null, false);
    const fourth = try s.addFrom(source, null, false);
    try expectTabOrder(s, &.{ before, source, first, second, third, nested, fourth, after });
    try s.close(fourth);
    try s.close(second);
    const fifth = try s.addFrom(source, null, false);
    try expectTabOrder(s, &.{ before, source, first, third, nested, fifth, after });
    try s.close(source);
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM tab_sources WHERE source_tab_id=?", &.{obj(source)}));
    try expectTabOrder(s, &.{ before, first, third, nested, fifth, after });
    const sixth = try s.addFrom(third, null, false);
    try expectTabOrder(s, &.{ before, first, third, nested, sixth, fifth, after });
    try std.testing.expectError(error.TabNotFound, s.addFrom(source, null, false));
    try std.testing.expectError(error.TabNotFound, s.addFrom(null, null, false));
    try expectTabOrder(s, &.{ before, first, third, nested, sixth, fifth, after });
}

test "closing a link tab selects the next sibling, then the previous sibling or source" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var s = try Store.init(db, null);
    defer s.deinit();
    const source = try s.add(.web, null, true);
    const unrelated = try s.add(.web, null, false);
    const first = try s.addFrom(source, null, false);
    const second = try s.addFrom(source, null, false);
    const third = try s.addFrom(source, null, false);
    const nested = try s.addFrom(third, null, false);
    const fourth = try s.addFrom(source, null, false);
    try expectTabOrder(s, &.{ source, first, second, third, nested, fourth, unrelated });

    try s.select(unrelated);
    try s.select(third);
    try s.close(third);
    try std.testing.expectEqualStrings(o.text(fourth), o.text(try s.selected()));

    try s.select(first);
    try s.close(first);
    try std.testing.expectEqualStrings(o.text(second), o.text(try s.selected()));

    try s.close(unrelated);
    try std.testing.expectEqualStrings(o.text(second), o.text(try s.selected()));

    try s.select(fourth);
    try s.close(fourth);
    try std.testing.expectEqualStrings(o.text(second), o.text(try s.selected()));

    try s.close(second);
    try std.testing.expectEqualStrings(o.text(source), o.text(try s.selected()));
    try expectTabOrder(s, &.{ source, nested });
}

test "manually moved tabs detach from source groups and cannot cross window insertion boundaries" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var s = try Store.init(db, null);
    defer s.deinit();
    var other = try Store.init(db, null);
    defer other.deinit();
    const source = try s.add(.web, null, true);
    const after = try s.add(.web, null, false);
    const first = try s.addFrom(source, null, false);
    const second = try s.addFrom(source, null, false);
    try s.reorder(second, after);
    const third = try s.addFrom(source, null, false);
    try expectTabOrder(s, &.{ source, first, third, after, second });
    const nested = try s.addFrom(first, null, false);
    try s.move(first, &other);
    const fourth = try s.addFrom(source, null, false);
    try expectTabOrder(s, &.{ source, nested, third, fourth, after, second });
    try expectTabOrder(other, &.{first});
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM tab_sources WHERE tab_id=? OR source_tab_id=?", &.{ obj(first), obj(first) }));
    try std.testing.expectError(error.TabNotFound, s.addFrom(first, null, false));
    const moved_child = try other.addFrom(first, null, false);
    try expectTabOrder(other, &.{ first, moved_child });
    try s.reorder(source, second);
    const new_child = try s.addFrom(source, null, false);
    try expectTabOrder(s, &.{ nested, third, fourth, after, second, source, new_child });
}

test "cross-window move preserves identity and focus; SQL search spans windows" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var first = try Store.init(db, null);
    defer first.deinit();
    var second = try Store.init(db, null);
    defer second.deinit();
    const tab = try first.add(.web, null, true);
    try db.execute("UPDATE tabs SET title=? WHERE id=?", &.{ t("Café: Type-safe HTML"), obj(tab) });
    const results = try second.search("SAFE cafe typ");
    defer results.deinit();
    try std.testing.expect(try results.next());
    try std.testing.expectEqualStrings(o.text(first.window), results.text(7));
    try first.move(tab, &second);
    try std.testing.expectEqualStrings(o.text(tab), o.text(try second.selected()));
    try std.testing.expectEqual(@as(usize, 1), try first.count());
    try std.testing.expectEqual(@as(usize, 1), try second.count());
}
test "dragging between windows inserts at a boundary and leaves an empty source" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var source = try Store.init(db, null);
    defer source.deinit();
    var destination = try Store.init(db, null);
    defer destination.deinit();
    const moved = try source.add(.web, null, true);
    const first = try destination.add(.web, null, true);
    const removed = try destination.add(.web, null, false);
    const last = try destination.add(.web, null, false);
    try destination.close(removed); // Preserve a gap in persisted positions.
    try source.moveTo(moved, &destination, 1, false);
    try expectTabOrder(source, &.{});
    try expectTabOrder(destination, &.{ first, moved, last });
    try std.testing.expect(try source.selected() == null);
    try std.testing.expectEqualStrings(o.text(moved), o.text(try destination.selected()));
    const foreign_db = try Database.openEphemeral();
    defer foreign_db.deinit();
    var foreign = try Store.init(foreign_db, null);
    defer foreign.deinit();
    try std.testing.expectError(error.IncompatibleWindow, destination.moveTo(moved, &foreign, 0, false));
    try expectTabOrder(destination, &.{ first, moved, last });
    try expectTabOrder(foreign, &.{});
}

test "attachment projection pins selected and expires idle pages with ten-view limit" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var s = try Store.init(db, null);
    defer s.deinit();
    for (0..15) |_| {
        _ = try s.add(.web, null, true);
    }
    const recent = try s.attached(now());
    defer recent.deinit();
    var count: usize = 0;
    while (try recent.next()) {
        if (count == 0) try std.testing.expect(recent.isNull(1)) else try std.testing.expect(recent.real(1) > now());
        count += 1;
    }
    try std.testing.expectEqual(@as(usize, 10), count);
    const expired = try s.attached(now() + 61);
    defer expired.deinit();
    try std.testing.expect(try expired.next());
    try std.testing.expectEqualStrings(o.text(try s.selected()), expired.text(0));
    try std.testing.expect(!try expired.next());
    try s.db.execute("UPDATE tab_focus SET last_active_at=100 WHERE tab_id != ?", &.{obj(try s.selected())});
    const before = try s.attached(159.99);
    defer before.deinit();
    var retained: usize = 0;
    while (try before.next()) {
        if (retained > 0) try std.testing.expectEqual(@as(f64, 160), before.real(1));
        retained += 1;
    }
    try std.testing.expectEqual(@as(usize, 10), retained);
    const boundary = try s.attached(160);
    defer boundary.deinit();
    try std.testing.expect(try boundary.next());
    try std.testing.expect(boundary.isNull(1));
    try std.testing.expect(!try boundary.next());
}
test "history ordering literal search aliases deletion and zoom persistence" {
    const p = o.pool();
    defer o.release(p);
    const db = try Database.open(":memory:");
    defer db.deinit();
    const url = a.url("https://Example.COM/final");
    const visit = (try record(db, url, "100% Swift's Browser", 100, &.{a.url("https://example.com/redirect")})).?;
    _ = try record(db, a.url("https://other.test"), "Other", 200, &.{});
    try std.testing.expect(try record(db, a.url("about:blank"), "Blank", 300, &.{}) == null);
    const rows = try history(db, "SWIFT'S", 100, 0);
    defer rows.deinit();
    try std.testing.expect(try rows.next());
    try std.testing.expectEqual(visit, rows.integer(0));
    try std.testing.expect(!try rows.next());
    const page = try history(db, "", 1, 1);
    defer page.deinit();
    try std.testing.expect(try page.next());
    try std.testing.expectEqual(visit, page.integer(0));
    try db.execute("DELETE FROM visits WHERE id=?", &.{.{ .integer = visit }});
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM visit_links", &.{}));
    try db.setSetting("zoom.default", "1.25");
    try setZoom(db, url, 1.5);
    try std.testing.expectEqual(@as(f64, 1.5), try zoom(db, a.url("https://example.com/b")));
    try std.testing.expectEqual(@as(f64, 1.25), try zoom(db, a.url("http://example.com")));
    try setZoom(db, url, 8);
    try std.testing.expectEqual(@as(f64, 3), try zoom(db, url));
    try std.testing.expectEqual(@as(f64, 1), clampZoom(std.math.nan(f64)));
    // Settings JSON values must round-trip without the shortcut's rounding.
    try db.setSetting("zoom.default", "1.125");
    try db.execute("UPDATE site_zoom SET level=1.375 WHERE origin='https://example.com'", &.{});
    try std.testing.expectEqual(@as(f64, 1.125), try zoom(db, null));
    try std.testing.expectEqual(@as(f64, 1.375), try zoom(db, url));
    try db.setSetting("zoom.default", "NaN");
    try std.testing.expectEqual(@as(f64, 1), try zoom(db, null));
    try db.setSetting("zoom.default", "9");
    try std.testing.expectEqual(@as(f64, 3), try zoom(db, null));
}

test "Zig SQLite matching sees writes immediately and preserves literal Unicode substrings" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    try db.exec("INSERT INTO visits(id,url,title,visited_at) VALUES (1,'https://one.test','Café Type—safe 100% Swift''s',1), (2,'https://two.test','ＴＹＰＥ fullwidth',2), (3,'https://three.test','other',3)");
    const Case = struct { query: []const u8, count: usize };
    for ([_]Case{
        .{ .query = "SAFE cafe typ", .count = 1 }, .{ .query = "100%", .count = 1 },
        .{ .query = "%", .count = 1 },             .{ .query = "Swift's", .count = 1 },
        .{ .query = "yp", .count = 2 },            .{ .query = "type", .count = 2 },
        .{ .query = "ＴＹＰＥ", .count = 2 },
        .{ .query = "\" OR 1=1 --", .count = 0 },  .{ .query = "cafe other", .count = 0 },
        .{ .query = "", .count = 3 },
    }) |case| {
        const rows = try history(db, case.query, 100, 0);
        defer rows.deinit();
        var count: usize = 0;
        while (try rows.next()) count += 1;
        try std.testing.expectEqual(case.count, count);
    }
    try db.exec("UPDATE visits SET title='Replacement' WHERE id=1; DELETE FROM visits WHERE id=3");
    const old = try history(db, "cafe", 100, 0);
    defer old.deinit();
    try std.testing.expect(!try old.next());
    const replacement = try history(db, "replacement", 100, 0);
    defer replacement.deinit();
    try std.testing.expect(try replacement.next());
    try std.testing.expectEqual(@as(i64, 1), replacement.integer(0));
    const id = try store.add(.web, a.url("https://tab.test"), true);
    try db.execute("UPDATE tabs SET title='Unique needle' WHERE id=?", &.{obj(id)});
    // The selected tab never matches itself.
    _ = try store.add(.web, null, true);
    const found = try store.search("unique needle");
    defer found.deinit();
    try std.testing.expect(try found.next());
    try std.testing.expectEqualStrings(o.text(id), found.text(6));
    try store.close(id);
    const removed = try store.search("unique needle");
    defer removed.deinit();
    try std.testing.expect(!try removed.next());
    try db.exec("UPDATE commands SET title='ChangedCommand' WHERE id='quit'");
    const command = try store.search("changedcommand");
    defer command.deinit();
    try std.testing.expect(try command.next());
    try std.testing.expectEqualStrings("quit", command.text(4));
}

test "palette lists typed commands first, hides the current tab and demotes the tab just left" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    const left = try store.add(.web, a.url("https://left.test"), true);
    const other = try store.add(.web, a.url("https://other.test"), false);
    const current = try store.add(.web, a.url("https://current.test"), true);
    try db.exec("UPDATE tabs SET title='Needle tab' WHERE url IS NOT NULL; UPDATE commands SET title='Needle command' WHERE id='quit'");
    const typed = try store.search("needle");
    defer typed.deinit();
    try std.testing.expect(try typed.next());
    try std.testing.expectEqualStrings("quit", typed.text(4));
    try std.testing.expect(try typed.next());
    try std.testing.expectEqualStrings(o.text(other), typed.text(6));
    try std.testing.expect(try typed.next());
    try std.testing.expectEqualStrings(o.text(left), typed.text(6));
    try std.testing.expect(!try typed.next());
    const empty = try store.search("");
    defer empty.deinit();
    var saw_left = false;
    var last_action: [64]u8 = undefined;
    var last_len: usize = 0;
    while (try empty.next()) {
        try std.testing.expect(!std.mem.eql(u8, empty.text(6), o.text(current)));
        if (std.mem.eql(u8, empty.text(6), o.text(left))) saw_left = true;
        last_len = empty.text(4).len;
        @memcpy(last_action[0..last_len], empty.text(4));
    }
    try std.testing.expect(saw_left);
    // With nothing typed, commands stay below tabs.
    try std.testing.expect(!std.mem.eql(u8, last_action[0..last_len], "tab"));
}

test "palette favours typed bookmarks named by group and drops their duplicate rows" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    try db.exec(
        \\INSERT INTO bookmarks(id,type,title,created_at) VALUES(1,'group','Work',0);
        \\INSERT INTO bookmarks(id,type,parent_id,title,url,created_at) VALUES(2,'link',1,'Tracker','https://tracker.test/',1),(3,'link',NULL,'','https://plain.test/needle',2),(4,'link',NULL,'Needle open','https://open.test/',3);
        \\INSERT INTO visits(id,url,title,visited_at) VALUES(1,'https://plain.test/needle','Needle visit',10),(2,'https://history.test/','Needle history',5);
    );
    _ = try store.add(.web, a.url("https://open.test/"), true);
    _ = try store.add(.web, a.url("https://current.test/"), true);
    try db.exec("UPDATE tabs SET title='Needle tab' WHERE url='https://open.test/'");
    const typed = try store.search("needle");
    defer typed.deinit();
    // An untitled link shows its address; the open tab replaces its bookmark,
    // and the bookmark replaces its history.
    try std.testing.expect(try typed.next());
    try std.testing.expectEqualStrings("bookmark-3", typed.text(0));
    try std.testing.expectEqualStrings("https://plain.test/needle", typed.text(1));
    try std.testing.expectEqualStrings("https://plain.test/needle", typed.text(5));
    try std.testing.expect(try typed.next());
    try std.testing.expectEqualStrings("tab", typed.text(4));
    try std.testing.expect(try typed.next());
    try std.testing.expectEqualStrings("history-2", typed.text(0));
    try std.testing.expect(!try typed.next());
    const group = try store.search("work");
    defer group.deinit();
    try std.testing.expect(try group.next());
    try std.testing.expectEqualStrings("Work > Tracker", group.text(1));
    try std.testing.expectEqualStrings("bookmark", group.text(4));
    try std.testing.expect(!try group.next());
    const empty = try store.search("");
    defer empty.deinit();
    while (try empty.next()) try std.testing.expect(!std.mem.eql(u8, empty.text(4), "bookmark"));
    // The bookmark command names what it will do to the selected page.
    try db.exec("UPDATE tabs SET url='https://tracker.test/' WHERE url='https://current.test/'");
    const command = try store.search("bookmark");
    defer command.deinit();
    var titles: [2][]const u8 = undefined;
    var count: usize = 0;
    while (try command.next()) if (std.mem.startsWith(u8, command.text(0), "command-")) {
        titles[count] = try std.testing.allocator.dupe(u8, command.text(1));
        count += 1;
    };
    defer for (titles[0..count]) |title| std.testing.allocator.free(title);
    try std.testing.expectEqual(@as(usize, 2), count);
    try std.testing.expectEqualStrings("Show Bookmarks", titles[0]);
    try std.testing.expectEqualStrings("Remove Bookmark", titles[1]);
}

test "palette history is latest per URL suppresses open tabs and is bounded in recency order" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    try db.exec("INSERT INTO visits(id,url,title,visited_at) VALUES(1,'https://duplicate.test','Needle stale',1),(2,'https://duplicate.test','Replacement',2),(3,'https://open.test','Needle open',3); WITH RECURSIVE n(i) AS (VALUES(4) UNION ALL SELECT i+1 FROM n WHERE i<30) INSERT INTO visits(id,url,title,visited_at) SELECT i,'https://history.test/'||i,'Needle '||i,i FROM n");
    _ = try store.add(.web, a.url("https://open.test"), true);
    const rows = try store.search("needle");
    defer rows.deinit();
    var count: i64 = 0;
    while (try rows.next()) {
        try std.testing.expectEqualStrings("history", rows.text(4));
        var expected: [64]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&expected, "https://history.test/{d}", .{30 - count}), rows.text(5));
        count += 1;
    }
    try std.testing.expectEqual(@as(i64, Store.search_matches), count);
    try db.exec("DELETE FROM visits WHERE id>=4");
    const remaining = try store.search("needle");
    defer remaining.deinit();
    try std.testing.expect(!try remaining.next());
    try db.exec("DELETE FROM visits WHERE id=2");
    const earlier = try store.search("needle stale");
    defer earlier.deinit();
    try std.testing.expect(try earlier.next());
    try std.testing.expectEqualStrings("https://duplicate.test", earlier.text(5));
}

test "history search includes old matches and orders by date independently of IDs" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    try db.exec("WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<600) INSERT INTO visits(id,url,title,visited_at) SELECT i,'https://history.test/'||i,CASE WHEN i<=20 OR i>=595 THEN 'Needle ' ELSE 'Unrelated ' END||i,i FROM n; UPDATE visits SET visited_at=1000 WHERE id=3");
    const rows = try store.search("needle");
    defer rows.deinit();
    const expected = [_]i64{ 3, 600, 599, 598, 597, 596, 595, 20, 19, 18, 17, 16, 15, 14 };
    for (expected) |id| {
        try std.testing.expect(try rows.next());
        var buffer: [64]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buffer, "https://history.test/{d}", .{id}), rows.text(5));
    }
    try std.testing.expect(!try rows.next());
    const older = try store.search("needle 17");
    defer older.deinit();
    try std.testing.expect(try older.next());
    try std.testing.expectEqualStrings("https://history.test/17", older.text(5));
    try std.testing.expect(!try older.next());
}

test "a complete recent result set skips the full history scan" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    try db.exec("WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<10000) INSERT INTO visits(id,url,title,visited_at) SELECT i,'https://history.test/'||i,'Needle '||i,i FROM n");
    const matcher = @import("search_sqlite.zig");
    const calls = matcher.test_calls;
    const rows = try store.search("needle");
    defer rows.deinit();
    var count: usize = 0;
    while (try rows.next()) count += 1;
    try std.testing.expectEqual(@as(usize, Store.search_matches), count);
    // 256 recent visits plus tabs/commands; never all 10,000 visits.
    try std.testing.expect(matcher.test_calls - calls < 300);
}

test "drop boundaries preserve selection and identities across gaps; file batches are atomic" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    const first = try store.add(.web, a.url("about:blank#first"), true);
    const removed = try store.add(.web, null, false);
    const middle = try store.addFrom(first, a.url("about:blank#middle"), false);
    const last = try store.add(.web, a.url("about:blank#last"), false);
    try store.close(removed);
    try store.dropTab(first, 3);
    var rows_ = try store.rows();
    try std.testing.expect(try rows_.next());
    try std.testing.expectEqualStrings(o.text(middle), rows_.text(0));
    try std.testing.expect(try rows_.next());
    try std.testing.expectEqualStrings(o.text(last), rows_.text(0));
    try std.testing.expect(try rows_.next());
    try std.testing.expectEqualStrings(o.text(first), rows_.text(0));
    rows_.deinit();
    try std.testing.expectEqualStrings(o.text(first), o.text(try store.selected()));
    try store.dropTab(first, 0);
    try store.dropTab(first, 1); // Same slot on either side is a no-op.
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM tab_sources", &.{}));
    const urls = [_]o.Id{ omnibox.resolve("/tmp/Café # 100%.html"), omnibox.resolve("/tmp/next.txt") };
    const files = o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &urls, @as(usize, 2) });
    try store.dropFiles(files, 1);
    rows_ = try store.rows();
    defer rows_.deinit();
    const expected = [_][]const u8{ "about:blank#first", a.absolute(urls[0]), a.absolute(urls[1]), "about:blank#middle", "about:blank#last" };
    for (expected, 0..) |url_, i| {
        try std.testing.expect(try rows_.next());
        try std.testing.expectEqualStrings(url_, rows_.text(2));
        if (i == 1) try std.testing.expectEqualStrings(rows_.text(0), o.text(try store.selected()));
    }
    try std.testing.expect(!try rows_.next());
    const bad = [_]o.Id{ urls[0], a.url("https://example.test/") };
    const invalid = o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &bad, @as(usize, 2) });
    try std.testing.expectError(error.InvalidFileURL, store.dropFiles(invalid, 0));
    try std.testing.expectEqual(@as(usize, 5), try store.count());
    try std.testing.expectError(error.TabNotFound, store.dropTab(o.string("foreign-tab"), 0));
}

test "visit provenance survives tab closure and history deletion clears only references" {
    const pool = o.pool();
    defer o.release(pool);
    const db = try Database.open(":memory:");
    defer db.deinit();
    var store = try Store.init(db, null);
    defer store.deinit();
    const source_tab = try store.add(.web, null, true);
    const first = (try recordVisit(db, a.url("https://source.test"), "Source", 1, &.{}, source_tab, null)).?;
    const child = try store.addFrom(source_tab, a.url("https://child.test"), false);
    try setVisitSource(db, child, first);
    // Navigating the opener before the child commits cannot change the origin.
    _ = try recordVisit(db, a.url("https://changed.test"), "Changed", 2, &.{}, source_tab, first);
    const origin = try takeVisitSource(db, child, null);
    const second = (try recordVisit(db, a.url("https://child.test"), "Child", 3, &.{}, child, origin)).?;
    try store.close(source_tab);
    try std.testing.expectEqual(first, try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = second }}));
    try std.testing.expectEqualStrings(o.text(source_tab), o.text(try db.string("SELECT tab_id FROM visits WHERE id=?", &.{.{ .integer = first }})));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM tab_history WHERE id=? AND opened_at IS NOT NULL AND closed_at IS NOT NULL", &.{obj(source_tab)}));
    try recordVisitEvent(db, "launch", second, 3, 3, .focus, null);
    try db.execute("DELETE FROM visits WHERE id=?", &.{.{ .integer = first }});
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM visits WHERE id=? AND source_visit_id IS NULL", &.{.{ .integer = second }}));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
    try db.execute("DELETE FROM visits WHERE id=?", &.{.{ .integer = second }});
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
}
