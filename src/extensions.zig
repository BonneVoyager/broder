//! Development-only entry point for the original WebExtensions compatibility
//! fixture. Production controllers/installations are deliberately not created.
const std = @import("std");
const o = @import("objc.zig");
extern "c" fn origami_extensions_smoke(directory: o.Id) o.Id;

/// Returns an owned NSDictionary with individual observations, failedChecks,
/// corePassed and passed (the latter includes exploratory compatibility probes).
/// Call only on the main thread with an original fixture directory NSURL.
pub fn smoke(directory: o.Id) o.Id {
    return origami_extensions_smoke(directory);
}

test "extensions original MV3 fixture core runtime and isolation" {
    const pool = o.pool();
    defer o.release(pool);
    _ = o.send(o.cls("NSApplication"), "sharedApplication", o.Id, .{});
    const manager = o.send(o.cls("NSFileManager"), "defaultManager", o.Id, .{});
    const path = o.send(o.send(manager, "currentDirectoryPath", o.Id, .{}), "stringByAppendingPathComponent:", o.Id, .{o.string("test/extensions/fixture")});
    const directory = o.send(o.cls("NSURL"), "fileURLWithPath:isDirectory:", o.Id, .{ path, true });
    const report = smoke(directory);
    defer o.release(report);
    const failures = o.send(report, "objectForKey:", o.Id, .{o.string("failedChecks")});
    if (o.send(failures, "count", usize, .{}) > 0)
        std.debug.print("Extension compatibility probes not passing: {s}\n", .{o.text(o.send(failures, "description", o.Id, .{}))});
    const core = o.send(report, "objectForKey:", o.Id, .{o.string("corePassed")});
    try std.testing.expect(o.send(core, "boolValue", bool, .{}));
}
