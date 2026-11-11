//! Recycles WebKit's GPU process when it keeps connections for web processes
//! that no longer exist.
//!
//! On macOS 27, WebKit's GPU process can keep a closed page's connection alive
//! after its web process exits. This was observed after closing YouTube watch
//! pages: the page's RemoteAudioVideoRendererProxyManager is never destroyed.
//! Each stale connection pins the page's IOSurfaces, about 200 for a YouTube
//! tab. The leak happens with a plain WKWebView as well, whichever way the page
//! is closed. Once the per-client limit of 16384 IOSurfaces is reached, video
//! decoding fails in every tab (DecodeError, then FormatError) and page layers
//! stop allocating. Safari and newly launched instances keep working because
//! each has its own GPU process.
//!
//! WebKit relaunches a terminated GPU process and existing pages keep running
//! without reloading, so terminating it releases the leak. Pages lose their
//! WebGL contexts and must restore them. For that reason, recycling waits until
//! no tab is playing audio, unless the leak is close to the limit.
const std = @import("std");
const builtin = @import("builtin");
const o = @import("objc.zig");
const model = @import("store.zig");

extern "c" fn broder_gpu_connection_count(o.Id, ?*anyopaque, *const fn (?*anyopaque, isize) callconv(.c) void) void;
extern "c" fn broder_after(f64, ?*anyopaque, *const fn (?*anyopaque) callconv(.c) void) void;
extern "c" fn kill(c_int, c_int) c_int;
extern "c" fn NSLog(format: o.Id, ...) void;

const alloc = std.heap.c_allocator;
const sigkill = 9;

pub const Policy = struct {
    /// Stale connections tolerated while media plays. Web processes Broder does
    /// not own also hold connections: extension background pages, service
    /// workers and provisional navigations. This allowance covers them.
    soft: usize = 16,
    /// About 9600 IOSurfaces for YouTube pages, well before the 16384 limit.
    hard: usize = 48,
    /// Seconds between recycles, so a miscounted allowance cannot loop.
    cooldown: f64 = 60,
};
/// Native tests lower the limits to exercise the close-to-recycle path.
pub var policy = Policy{};
/// A closed page's web process usually exits within this time.
pub const check_delay: f64 = 3;

pub const Decision = enum { keep, recycle };

pub fn decide(p: Policy, connections: usize, live: usize, media_playing: bool, since_recycle: f64) Decision {
    if (since_recycle < p.cooldown) return .keep;
    const stale = connections -| live;
    if (stale >= p.hard) return .recycle;
    if (stale >= p.soft and !media_playing) return .recycle;
    return .keep;
}

/// Fills the list with every web view the browser owns. Called on the main
/// thread when a scheduled check runs.
pub const Collect = *const fn (*std.ArrayList(o.Id)) void;

var pending = false;
var collect_views: ?Collect = null;
var last_recycle: f64 = -std.math.inf(f64);
/// Native tests close many pages; they enable checks only where they test them.
pub var enabled = !builtin.is_test;

/// Schedules a check after a web view closes. Repeated closes share one check.
pub fn scheduleCheck(collect: Collect) void {
    if (!enabled) return;
    collect_views = collect;
    if (pending) return;
    pending = true;
    broder_after(check_delay, null, fire);
}

pub const Snapshot = struct {
    live: usize = 0,
    media_playing: bool = false,
};

/// Counts the distinct web processes of the given views and whether any of
/// them plays audio.
pub fn snapshot(views: []const o.Id) Snapshot {
    var pids: std.ArrayList(c_int) = .empty;
    defer pids.deinit(alloc);
    var result = Snapshot{};
    for (views) |web| {
        if (web == null) continue;
        inline for (.{ "_webProcessIdentifier", "_provisionalWebProcessIdentifier" }) |selector| {
            if (o.send(web, "respondsToSelector:", bool, .{o.sel(selector)})) {
                const pid = o.send(web, selector, c_int, .{});
                if (pid > 0 and std.mem.indexOfScalar(c_int, pids.items, pid) == null) pids.append(alloc, pid) catch {};
            }
        }
        if (o.send(web, "respondsToSelector:", bool, .{o.sel("_isPlayingAudio")}) and o.send(web, "_isPlayingAudio", bool, .{})) result.media_playing = true;
    }
    result.live = pids.items.len;
    return result;
}

const Check = struct {
    probe: o.Id,
    state: Snapshot,
};

fn fire(_: ?*anyopaque) callconv(.c) void {
    pending = false;
    const collect = collect_views orelse return;
    var views: std.ArrayList(o.Id) = .empty;
    defer views.deinit(alloc);
    collect(&views);
    const probe = for (views.items) |web| {
        if (web != null) break web;
    } else return; // Nothing to ask; the next close checks again.
    const check = alloc.create(Check) catch return;
    check.* = .{ .probe = o.retain(probe), .state = snapshot(views.items) };
    broder_gpu_connection_count(probe, check, counted);
}

fn counted(context: ?*anyopaque, connections: isize) callconv(.c) void {
    const check: *Check = @ptrCast(@alignCast(context.?));
    defer alloc.destroy(check);
    defer o.release(check.probe);
    if (connections < 0) return; // This WebKit does not report connections.
    const count: usize = @intCast(connections);
    if (decide(policy, count, check.state.live, check.state.media_playing, model.now() - last_recycle) != .recycle) return;
    if (recycle(check.probe)) NSLog(o.string("Broder recycled the WebKit GPU process: %ld connections, %ld live web processes"), @as(c_long, @intCast(count)), @as(c_long, @intCast(check.state.live)));
}

/// Terminates the GPU process serving the view. WebKit launches a new one on
/// demand. Returns false when the process is unknown.
pub fn recycle(web: o.Id) bool {
    const pid = gpuProcess(web) orelse return false;
    if (kill(pid, sigkill) != 0) return false;
    last_recycle = model.now();
    return true;
}

pub fn gpuProcess(web: o.Id) ?c_int {
    if (web == null or !o.send(web, "respondsToSelector:", bool, .{o.sel("_gpuProcessIdentifier")})) return null;
    const pid = o.send(web, "_gpuProcessIdentifier", c_int, .{});
    return if (pid > 0) pid else null;
}

test "GPU process recycling waits for silence until the leak nears the limit" {
    const p = Policy{};
    // Allowance for processes Broder cannot see, such as extension pages.
    try std.testing.expectEqual(Decision.keep, decide(p, 5 + p.soft - 1, 5, false, 1e9));
    try std.testing.expectEqual(Decision.recycle, decide(p, 5 + p.soft, 5, false, 1e9));
    // Playing media defers recycling until the hard limit.
    try std.testing.expectEqual(Decision.keep, decide(p, 5 + p.soft, 5, true, 1e9));
    try std.testing.expectEqual(Decision.keep, decide(p, 5 + p.hard - 1, 5, true, 1e9));
    try std.testing.expectEqual(Decision.recycle, decide(p, 5 + p.hard, 5, true, 1e9));
    // A cooldown prevents recycling loops when the allowance is wrong.
    try std.testing.expectEqual(Decision.keep, decide(p, 5 + p.hard * 4, 5, false, p.cooldown - 0.1));
    try std.testing.expectEqual(Decision.recycle, decide(p, 5 + p.hard * 4, 5, false, p.cooldown));
    // More live processes than connections is not a leak.
    try std.testing.expectEqual(Decision.keep, decide(p, 2, 9, false, 1e9));
    try std.testing.expectEqual(Decision.keep, decide(p, 0, 0, false, 1e9));
}
