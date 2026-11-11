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
//! WebGL contexts and must restore them, and playback and capture are briefly
//! interrupted. For that reason, recycling waits until no tab plays audio or
//! captures the camera or microphone, unless the leak is close to the limit.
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
    /// Stale connections tolerated before recycling at a quiet moment. Each one
    /// pins about 200 IOSurfaces for a YouTube page.
    soft: usize = 8,
    /// Stale connections that force a recycle even while a tab is busy: about
    /// 9600 IOSurfaces for YouTube pages, well before the 16384 limit.
    hard: usize = 48,
    /// Seconds between recycles. WebKit terminates every web process when the
    /// GPU process dies repeatedly within a short time
    /// (WebProcessPool::gpuProcessExited), so recycles must stay far apart.
    cooldown: f64 = 60,
    /// Seconds until a deferred recycle is considered again.
    recheck: f64 = 30,
};
/// Native tests lower the limits to exercise the close-to-recycle path.
pub var policy = Policy{};
/// A closed page's web process usually exits within this time.
pub const check_delay: f64 = 3;

pub const Decision = enum {
    keep,
    /// Enough connections are stale, but a tab is busy or the last recycle was
    /// too recent. Check again later.
    wait,
    recycle,
};

pub fn decide(p: Policy, connections: usize, live: usize, is_busy: bool, since_recycle: f64) Decision {
    const stale = connections -| live;
    if (stale < p.soft) return .keep;
    if (since_recycle < p.cooldown) return .wait;
    if (is_busy and stale < p.hard) return .wait;
    return .recycle;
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
    collect_views = collect;
    schedule(check_delay);
}

fn schedule(delay: f64) void {
    if (!enabled or pending) return;
    pending = true;
    broder_after(delay, null, fire);
}

/// Counts the web processes WebKit runs for this app, in every process pool:
/// pages, extension pages, service workers, and prewarmed or cached processes.
/// Each holds at most one GPU process connection, so connections beyond this
/// count belong to processes that have exited. Returns null when this WebKit
/// cannot count them.
pub fn webProcesses() ?usize {
    const pool = o.cls("WKProcessPool");
    if (!o.send(pool, "respondsToSelector:", bool, .{o.sel("_allProcessPoolsForTesting")})) return null;
    if (!o.send(pool, "instancesRespondToSelector:", bool, .{o.sel("_webProcessCount")})) return null;
    const pools = o.send(pool, "_allProcessPoolsForTesting", o.Id, .{});
    var total: usize = 0;
    for (0..o.send(pools, "count", usize, .{})) |i| {
        total += o.send(o.send(pools, "objectAtIndex:", o.Id, .{i}), "_webProcessCount", usize, .{});
    }
    return total;
}

/// Whether any of the views plays audio or captures the camera or microphone.
pub fn busy(views: []const o.Id) bool {
    for (views) |web| {
        if (web == null) continue;
        if (o.send(web, "respondsToSelector:", bool, .{o.sel("_isPlayingAudio")}) and o.send(web, "_isPlayingAudio", bool, .{})) return true;
        // WKMediaCaptureStateNone is 0.
        inline for (.{ "cameraCaptureState", "microphoneCaptureState" }) |state| {
            if (o.send(web, state, isize, .{}) != 0) return true;
        }
    }
    return false;
}

fn fire(_: ?*anyopaque) callconv(.c) void {
    pending = false;
    if (!enabled) return;
    const collect = collect_views orelse return;
    var views: std.ArrayList(o.Id) = .empty;
    defer views.deinit(alloc);
    collect(&views);
    const probe = for (views.items) |web| {
        if (web != null) break web;
    } else return; // Nothing to ask; the next close checks again.
    broder_gpu_connection_count(probe, o.retain(probe), counted);
}

fn counted(probe: o.Id, connections: isize) callconv(.c) void {
    defer o.release(probe);
    if (connections < 0) return; // This WebKit does not report connections.
    const count: usize = @intCast(connections);
    const live = webProcesses() orelse return;
    const collect = collect_views orelse return;
    var views: std.ArrayList(o.Id) = .empty;
    defer views.deinit(alloc);
    collect(&views);
    switch (decide(policy, count, live, busy(views.items), model.now() - last_recycle)) {
        .keep => {},
        .wait => schedule(policy.recheck),
        .recycle => if (recycle(probe)) NSLog(o.string("Broder recycled the WebKit GPU process: %ld connections, %ld live web processes"), @as(c_long, @intCast(count)), @as(c_long, @intCast(live))),
    }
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
    // A few stale connections are tolerated.
    try std.testing.expectEqual(Decision.keep, decide(p, 5 + p.soft - 1, 5, false, 1e9));
    try std.testing.expectEqual(Decision.recycle, decide(p, 5 + p.soft, 5, false, 1e9));
    // A busy tab defers recycling until the hard limit, and asks for a recheck.
    try std.testing.expectEqual(Decision.wait, decide(p, 5 + p.soft, 5, true, 1e9));
    try std.testing.expectEqual(Decision.wait, decide(p, 5 + p.hard - 1, 5, true, 1e9));
    try std.testing.expectEqual(Decision.recycle, decide(p, 5 + p.hard, 5, true, 1e9));
    // The cooldown defers even a severe leak, and nothing waits without one.
    try std.testing.expectEqual(Decision.wait, decide(p, 5 + p.hard * 4, 5, false, p.cooldown - 0.1));
    try std.testing.expectEqual(Decision.recycle, decide(p, 5 + p.hard * 4, 5, false, p.cooldown));
    try std.testing.expectEqual(Decision.keep, decide(p, 5 + p.soft - 1, 5, true, 0));
    // More live processes than connections is not a leak.
    try std.testing.expectEqual(Decision.keep, decide(p, 2, 9, false, 1e9));
    try std.testing.expectEqual(Decision.keep, decide(p, 0, 0, false, 1e9));
}
