const std = @import("std");
const model = @import("store.zig");

/// Wall time is for the history UI; monotonic time is for idle and durations.
/// Monotonic timestamps may only be compared within the same launch/session.
pub const Clock = struct { wall: f64, monotonic: f64 };
pub const Reason = enum { tab_switch, window_switch, app_background, idle, navigation, close, quit, sleep, session_inactive };
pub const Target = struct {
    db: model.Database,
    visit: i64,
    window: usize,

    fn same(a: ?Target, b: ?Target) bool {
        if (a == null or b == null) return a == null and b == null;
        return a.?.db.handle == b.?.db.handle and a.?.visit == b.?.visit and a.?.window == b.?.window;
    }
};

/// One tracker across all windows and profiles. No intervals or recovery state.
pub const Tracker = struct {
    session: []const u8,
    timeout: f64 = 5 * 60,
    active: ?Target = null,
    last_input: ?Clock = null,

    pub fn update(self: *Tracker, candidate: ?Target, reason: Reason, at: Clock, input: bool) !void {
        // A late input/timer must first settle the gap at the original deadline.
        try self.expire(at);
        if (input) self.last_input = at;
        const recent = if (self.last_input) |last| at.monotonic < last.monotonic + self.timeout else false;
        try self.transition(if (recent) candidate else null, reason, at);
    }

    pub fn expire(self: *Tracker, at: Clock) !void {
        const last = self.last_input orelse return;
        if (at.monotonic < last.monotonic + self.timeout) return;
        try self.transition(null, .idle, .{ .wall = last.wall + self.timeout, .monotonic = last.monotonic + self.timeout });
    }

    pub fn pause(self: *Tracker, reason: Reason, at: Clock) !void {
        try self.expire(at);
        try self.transition(null, reason, at);
        self.last_input = null; // Wake alone is not evidence of activity.
    }

    pub fn transition(self: *Tracker, next: ?Target, reason: Reason, at: Clock) !void {
        if (Target.same(self.active, next)) return;
        if (self.active) |previous| {
            const actual_reason = if (next != null and next.?.window != previous.window and reason == .tab_switch) Reason.window_switch else reason;
            // Within one profile, the pair is atomic and retryable after a write failure.
            if (next) |target| if (target.db.handle == previous.db.handle) {
                try target.db.exec("BEGIN IMMEDIATE");
                errdefer target.db.exec("ROLLBACK") catch {};
                try model.recordVisitEvent(previous.db, self.session, previous.visit, at.wall, at.monotonic, .blur, @tagName(actual_reason));
                try model.recordVisitEvent(target.db, self.session, target.visit, at.wall, at.monotonic, .focus, null);
                try target.db.exec("COMMIT");
                self.active = next;
                return;
            };
            // Separate private profiles cannot share a transaction. Finish the old
            // profile before starting the next, and retain only committed state.
            try model.recordVisitEvent(previous.db, self.session, previous.visit, at.wall, at.monotonic, .blur, @tagName(actual_reason));
            self.active = null;
        }
        if (next) |target| {
            try model.recordVisitEvent(target.db, self.session, target.visit, at.wall, at.monotonic, .focus, null);
            self.active = next;
        }
    }
};

