const std = @import("std");
const o = @import("objc.zig");
const sql = @import("database.zig");
const downloads = @import("downloads.zig");
const favicons = @import("favicons.zig");

/// Shared private browsing resources outlive any one window. Related windows
/// retain this session; independent private windows create independent sessions.
/// Regular profile resources remain application-owned during this migration.
pub const Session = struct {
    db: sql.Database,
    users: usize = 1,
    website_data: o.Id,
    download_manager: downloads.Manager,
    download_host: o.Id = null,
    icons: favicons.Cache,

    pub fn create(delegate: o.Id, changed: *const fn () void, progress: *const fn () void, icons_changed: *const fn () void) !*Session {
        const alloc = std.heap.c_allocator;
        const db = try sql.Database.openEphemeral();
        errdefer db.deinit();
        const self = try alloc.create(Session);
        self.* = .{
            .db = db,
            .website_data = o.retain(o.send(o.cls("WKWebsiteDataStore"), "nonPersistentDataStore", o.Id, .{})),
            .download_manager = .{ .db = db, .delegate = delegate, .changed = changed, .progress_changed = progress },
            .icons = .{ .changed = icons_changed },
        };
        return self;
    }

    pub fn retain(self: *Session) *Session {
        self.users += 1;
        return self;
    }

    pub fn release(self: *Session) void {
        std.debug.assert(self.users > 0);
        self.users -= 1;
        if (self.users != 0) return;
        self.icons.deinit();
        self.download_manager.deinit();
        o.send(self.download_host, "stopLoading", void, .{});
        o.release(self.download_host);
        o.release(self.website_data);
        self.db.deinit();
        std.heap.c_allocator.destroy(self);
    }
};