fn clock(seconds: f64) Clock {
    return .{ .wall = 1000 + seconds, .monotonic = seconds };
}
fn fixture(db: model.Database) !void {
    try db.exec("INSERT INTO visits(id,url,title,visited_at) VALUES(1,'https://one.test','One',0),(2,'https://two.test','Two',0)");
}
fn expectEvents(db: model.Database, expected: []const struct { i64, []const u8, ?[]const u8, f64 }) !void {
    const rows = try db.query("SELECT visit_id,type,reason,monotonic_at FROM visit_events ORDER BY id", &.{});
    defer rows.deinit();
    for (expected) |event| {
        try std.testing.expect(try rows.next());
        try std.testing.expectEqual(event[0], rows.integer(0));
        try std.testing.expectEqualStrings(event[1], rows.text(1));
        if (event[2]) |reason| try std.testing.expectEqualStrings(reason, rows.text(2)) else try std.testing.expect(rows.isNull(2));
        try std.testing.expectEqual(event[3], rows.real(3));
    }
    try std.testing.expect(!try rows.next());
}
test "visit activity switches tabs windows and applications without duplicate events" {
    const db = try model.Database.open(":memory:");
    defer db.deinit();
    try fixture(db);
    const a = Target{ .db = db, .visit = 1, .window = 10 };
    const b = Target{ .db = db, .visit = 2, .window = 10 };
    var tracker = Tracker{ .session = "launch-one" };
    try tracker.update(a, .tab_switch, clock(0), false); // Loading alone is not focus.
    try tracker.update(a, .tab_switch, clock(1), true);
    try tracker.update(a, .tab_switch, clock(2), false);
    try tracker.update(b, .tab_switch, clock(3), true);
    try tracker.update(null, .app_background, clock(4), false);
    try tracker.update(null, .window_switch, clock(5), false);
    try tracker.update(b, .window_switch, clock(6), true);
    try tracker.update(.{ .db = db, .visit = 2, .window = 20 }, .tab_switch, clock(7), true);
    try tracker.pause(.quit, clock(8));
    try expectEvents(db, &.{ .{ 1, "focus", null, 1 }, .{ 1, "blur", "tab_switch", 3 }, .{ 2, "focus", null, 3 }, .{ 2, "blur", "app_background", 4 }, .{ 2, "focus", null, 6 }, .{ 2, "blur", "window_switch", 7 }, .{ 2, "focus", null, 7 }, .{ 2, "blur", "quit", 8 } });
}
test "visit activity late input settles idle at the deadline and wake needs input" {
    const db = try model.Database.open(":memory:");
    defer db.deinit();
    try fixture(db);
    const a = Target{ .db = db, .visit = 1, .window = 10 };
    var tracker = Tracker{ .session = "idle" };
    try tracker.update(a, .tab_switch, clock(0), true);
    try tracker.update(a, .tab_switch, clock(299), false);
    // No timer delivery until input at 480. It must not bridge the idle gap.
    try tracker.update(a, .tab_switch, clock(480), true);
    try tracker.pause(.sleep, clock(490));
    try tracker.update(a, .window_switch, clock(900), false);
    try tracker.update(a, .window_switch, clock(901), true);
    try tracker.update(a, .window_switch, clock(1250), false);
    try tracker.update(null, .close, clock(1300), false);
    try expectEvents(db, &.{ .{ 1, "focus", null, 0 }, .{ 1, "blur", "idle", 300 }, .{ 1, "focus", null, 480 }, .{ 1, "blur", "sleep", 490 }, .{ 1, "focus", null, 901 }, .{ 1, "blur", "idle", 1201 } });
}
test "visit activity transactions retry and history deletion never resurrects visits" {
    const db = try model.Database.open(":memory:");
    defer db.deinit();
    try fixture(db);
    const a = Target{ .db = db, .visit = 1, .window = 10 };
    const b = Target{ .db = db, .visit = 2, .window = 10 };
    var tracker = Tracker{ .session = "retry" };
    try tracker.update(a, .tab_switch, clock(0), true);
    try db.exec("CREATE TEMP TRIGGER reject_focus BEFORE INSERT ON visit_events WHEN NEW.visit_id=2 BEGIN SELECT RAISE(ABORT,'test'); END");
    try std.testing.expectError(error.SQLite, tracker.update(b, .navigation, clock(1), true));
    try std.testing.expectEqual(@as(i64, 1), tracker.active.?.visit);
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
    try db.exec("DROP TRIGGER reject_focus");
    try tracker.update(b, .navigation, clock(2), false);
    try expectEvents(db, &.{ .{ 1, "focus", null, 0 }, .{ 1, "blur", "navigation", 2 }, .{ 2, "focus", null, 2 } });
    try db.exec("DELETE FROM visits; INSERT INTO visits(url,title,visited_at) VALUES('https://new.test','New',3)");
    try std.testing.expect((try db.scalar("SELECT id FROM visits", &.{})) > 2);
    try tracker.update(null, .close, clock(3), false);
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
}
test "visit activity private profiles and wall clock changes stay separate" {
    const db = try model.Database.open(":memory:");
    defer db.deinit();
    const private = try model.Database.openEphemeral();
    defer private.deinit();
    try fixture(db);
    try fixture(private);
    var tracker = Tracker{ .session = "same-launch" };
    try tracker.update(.{ .db = db, .visit = 1, .window = 1 }, .window_switch, clock(0), true);
    try tracker.update(.{ .db = private, .visit = 1, .window = 2 }, .window_switch, clock(1), true);
    try tracker.update(null, .close, .{ .wall = 10, .monotonic = 5 }, false);
    try expectEvents(db, &.{ .{ 1, "focus", null, 0 }, .{ 1, "blur", "window_switch", 1 } });
    try expectEvents(private, &.{ .{ 1, "focus", null, 1 }, .{ 1, "blur", "close", 5 } });
    // A new launch never pairs with the previous launch's unmatched focus.
    tracker = .{ .session = "next-launch" };
    try tracker.update(.{ .db = db, .visit = 1, .window = 1 }, .window_switch, clock(0), true);
    try std.testing.expectEqual(@as(i64, 2), try db.scalar("SELECT count(DISTINCT session_id) FROM visit_events", &.{}));
}
